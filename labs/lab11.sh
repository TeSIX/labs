#!/usr/bin/env bash
# Lab 11 wrapper: IPv6/EUI-64 calculations do not require root.
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
if [[ -z "${LAB_VARIANT:-}" && -z "${N:-}" && -f "$LAB_ROOT/config/lab.env" ]]; then
  # shellcheck disable=SC1091
  source "$LAB_ROOT/config/lab.env"
fi
export LAB_VARIANT="${LAB_VARIANT:-${N:-12}}"
exec python3 "$SCRIPT_DIR/lab11.py"
