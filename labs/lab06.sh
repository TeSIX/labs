#!/usr/bin/env bash
# Lab 06: Spanning Tree on three Linux bridges.
# Linux uses STP/RSTP, not Cisco Rapid PVST+ or PortFast/BPDU Guard commands.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
lab_init 06
lab_require_cmd ping

show_stp() {
  local ns="$1"
  if command -v brctl >/dev/null 2>&1; then
    ip netns exec "$ns" brctl showstp br0
  else
    ip netns exec "$ns" ip -details link show dev br0
    ip netns exec "$ns" bridge link show
  fi
}

switches=(l06_sw0 l06_sw1 l06_sw2)
hosts=(l06_pc0 l06_pc1 l06_pc2)
for sw in "${switches[@]}"; do
  lab_new_ns "$sw"
  lab_bridge "$sw" br0 0 1
  # Short timers (centiseconds for iproute2) make convergence visible quickly.
  ip netns exec "$sw" ip link set dev br0 type bridge \
    stp_state 1 forward_delay 200 max_age 600 hello_time 100
done
for host in "${hosts[@]}"; do
  lab_new_ns "$host"
done

# Host access links.
for i in 0 1 2; do
  lab_veth_pair "${hosts[$i]}" "${switches[$i]}" eth0 "host${i}"
  lab_enslave "${switches[$i]}" br0 "host${i}"
done

# A triangle provides a redundant path for STP to block.
lab_veth_pair "${switches[0]}" "${switches[1]}" p01 p10
lab_veth_pair "${switches[1]}" "${switches[2]}" p12 p21
lab_veth_pair "${switches[2]}" "${switches[0]}" p20 p02
lab_enslave "${switches[0]}" br0 p01
lab_enslave "${switches[1]}" br0 p10
lab_enslave "${switches[1]}" br0 p12
lab_enslave "${switches[2]}" br0 p21
lab_enslave "${switches[2]}" br0 p20
lab_enslave "${switches[0]}" br0 p02

third="$(lab_octet 0)"
for i in 0 1 2; do
  lab_addr "${hosts[$i]}" eth0 "192.168.${third}.$((10 + i))/24"
done

lab_log 'Waiting for STP convergence'
ready=0
for attempt in {1..12}; do
  if lab_ping "${hosts[0]}" "192.168.${third}.11"; then
    ready=1
    break
  fi
  sleep 2
done
if (( ready == 0 )); then
  lab_die 'STP did not converge; inspect brctl showstp or ip/bridge link output.'
fi
lab_ping "${hosts[1]}" "192.168.${third}.12"

lab_log 'STP state before changing the root bridge'
for sw in "${switches[@]}"; do
  echo "--- $sw ---"
  show_stp "$sw"
done

lab_log 'Make sw1 the root bridge (Bridge ID priority analogue)'
if ! ip netns exec "${switches[1]}" ip link set dev br0 type bridge priority 4096; then
  lab_warn 'The kernel rejected the priority change; the existing STP state is still shown below.'
fi
sleep 3
for sw in "${switches[@]}"; do
  echo "--- $sw ---"
  show_stp "$sw"
  ip netns exec "$sw" bridge link show
done

lab_log 'Bridge guard analogue for host ports'
for i in 0 1 2; do
  # BPDU Guard is available on Linux bridge slave ports as "guard".
  if ! ip netns exec "${switches[$i]}" ip link set dev "host${i}" type bridge_slave guard on; then
    lab_warn "Could not enable guard on ${switches[$i]}/host${i}; kernel or bridge version may not support it."
  fi
done

cat <<'EOF'
Report notes:
- Record root bridge and port roles with brctl showstp, or ip -details/bridge link.
- Linux STP/RSTP has one spanning-tree instance per bridge, not Cisco PVST+.
- PortFast and BPDU Guard have no identical Cisco CLI; guard is the closest
  Linux bridge-slave protection. Do not inject BPDUs into a production network.
EOF

lab_log 'Lab 06 completed.'
