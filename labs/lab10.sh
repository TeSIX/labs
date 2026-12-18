#!/usr/bin/env bash
# Lab 10: DHCPv4 on one VLAN and on several router-on-a-stick VLANs.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
# shellcheck source=../lib/vlan.sh
source "$LAB_ROOT/lib/vlan.sh"
# shellcheck source=../lib/dhcp.sh
source "$LAB_ROOT/lib/dhcp.sh"
lab_init 10
lab_require_cmd ping dnsmasq dhclient timeout

client_ipv4() {
  ip netns exec "$1" ip -4 -o address show dev eth0 scope global |
    awk 'NR == 1 {sub(/\/.*/, "", $4); print $4}'
}

# ---------------------------------------------------------------------------
# 1. One broadcast domain / one VLAN, DHCP server on the router.
# ---------------------------------------------------------------------------
R0=l10_r0
S0=l10_s0
P0=l10_pc0
P1=l10_pc1
for ns in "$R0" "$S0" "$P0" "$P1"; do
  lab_new_ns "$ns"
done
lab_bridge "$S0" br0
lab_veth_pair "$R0" "$S0" eth0 trunk0
lab_enslave "$S0" br0 trunk0
lab_veth_pair "$P0" "$S0" eth0 p0
lab_veth_pair "$P1" "$S0" eth0 p1
lab_enslave "$S0" br0 p0
lab_enslave "$S0" br0 p1

third="$(lab_octet 0)"
router_ip="192.168.${third}.1"
lab_addr "$R0" eth0 "${router_ip}/24"
cat > "$LAB_RUN_DIR/dnsmasq-single.conf" <<EOF
interface=eth0
bind-interfaces
dhcp-range=192.168.${third}.100,192.168.${third}.200,255.255.255.0,12h
dhcp-option=3,${router_ip}
dhcp-option=6,${router_ip}
EOF
lab_start_dnsmasq "$R0" "$LAB_RUN_DIR/dnsmasq-single.conf" \
  "$LAB_RUN_DIR/single.leases" "$LAB_RUN_DIR/dnsmasq-single.log"
lab_run_dhclient "$P0" eth0 4 "$LAB_RUN_DIR"
lab_run_dhclient "$P1" eth0 4 "$LAB_RUN_DIR"

ip0="$(client_ipv4 "$P0")"
ip1="$(client_ipv4 "$P1")"
[[ -n "$ip0" && -n "$ip1" ]] || lab_die 'DHCP did not assign addresses in the single-VLAN scenario.'
lab_log "Single VLAN leases: $P0=$ip0, $P1=$ip1"
lab_ping "$P0" "$router_ip"
lab_ping "$P0" "$ip1"
lab_show_dhcp_leases "$LAB_RUN_DIR/single.leases"

# ---------------------------------------------------------------------------
# 2. VLAN2–VLAN4, router subinterfaces and three tagged DHCP pools.
# ---------------------------------------------------------------------------
R1=l10_r1
S1=l10_s1
lab_new_ns "$R1"
lab_new_ns "$S1"
lab_bridge "$S1" br0 1
vlans=(2 3 4)
for vlan in "${vlans[@]}"; do
  host="l10_v${vlan}"
  lab_new_ns "$host"
  lab_veth_pair "$host" "$S1" eth0 "p${vlan}"
  lab_access_port "$S1" br0 "p${vlan}" "$vlan"
done
lab_veth_pair "$R1" "$S1" eth0 trunk0
lab_trunk_port "$S1" br0 trunk0 "${vlans[@]}"

for vlan in "${vlans[@]}"; do
  lab_vlan_interface "$R1" eth0 "eth0.${vlan}" "$vlan"
  vlan_third="$(lab_octet "$vlan")"
  lab_addr "$R1" "eth0.${vlan}" "192.168.${vlan_third}.1/24"
done
ip netns exec "$R1" sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward'

{
  for vlan in "${vlans[@]}"; do
    echo "interface=eth0.${vlan}"
  done
  echo 'bind-interfaces'
  for vlan in "${vlans[@]}"; do
    vlan_third="$(lab_octet "$vlan")"
    echo "dhcp-range=set:vlan${vlan},192.168.${vlan_third}.100,192.168.${vlan_third}.200,255.255.255.0,12h"
    echo "dhcp-option=tag:vlan${vlan},3,192.168.${vlan_third}.1"
    echo "dhcp-option=tag:vlan${vlan},6,192.168.${vlan_third}.1"
  done
} > "$LAB_RUN_DIR/dnsmasq-multi.conf"

lab_start_dnsmasq "$R1" "$LAB_RUN_DIR/dnsmasq-multi.conf" \
  "$LAB_RUN_DIR/multi.leases" "$LAB_RUN_DIR/dnsmasq-multi.log"
for vlan in "${vlans[@]}"; do
  lab_run_dhclient "l10_v${vlan}" eth0 4 "$LAB_RUN_DIR"
done

lab_log 'Multiple VLAN DHCP results'
for vlan in "${vlans[@]}"; do
  host="l10_v${vlan}"
  address="$(client_ipv4 "$host")"
  [[ -n "$address" ]] || lab_die "DHCP did not assign an address on VLAN $vlan."
  echo "VLAN $vlan: $host=$address gateway=192.168.$(lab_octet "$vlan").1"
  lab_ping "$host" "192.168.$(lab_octet "$vlan").1"
done
ip_v3="$(client_ipv4 l10_v3)"
lab_ping l10_v2 "$ip_v3"
lab_show_dhcp_leases "$LAB_RUN_DIR/multi.leases"

lab_log 'Lab 10 completed. For a central DHCP server plus relay, see lab10-relay.sh.'
