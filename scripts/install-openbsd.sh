#!/bin/sh
# OpenBSD does not support a native Docker daemon. This launcher synchronizes
# the repository to a Linux/KVM host over SSH and starts the VM there.
set -eu

if [ -z "${REMOTE_HOST:-}" ]; then
  cat >&2 <<'EOF'
[x] Set REMOTE_HOST=user@linux-host.

Example:
  REMOTE_HOST=user@192.168.1.10 sh scripts/install-openbsd.sh

Remote host requirements: Linux x86_64, Docker, /dev/kvm, SSH access.
EOF
  exit 2
fi

ROOT=$(cd "$(dirname "$0")/.." && pwd)
REMOTE_DIR=${REMOTE_DIR:-windows-virtual-novnc}
COMMAND=${1:-install}

case "$COMMAND" in
  install|up|down|restart|status|logs) ;;
  *) echo '[x] COMMAND must be install, up, down, restart, status, or logs.' >&2; exit 2 ;;
esac
case "$REMOTE_DIR" in
  *"'"*) echo '[x] REMOTE_DIR must not contain a single quote.' >&2; exit 2 ;;
esac

printf '[*] Synchronizing project to %s:%s\n' "$REMOTE_HOST" "$REMOTE_DIR"
# shellcheck disable=SC2029 # REMOTE_DIR intentionally expands locally before execution on the remote host.
ssh "$REMOTE_HOST" "mkdir -p '$REMOTE_DIR'"
if command -v rsync >/dev/null 2>&1; then
  rsync -a --delete --exclude storage --exclude .git --exclude .env "$ROOT/" "$REMOTE_HOST:$REMOTE_DIR/"
else
  # shellcheck disable=SC2029 # REMOTE_DIR intentionally expands locally before execution on the remote host.
  (cd "$ROOT" && tar cf - --exclude storage --exclude .git --exclude .env .) | ssh "$REMOTE_HOST" "cd '$REMOTE_DIR' && tar xf -"
fi

printf '[*] Starting the VM on the remote Linux host...\n'
# shellcheck disable=SC2029 # REMOTE_DIR/COMMAND intentionally expand locally before execution on the remote host.
ssh "$REMOTE_HOST" "cd '$REMOTE_DIR' && chmod +x scripts/*.sh && ./scripts/wvn.sh '$COMMAND'"

cat <<EOF

Done. To access the VM from OpenBSD, create SSH tunnels:
  ssh -L 8006:127.0.0.1:8006 -L 3389:127.0.0.1:3389 -L 2222:127.0.0.1:2222 $REMOTE_HOST

Then use:
  noVNC: http://127.0.0.1:8006
  RDP:   127.0.0.1:3389
  SSH:   ssh -p 2222 admin@127.0.0.1
EOF
