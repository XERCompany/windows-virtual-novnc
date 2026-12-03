#!/usr/bin/env bash
# Автовыбор Unix-launcher'а. Для Windows host используйте scripts\install-windows.ps1.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
case "$(uname -s)" in
  Linux) exec "$ROOT/scripts/install-linux.sh" "${1:-install}" ;;
  Darwin) exec "$ROOT/scripts/install-macos.sh" "${1:-install}" ;;
  OpenBSD) exec sh "$ROOT/scripts/install-openbsd.sh" "${1:-install}" ;;
  *) echo "[x] Неподдерживаемая Unix-платформа: $(uname -s)" >&2; exit 2 ;;
esac
