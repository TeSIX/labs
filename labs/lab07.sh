#!/usr/bin/env bash
# Lab 07: static link aggregation and IEEE 802.3ad (LACP) with Linux bonding.
# PAgP is Cisco proprietary and is not implemented by the Linux bonding driver.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
lab_init 07
lab_require_cmd ping
if command -v modprobe >/dev/null 2>&1; then
  modprobe bonding 2>/dev/null || true
else
  lab_warn 'modprobe is unavailable; install the kmod package and load the bonding module.'
fi

run_bond() {
  local label="$1" mode="$2" offset="$3"
  local a="l07_${label}_a" b="l07_${label}_b"
  local third
  third="$(lab_octet "$offset")"
  lab_new_ns "$a"
  lab_new_ns "$b"
  lab_veth_pair "$a" "$b" s0 t0
  lab_veth_pair "$a" "$b" s1 t1

  local -a options=(type bond mode "$mode" miimon 100)
  if [[ "$mode" == 802.3ad ]]; then
    options+=(lacp_rate fast)
  fi
  if ! ip netns exec "$a" ip link add bond0 "${options[@]}"; then
    lab_die 'Linux bonding is unavailable. Install the kernel modules/kmod and run: sudo modprobe bonding'
  fi
  if ! ip netns exec "$b" ip link add bond0 "${options[@]}"; then
    lab_die 'Linux bonding is unavailable on the second namespace. Run: sudo modprobe bonding'
  fi
  # A common system MAC makes LACP negotiation deterministic in the two namespaces.
  ip netns exec "$a" ip link set dev bond0 address 02:00:00:07:00:01
  ip netns exec "$b" ip link set dev bond0 address 02:00:00:07:00:01

  for slave in s0 s1; do
    ip netns exec "$a" ip link set dev "$slave" master bond0
    ip netns exec "$a" ip link set dev "$slave" up
  done
  for slave in t0 t1; do
    ip netns exec "$b" ip link set dev "$slave" master bond0
    ip netns exec "$b" ip link set dev "$slave" up
  done
  ip netns exec "$a" ip link set dev bond0 up
  ip netns exec "$b" ip link set dev bond0 up
  lab_addr "$a" bond0 "192.168.${third}.1/24"
  lab_addr "$b" bond0 "192.168.${third}.2/24"

  lab_log "$label: mode=$mode, 192.168.${third}.0/24"
  ip netns exec "$a" ip -details link show bond0
  ip netns exec "$b" ip -details link show bond0

  local ready=0 attempt
  for attempt in {1..10}; do
    if lab_ping "$a" "192.168.${third}.2"; then
      ready=1
      break
    fi
    sleep 1
  done
  if (( ready == 0 )); then
    lab_die "$label bond did not pass traffic; inspect /proc/net/bonding/bond0."
  fi
  ip netns exec "$a" cat /proc/net/bonding/bond0 || true
}

run_bond static balance-rr 6
run_bond lacp 802.3ad 7

cat <<'EOF'
PAgP note:
PAgP is a Cisco protocol and has no native Debian/Linux equivalent. The static
and LACP sections above are the usable Debian adaptations. On Cisco equipment,
PAgP auto/desirable can be demonstrated separately; do not confuse it with LACP.
EOF

lab_log 'Lab 07 completed.'
