#!/usr/bin/env bash
# Универсальный CLI для Windows VM в Docker с web/noVNC, RDP и SSH.

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$ROOT/.env"
SSH_KEY_DIR="$ROOT/ssh-keys"
SSH_KEY="$SSH_KEY_DIR/id_ed25519"
OEM_KEY="$ROOT/oem/authorized_key.pub"

log() { printf '[*] %s\n' "$*"; }
warn() { printf '[!] %s\n' "$*" >&2; }
die() { printf '[x] %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
Использование:
  scripts/wvn.sh install   Подготовить .env/SSH-ключ и запустить VM
  scripts/wvn.sh up        Запустить VM
  scripts/wvn.sh down      Остановить VM
  scripts/wvn.sh restart   Перезапустить VM
  scripts/wvn.sh status    Состояние контейнера
  scripts/wvn.sh logs      Логи установки/загрузки Windows
  scripts/wvn.sh open      Открыть web/noVNC
  scripts/wvn.sh ssh       Подключиться к Windows по SSH
  scripts/wvn.sh info      Показать адреса и учётные данные
  scripts/wvn.sh keygen    Создать/обновить SSH-ключ для первой установки

Основные переменные:
  WINDOWS_VERSION=11 RAM_SIZE=4G CPU_CORES=4 DISK_SIZE=64G
  WEB_PORT=8006 RDP_PORT=3389 SSH_PORT=2222
  KVM=Y|N NETWORK=Y|user SSH_HOST=127.0.0.1

Пример:
  WINDOWS_VERSION=11 RAM_SIZE=8G CPU_CORES=6 scripts/wvn.sh install
EOF
}

os_name() {
  uname -s 2>/dev/null || echo unknown
}

is_remote_docker() {
  case "${DOCKER_HOST:-}" in
    ssh://*|tcp://*) return 0 ;;
    *) return 1 ;;
  esac
}

read_env_value() {
  local key="$1"
  [[ -f "$ENV_FILE" ]] && sed -n "s/^${key}=//p" "$ENV_FILE" | tail -n1 || true
}

random_password() {
  local suffix
  if command -v openssl >/dev/null 2>&1; then
    suffix="$(openssl rand -hex 8)"
  else
    suffix="$(tr -dc 'a-f0-9' </dev/urandom | head -c 16)"
  fi
  printf 'Aa%s1' "$suffix"
}

docker_cmd() {
  if docker info >/dev/null 2>&1; then
    docker "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo docker "$@"
  else
    docker "$@"
  fi
}

compose_args() {
  local kvm
  kvm="${KVM:-$(read_env_value KVM)}"
  kvm="${kvm:-Y}"
  printf '%s\n' -f "$ROOT/docker-compose.yml"
  if [[ "${kvm^^}" == "Y" ]]; then
    printf '%s\n' -f "$ROOT/docker-compose.kvm.yml"
  fi
}

compose() {
  local args=()
  local line
  while IFS= read -r line; do args+=("$line"); done < <(compose_args)
  docker_cmd compose --env-file "$ENV_FILE" "${args[@]}" "$@"
}

check_docker() {
  command -v docker >/dev/null 2>&1 || die "Docker CLI не найден. Установите Docker или используйте scripts/install-openbsd.sh с REMOTE_HOST."
  docker_cmd compose version >/dev/null 2>&1 || die "Docker Compose plugin не найден."
}

as_root() {
  if [[ "$EUID" -eq 0 ]]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    die "Нужен root или sudo."
  fi
}

try_install_linux_deps() {
  [[ "$(os_name)" == "Linux" ]] || return 0
  command -v docker >/dev/null 2>&1 && return 0

  if command -v apt-get >/dev/null 2>&1; then
    log "Устанавливаю Docker через apt..."
    as_root apt-get update
    if ! as_root apt-get install -y docker.io docker-compose-v2 curl openssl openssh-client xdg-utils; then
      as_root apt-get install -y docker.io docker-compose curl openssl openssh-client xdg-utils
    fi
    as_root systemctl enable --now docker 2>/dev/null || true
  else
    warn "Автоустановка Docker поддерживается только для apt-based Linux. Установите Docker вручную."
  fi
}

check_platform() {
  local os kvm
  os="$(os_name)"
  kvm="${KVM:-$(read_env_value KVM)}"

  if is_remote_docker; then
    warn "DOCKER_HOST удалённый: проверки /dev/kvm пропущены, Docker daemon должен быть на Linux/Windows 11 host."
    return 0
  fi

  case "$os" in
    Linux)
      if [[ "${kvm^^}" != "N" && ! -e /dev/kvm ]]; then
        die "/dev/kvm не найден. Включите VT-x/AMD-V/nested virtualization или используйте KVM=N (очень медленно)."
      fi
      ;;
    Darwin)
      warn "Docker Desktop на macOS не даёт KVM. Используйте KVM=N; установка Windows будет примерно в 10 раз медленнее."
      ;;
    OpenBSD)
      warn "OpenBSD не имеет нативного Docker daemon. Рекомендуется scripts/install-openbsd.sh с REMOTE_HOST=user@linux-host."
      ;;
  esac
}

write_env() {
  [[ -f "$ENV_FILE" ]] && return 0

  local os kvm_default pass ssh_host
  os="$(os_name)"
  kvm_default="Y"
  [[ "$os" == "Darwin" || "$os" == "OpenBSD" ]] && kvm_default="N"
  pass="${WIN_PASS:-$(random_password)}"
  ssh_host="${SSH_HOST:-127.0.0.1}"

  cat >"$ENV_FILE" <<EOF
WINDOWS_VERSION=${WINDOWS_VERSION:-11}
RAM_SIZE=${RAM_SIZE:-4G}
CPU_CORES=${CPU_CORES:-4}
DISK_SIZE=${DISK_SIZE:-64G}
WIN_USER=${WIN_USER:-admin}
WIN_PASS=$pass
WEB_BIND=${WEB_BIND:-127.0.0.1}
WEB_PORT=${WEB_PORT:-8006}
RDP_BIND=${RDP_BIND:-127.0.0.1}
RDP_PORT=${RDP_PORT:-3389}
SSH_BIND=${SSH_BIND:-127.0.0.1}
SSH_PORT=${SSH_PORT:-2222}
SSH_HOST=$ssh_host
LANGUAGE=${LANGUAGE:-en-US}
REGION=${REGION:-en-US}
KEYBOARD=${KEYBOARD:-en-US}
KVM=${KVM:-$kvm_default}
NETWORK=${NETWORK:-Y}
USER_PORTS=${USER_PORTS:-22}
AUDIO=${AUDIO:-N}
EOF
  chmod 600 "$ENV_FILE"
  log "Создан $ENV_FILE"
}

keygen() {
  mkdir -p "$SSH_KEY_DIR"
  chmod 700 "$SSH_KEY_DIR"
  if [[ ! -f "$SSH_KEY" ]]; then
    command -v ssh-keygen >/dev/null 2>&1 || {
      warn "ssh-keygen не найден; будет доступен только вход по паролю."
      return 0
    }
    ssh-keygen -t ed25519 -N '' -C "windows-virtual-novnc" -f "$SSH_KEY" >/dev/null
    chmod 600 "$SSH_KEY"
    log "Создан SSH-ключ $SSH_KEY"
  fi
  if [[ -f "$SSH_KEY.pub" ]]; then
    cp "$SSH_KEY.pub" "$OEM_KEY"
    chmod 644 "$OEM_KEY"
  fi
}

prepare() {
  mkdir -p "$ROOT/storage"
  write_env
  keygen
}

start_vm() {
  prepare
  check_platform
  log "Загружаю dockurr/windows и запускаю VM..."
  compose pull
  compose up -d
}

print_info() {
  [[ -f "$ENV_FILE" ]] || die ".env не найден. Сначала выполните scripts/wvn.sh install"
  local web_bind web_port rdp_port ssh_port ssh_host user pass host
  web_bind="$(read_env_value WEB_BIND)"; web_bind="${web_bind:-127.0.0.1}"
  web_port="$(read_env_value WEB_PORT)"; web_port="${web_port:-8006}"
  rdp_port="$(read_env_value RDP_PORT)"; rdp_port="${rdp_port:-3389}"
  ssh_port="$(read_env_value SSH_PORT)"; ssh_port="${ssh_port:-2222}"
  ssh_host="$(read_env_value SSH_HOST)"; ssh_host="${ssh_host:-127.0.0.1}"
  user="$(read_env_value WIN_USER)"; user="${user:-admin}"
  pass="$(read_env_value WIN_PASS)"
  host="$web_bind"
  [[ "$host" == "0.0.0.0" || "$host" == "::" ]] && host="127.0.0.1"

  cat <<EOF

Доступ:
  noVNC/web: http://$host:$web_port
  RDP:       $host:$rdp_port
  SSH:       ssh -i $SSH_KEY -p $ssh_port $user@$ssh_host
  Логин:     $user
  Пароль:    $pass

Логи: scripts/wvn.sh logs
EOF
}

open_console() {
  local web_bind web_port host url
  web_bind="$(read_env_value WEB_BIND)"; web_bind="${web_bind:-127.0.0.1}"
  web_port="$(read_env_value WEB_PORT)"; web_port="${web_port:-8006}"
  host="$web_bind"
  [[ "$host" == "0.0.0.0" || "$host" == "::" ]] && host="127.0.0.1"
  url="http://$host:$web_port"

  case "$(os_name)" in
    Darwin) open "$url" >/dev/null 2>&1 & ;;
    *) xdg-open "$url" >/dev/null 2>&1 & ;;
  esac
}

ssh_connect() {
  prepare
  local ssh_port ssh_host user
  ssh_port="$(read_env_value SSH_PORT)"; ssh_port="${ssh_port:-2222}"
  ssh_host="$(read_env_value SSH_HOST)"; ssh_host="${ssh_host:-127.0.0.1}"
  user="$(read_env_value WIN_USER)"; user="${user:-admin}"

  local args=(-p "$ssh_port" "$user@$ssh_host")
  [[ -f "$SSH_KEY" ]] && args=(-i "$SSH_KEY" "${args[@]}")
  exec ssh "${args[@]}"
}

main() {
  local cmd="${1:-install}"
  case "$cmd" in
    install)
      try_install_linux_deps
      check_docker
      start_vm
      print_info
      ;;
    up)
      check_docker
      start_vm
      print_info
      ;;
    down) check_docker; compose down ;;
    restart) check_docker; compose restart ;;
    status) check_docker; compose ps ;;
    logs) check_docker; compose logs -f windows ;;
    open) open_console ;;
    ssh) ssh_connect ;;
    info) print_info ;;
    keygen) keygen ;;
    -h|--help|help) usage ;;
    *) usage >&2; exit 2 ;;
  esac
}

main "$@"
