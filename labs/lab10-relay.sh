#!/usr/bin/env bash
# Lab 10 extension: central DHCP server + ISC DHCP relay across VLAN2–VLAN4.
# This is separate because it needs the isc-dhcp-relay package and raw sockets.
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
lab_require_cmd ping dnsmasq dhclient dhcrelay timeout

R=l10_relay_r
S=l10_relay_s
SRV=l10_relay_server
for ns in "$R" "$S" "$SRV"; do
  lab_new_ns "$ns"
done
lab_bridge "$S" br0 1
vlans=(2 3 4)
for vlan in "${vlans[@]}"; do
  host="l10_relay_v${vlan}"
  lab_new_ns "$host"
  lab_veth_pair "$host" "$S" eth0 "p${vlan}"
  lab_access_port "$S" br0 "p${vlan}" "$vlan"
done

# Client-facing router interface and trunk.
lab_veth_pair "$R" "$S" eth0 trunk0
lab_trunk_port "$S" br0 trunk0 "${vlans[@]}"
for vlan in "${vlans[@]}"; do
  lab_vlan_interface "$R" eth0 "eth0.${vlan}" "$vlan"
  third="$(lab_octet "$vlan")"
  lab_addr "$R" "eth0.${vlan}" "192.168.${third}.1/24"
done

# Server-facing routed link (the analogue of ip helper-address destination).
lab_veth_pair "$R" "$SRV" eth1 eth0
server_third="$(lab_octet 5)"
router_server_ip="192.168.${server_third}.1"
server_ip="192.168.${server_third}.10"
lab_addr "$R" eth1 "${router_server_ip}/24"
lab_addr "$SRV" eth0 "${server_ip}/24"
lab_route "$SRV" "$router_server_ip" eth0
ip netns exec "$R" sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward'

# The server has a pool for every remote subnet. Netmasks are explicit because
# these networks are reached through a relay rather than directly connected.
{
  echo 'interface=eth0'
  echo 'bind-interfaces'
  for vlan in "${vlans[@]}"; do
    third="$(lab_octet "$vlan")"
    echo "dhcp-range=set:vlan${vlan},192.168.${third}.100,192.168.${third}.200,255.255.255.0,12h"
    echo "dhcp-option=tag:vlan${vlan},3,192.168.${third}.1"
    echo "dhcp-option=tag:vlan${vlan},6,${server_ip}"
  done
} > "$LAB_RUN_DIR/dnsmasq-relay.conf"
lab_start_dnsmasq "$SRV" "$LAB_RUN_DIR/dnsmasq-relay.conf" \
  "$LAB_RUN_DIR/relay.leases" "$LAB_RUN_DIR/dnsmasq-relay.log"

lab_log 'Starting DHCP relay on router VLAN subinterfaces'
ip netns exec "$R" dhcrelay -4 -d --no-pid \
  -i eth0.2 -i eth0.3 -i eth0.4 -iu eth1 \
  "$server_ip" > "$LAB_RUN_DIR/dhcrelay.log" 2>&1 &
relay_pid=$!
lab_register_pid "$relay_pid"
sleep 1
if ! kill -0 "$relay_pid" 2>/dev/null; then
  cat "$LAB_RUN_DIR/dhcrelay.log" >&2 || true
  lab_die 'dhcrelay failed to start.'
fi

for vlan in "${vlans[@]}"; do
  lab_run_dhclient "l10_relay_v${vlan}" eth0 4 "$LAB_RUN_DIR"
done

lab_log 'Relayed DHCP results'
for vlan in "${vlans[@]}"; do
  host="l10_relay_v${vlan}"
  address="$(ip netns exec "$host" ip -4 -o address show dev eth0 scope global | awk 'NR == 1 {sub(/\/.*/, "", $4); print $4}')"
  [[ -n "$address" ]] || lab_die "No relayed DHCP address on VLAN $vlan."
  echo "VLAN $vlan: $host=$address"
  lab_ping "$host" "192.168.$(lab_octet "$vlan").1"
done
relay_ip_v3="$(ip netns exec l10_relay_v3 ip -4 -o address show dev eth0 scope global | awk 'NR == 1 {sub(/\/.*/, "", $4); print $4}')"
lab_ping l10_relay_v2 "$relay_ip_v3"
lab_show_dhcp_leases "$LAB_RUN_DIR/relay.leases"
echo '--- dhcrelay log ---'
cat "$LAB_RUN_DIR/dhcrelay.log" || true

lab_log 'Lab 10 relay extension completed.'
