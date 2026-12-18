#!/usr/bin/env bash
# Lab 08 wrapper: IPv4 calculations do not require root or network changes.
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
if [[ -z "${LAB_VARIANT:-}" && -z "${N:-}" && -f "$LAB_ROOT/config/lab.env" ]]; then
  # shellcheck disable=SC1091
  source "$LAB_ROOT/config/lab.env"
fi
export LAB_VARIANT="${LAB_VARIANT:-${N:-12}}"
exec python3 "$SCRIPT_DIR/lab08.py"
