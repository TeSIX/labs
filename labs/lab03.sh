#!/usr/bin/env bash
# Lab 03: switching, MAC learning, ARP and a safe LLDP/CDP discussion.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
lab_init 03
lab_require_cmd ping
if [[ "${LAB_CAPTURE:-0}" == 1 ]]; then
  lab_require_cmd tcpdump timeout
fi

# ---------------------------------------------------------------------------
# 1. Two hosts, one Linux bridge: ARP and the bridge forwarding table.
# ---------------------------------------------------------------------------
SW0=l03_sw0
PC0=l03_pc0
PC1=l03_pc1
lab_new_ns "$SW0"
lab_new_ns "$PC0"
lab_new_ns "$PC1"
lab_bridge "$SW0" br0
lab_veth_pair "$PC0" "$SW0" eth0 p0
lab_veth_pair "$PC1" "$SW0" eth0 p1
lab_enslave "$SW0" br0 p0
lab_enslave "$SW0" br0 p1

third="$(lab_octet 0)"
lab_addr "$PC0" eth0 "192.168.${third}.1/24"
lab_addr "$PC1" eth0 "192.168.${third}.2/24"

lab_log 'ARP before traffic (the neighbour table can be empty)'
ip netns exec "$PC0" ip neighbour show
ip netns exec "$PC1" ip neighbour show

if [[ "${LAB_CAPTURE:-0}" == 1 ]]; then
  lab_log 'Capturing ARP packets on the bridge namespace'
  timeout 5 ip netns exec "$SW0" tcpdump -i any -nn -e -vv arp \
    > "$LAB_RUN_DIR/arp.txt" 2>&1 &
  lab_register_pid $!
  sleep 1
fi

lab_ping "$PC0" "192.168.${third}.2"
lab_ping "$PC1" "192.168.${third}.1"

lab_log 'ARP after ping'
ip netns exec "$PC0" ip neighbour show
ip netns exec "$PC1" ip neighbour show
lab_log 'Linux bridge MAC forwarding table'
ip netns exec "$SW0" bridge fdb show
if [[ "${LAB_CAPTURE:-0}" == 1 ]]; then
  sleep 2
  cat "$LAB_RUN_DIR/arp.txt" || true
fi

# ---------------------------------------------------------------------------
# 2. Two switches and four hosts: MAC learning across a inter-switch link.
# ---------------------------------------------------------------------------
SW1=l03_sw1
SW2=l03_sw2
lab_new_ns "$SW1"
lab_new_ns "$SW2"
lab_bridge "$SW1" br0
lab_bridge "$SW2" br0

hosts=(l03_pc2 l03_pc3 l03_pc4 l03_pc5)
for host in "${hosts[@]}"; do
  lab_new_ns "$host"
done
lab_veth_pair "${hosts[0]}" "$SW1" eth0 p0
lab_veth_pair "${hosts[1]}" "$SW1" eth0 p1
lab_veth_pair "${hosts[2]}" "$SW2" eth0 p0
lab_veth_pair "${hosts[3]}" "$SW2" eth0 p1
lab_enslave "$SW1" br0 p0
lab_enslave "$SW1" br0 p1
lab_enslave "$SW2" br0 p0
lab_enslave "$SW2" br0 p1
lab_veth_pair "$SW1" "$SW2" trunk0 trunk1
lab_enslave "$SW1" br0 trunk0
lab_enslave "$SW2" br0 trunk1

third="$(lab_octet 1)"
for i in 0 1 2 3; do
  lab_addr "${hosts[$i]}" eth0 "192.168.${third}.$((10 + i))/24"
done

lab_log 'Connectivity through two Linux bridges'
lab_ping "${hosts[0]}" "192.168.${third}.13"
lab_ping "${hosts[1]}" "192.168.${third}.12"
lab_log 'MAC tables on Switch1 and Switch2'
ip netns exec "$SW1" bridge fdb show
ip netns exec "$SW2" bridge fdb show

# ---------------------------------------------------------------------------
# 3. Switch management addresses and an isolated CDP/LLDP discovery example.
# ---------------------------------------------------------------------------
MGMT_SW=(l03_sw3 l03_sw4 l03_sw5)
for sw in "${MGMT_SW[@]}"; do
  lab_new_ns "$sw"
  lab_bridge "$sw" br0
done
lab_veth_pair "${MGMT_SW[0]}" "${MGMT_SW[1]}" l34 l43
lab_veth_pair "${MGMT_SW[1]}" "${MGMT_SW[2]}" l45 l54
lab_enslave "${MGMT_SW[0]}" br0 l34
lab_enslave "${MGMT_SW[1]}" br0 l43
lab_enslave "${MGMT_SW[1]}" br0 l45
lab_enslave "${MGMT_SW[2]}" br0 l54

third="$(lab_octet 2)"
for i in 0 1 2; do
  # The bridge's own address is the Linux analogue of a switch VLAN1 SVI.
  lab_addr "${MGMT_SW[$i]}" br0 "192.168.${third}.$((i + 1))/24"
done
lab_log 'Switch management addresses (VLAN1 SVI analogue)'
lab_ping "${MGMT_SW[0]}" "192.168.${third}.2"
lab_ping "${MGMT_SW[1]}" "192.168.${third}.3"
for sw in "${MGMT_SW[@]}"; do
  ip netns exec "$sw" ip -brief address show dev br0
done

# lldpd can speak LLDP and, with -c, CDP. Use a private foreground daemon and
# socket per namespace; never start or reconfigure the VM's system lldpd service.
if command -v lldpd >/dev/null 2>&1 && command -v lldpcli >/dev/null 2>&1; then
  : > "$LAB_RUN_DIR/empty-lldpd.conf"
  discovery_ports=(l34 l43,l45 l54)
  discovery_pids=()
  for i in 0 1 2; do
    sw="${MGMT_SW[$i]}"
    socket="$LAB_RUN_DIR/$sw.socket"
    ip netns exec "$sw" lldpd -d -c \
      -O "$LAB_RUN_DIR/empty-lldpd.conf" \
      -u "$socket" -p "$LAB_RUN_DIR/$sw.pid" \
      -I "${discovery_ports[$i]}" > "$LAB_RUN_DIR/$sw.lldpd.log" 2>&1 &
    pid=$!
    discovery_pids+=("$pid")
    lab_register_pid "$pid"
  done
  sleep 2
  lab_log 'LLDP/CDP neighbours (lldpd -c; isolated sockets)'
  for i in 0 1 2; do
    sw="${MGMT_SW[$i]}"
    socket="$LAB_RUN_DIR/$sw.socket"
    if ! kill -0 "${discovery_pids[$i]}" 2>/dev/null || [[ ! -S "$socket" ]]; then
      lab_warn "lldpd did not start in $sw; see $LAB_RUN_DIR/$sw.lldpd.log"
      cat "$LAB_RUN_DIR/$sw.lldpd.log" >&2 || true
      continue
    fi
    ip netns exec "$sw" lldpcli -c "$LAB_RUN_DIR/empty-lldpd.conf" \
      -u "$socket" show neighbors details || true
  done
else
  lab_warn 'lldpd/lldpcli is not installed; install.sh installs it for the discovery step.'
fi

cat <<'EOF'
CDP is Cisco proprietary. lldpd provides standards-based LLDP and optional CDP
interoperability (-c), but it does not reproduce Cisco IOS commands. The
optional discovery daemons above use private sockets and do not change the
host service. For the report, compare show cdp neighbors detail with lldpcli
show neighbors details; no CDP packets should be sent on a production network.
EOF

lab_log 'Lab 03 completed.'
