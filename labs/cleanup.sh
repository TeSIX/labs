#!/usr/bin/env bash
# Remove only namespaces created by this repository's lab scripts.
set -euo pipefail

if (( EUID != 0 )); then
  echo 'Run with sudo.' >&2
  exit 1
fi

wanted="${1:-}"
if [[ -n "$wanted" && ! "$wanted" =~ ^[0-9]{2}$ ]]; then
  echo 'Usage: sudo bash labs/cleanup.sh [01|02|...|12]' >&2
  exit 1
fi

while IFS= read -r ns; do
  [[ -n "$ns" ]] || continue
  if [[ -z "$wanted" || "$ns" == l${wanted}_* ]]; then
    echo "Deleting namespace $ns"
    ip netns del "$ns"
  fi
done < <(ip netns list | awk '{print $1}' | grep -E '^l(0[1-9]|1[0-2])_' || true)

# Remove only the temporary directories belonging to this project.
find "${TMPDIR:-/tmp}" -maxdepth 1 -type d \
  -name 'debian-labs-[0-9][0-9]-*' -exec rm -rf -- {} + 2>/dev/null || true
