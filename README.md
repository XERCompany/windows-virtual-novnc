# windows-virtual-novnc

Windows virtual machine in Docker with a web/noVNC console, RDP, and SSH access.

Репозиторий использует образ [`dockurr/windows`](https://github.com/dockur/windows): Windows автоматически загружается, устанавливается и запускается в QEMU внутри контейнера. Скрипты проекта добавляют:

- web/noVNC-доступ на порту `8006`;
- RDP на порту `3389`;
- OpenSSH Server внутри Windows на проброшенном порту `2222`;
- автоматическую генерацию пароля и SSH-ключа;
- launcher'ы для Linux, Windows 11, macOS и OpenBSD.

## Быстрый старт

На Unix-хостах можно использовать автовыбор платформы:

```bash
chmod +x install.sh scripts/*.sh
./install.sh
```

На Windows host используйте `scripts\install-windows.ps1`. Ниже — платформенные варианты и их ограничения.

### Linux / Kali Linux

```bash
git clone https://github.com/XERCompany/windows-virtual-novnc.git
cd windows-virtual-novnc
chmod +x scripts/*.sh
./scripts/install-linux.sh
```

После запуска:

```bash
./scripts/wvn.sh info
./scripts/wvn.sh logs
./scripts/wvn.sh ssh
```

### Windows 11 host

Требуется Docker Desktop или Podman Desktop на Windows 11 с включённой nested virtualization.

```powershell
git clone https://github.com/XERCompany/windows-virtual-novnc.git
cd windows-virtual-novnc
.\scripts\install-windows.ps1 install
```

Полезные команды:

```powershell
.\scripts\install-windows.ps1 logs
.\scripts\install-windows.ps1 ssh
.\scripts\install-windows.ps1 info
```

### macOS

Docker Desktop на macOS не предоставляет KVM контейнерам. Поэтому launcher включает `KVM=N` — это экспериментальный режим программной эмуляции, примерно в 10 раз медленнее KVM.

```bash
chmod +x scripts/*.sh
./scripts/install-macos.sh
```

Для практической работы на macOS лучше использовать удалённый Linux/KVM-хост и SSH-туннели.

### OpenBSD

OpenBSD не имеет нативного Docker daemon, поэтому проект запускается на удалённом Linux-хосте с KVM:

```sh
REMOTE_HOST=user@linux-host sh scripts/install-openbsd.sh
```

Скрипт синхронизирует проект на удалённый хост через SSH/rsync или tar и запустит там `./scripts/wvn.sh install`.

## Доступ к VM

Значения по умолчанию:

| Сервис | Адрес |
|---|---|
| noVNC/web console | `http://127.0.0.1:8006` |
| RDP | `127.0.0.1:3389` |
| SSH | `ssh -i ssh-keys/id_ed25519 -p 2222 admin@127.0.0.1` |

Пароль Windows генерируется при первом запуске и сохраняется в `.env` с правами `600`. Посмотреть все данные можно командой:

```bash
./scripts/wvn.sh info
```

## Как включается SSH в Windows

Во время unattended-установки `dockurr/windows` копирует каталог `oem/` в `C:\OEM` и запускает `install.bat`. Этот скрипт:

1. устанавливает Windows capability `OpenSSH.Server`;
2. включает и запускает службу `sshd`;
3. создаёт firewall-правило для TCP/22;
4. добавляет `oem/authorized_key.pub` в `C:\ProgramData\ssh\administrators_authorized_keys`.

Важно: `authorized_key.pub` должен существовать до первой установки Windows. Launcher создаёт его автоматически. Если Windows уже установлена до добавления нового ключа, новый ключ не попадёт в систему автоматически; используйте пароль или пересоздайте диск VM.

## Подключение извне

По умолчанию noVNC, RDP и SSH привязаны к `127.0.0.1`. Это безопасный вариант. Для удалённого доступа рекомендуется SSH-туннель:

```bash
ssh -L 8006:127.0.0.1:8006 \
    -L 3389:127.0.0.1:3389 \
    -L 2222:127.0.0.1:2222 \
    user@docker-host
```

После этого локально откройте:

```text
http://127.0.0.1:8006
```

Можно открыть сервисы в LAN:

```bash
WEB_BIND=0.0.0.0 RDP_BIND=0.0.0.0 SSH_BIND=0.0.0.0 ./scripts/install-linux.sh
```

Не делайте этого в недоверенной сети без firewall/VPN: web-консоль не имеет отдельной авторизации, а RDP/SSH становятся доступны из сети.

## Настройка

Основные переменные можно передать при первом запуске или изменить в `.env`:

```bash
WINDOWS_VERSION=11 \
RAM_SIZE=8G \
CPU_CORES=6 \
DISK_SIZE=100G \
WEB_PORT=8006 \
RDP_PORT=3389 \
SSH_PORT=2222 \
./scripts/install-linux.sh
```

| Переменная | Назначение | По умолчанию |
|---|---|---:|
| `WINDOWS_VERSION` | версия Windows (`11`, `10`, `ltsc11`, `ltsc10`, `2022`, `2019` и др.) | `11` |
| `RAM_SIZE` | RAM VM | `4G` |
| `CPU_CORES` | vCPU | `4` |
| `DISK_SIZE` | размер диска | `64G` |
| `WIN_USER` | имя пользователя Windows | `admin` |
| `KVM` | аппаратное ускорение | `Y` на Linux/Windows, `N` на macOS/OpenBSD |
| `NETWORK` | сеть QEMU; при ошибке NAT используется user-mode fallback | `Y` |
| `USER_PORTS` | внутренние порты, пробрасываемые в гостя; SSH включён как `22` | `22` |

Данные VM хранятся в `storage/`. Удаление этого каталога удаляет установленную Windows.

## Поддерживаемые host-платформы

| Host | Статус | Примечание |
|---|---|---|
| Linux x86_64 | Полная поддержка | Нужны Docker и `/dev/kvm` |
| Kali Linux | Полная поддержка | Основной сценарий репозитория |
| Windows 11 x64 | Поддерживается upstream | Docker Desktop/Podman Desktop + nested virtualization |
| Windows 10 | Не поддерживается upstream | Docker Desktop не даёт KVM контейнерам |
| macOS | Экспериментально | Только `KVM=N`, очень медленно; лучше удалённый Linux host |
| OpenBSD | Через удалённый Linux host | Нативного Docker daemon нет |

## Безопасность и лицензии

- `.env`, `storage/`, `ssh-keys/` и `oem/authorized_key.pub` не коммитятся.
- Не публикуйте web/noVNC без защиты сетью.
- SSH-ключ генерируется без passphrase для автоматизации; храните каталог `ssh-keys/` приватным.
- Windows требует соответствующей лицензии/активации. Автоматическая загрузка и установка не заменяют лицензию Microsoft.

## Управление

```bash
./scripts/wvn.sh up        # запуск
./scripts/wvn.sh down      # остановка
./scripts/wvn.sh restart   # перезапуск
./scripts/wvn.sh status    # состояние
./scripts/wvn.sh logs      # логи
./scripts/wvn.sh open      # открыть noVNC
./scripts/wvn.sh ssh       # SSH в Windows
./scripts/wvn.sh info      # адреса и credentials
```
