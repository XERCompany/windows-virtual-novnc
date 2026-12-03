#!/usr/bin/env bash
set -Eeuo pipefail
export KVM="${KVM:-N}"
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/wvn.sh" "${1:-install}"
