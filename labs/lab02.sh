#!/usr/bin/env bash
# Lab 02: interfaces, cables, Ethernet and IP/MAC information.
# VMware/veth cannot reproduce copper/fibre/V.35 signaling, DCE clocking or a
# real repeater. Those physical steps need hardware; the logical Ethernet and
# addressing steps are reproduced with isolated veth links.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
lab_init 02
lab_require_cmd ping

lab_warn '100BASE-TX/100BASE-FX/1000BASE-X, V.35 DCE/DTE and hub/repeater signaling are not emulated by veth.'
lab_warn 'The pairs below reproduce the logical Ethernet links and IP/MAC measurements.'

run_pair() {
  local name="$1" offset="$2"
  local a="l02_${name}_a" b="l02_${name}_b"
  local third
  third="$(lab_octet "$offset")"
  lab_new_ns "$a"
  lab_new_ns "$b"
  lab_veth_pair "$a" "$b" eth0 eth0
  lab_addr "$a" eth0 "192.168.${third}.1/24"
  lab_addr "$b" eth0 "192.168.${third}.2/24"

  lab_log "$name: 192.168.${third}.0/24"
  if command -v ethtool >/dev/null 2>&1; then
    ip netns exec "$a" ethtool eth0 || true
    ip netns exec "$b" ethtool eth0 || true
  fi
  lab_ping "$a" "192.168.${third}.2"
  lab_ping "$b" "192.168.${third}.1"
  lab_show_addr "$a"
  lab_show_addr "$b"
}

# PC0/PC1 through PC6/PC7 from the original logical addressing exercise.
run_pair pc0 0
run_pair pc2 1
run_pair pc4 2
run_pair pc6 3

# The remaining copper/fibre addressing examples are logical veth links.
run_pair pc8 6
run_pair pc10 7

# Router-to-router Ethernet and a serial-link logical analogue.
run_pair router0 4
run_pair router2 5

# A Linux bridge is a useful layer-2 analogue for the hub/repeater exercise.
# It does not claim to reproduce hub signaling or cable physics.
run_hub() {
  local name="$1" offset="$2" count="$3"
  local hub="l02_${name}_hub" third host
  local -a hosts=()
  third="$(lab_octet "$offset")"
  lab_new_ns "$hub"
  lab_bridge "$hub" br0
  local i
  for ((i = 1; i <= count; i++)); do
    host="l02_${name}_pc${i}"
    lab_new_ns "$host"
    lab_veth_pair "$host" "$hub" eth0 "p${i}"
    lab_enslave "$hub" br0 "p${i}"
    lab_addr "$host" eth0 "192.168.${third}.${i}/24"
    hosts+=("$host")
  done
  lab_log "$name: eight-host layer-2 broadcast-domain analogue"
  for ((i = 0; i < ${#hosts[@]}; i++)); do
    local next=$(((i + 1) % ${#hosts[@]}))
    lab_ping "${hosts[$i]}" "192.168.${third}.$((next + 1))"
  done
  ip netns exec "$hub" bridge fdb show
}
run_hub hub 8 8

lab_log 'Physical-layer report'
cat <<'EOF'
For the report, record for each veth endpoint: namespace, interface, MAC and
IPv4 address. On real VMware hardware additionally record cable type, speed,
duplex, DCE/DTE and clock rate. A veth pair has no cable medium or serial clock.
EOF

lab_log 'Lab 02 completed.'
