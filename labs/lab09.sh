#!/usr/bin/env bash
# Lab 09: inter-VLAN routing with a Debian router-on-a-stick.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
# shellcheck source=../lib/vlan.sh
source "$LAB_ROOT/lib/vlan.sh"
lab_init 09
lab_require_cmd ping

ROUTER=l09_router
SW=l09_sw
lab_new_ns "$ROUTER"
lab_new_ns "$SW"
lab_bridge "$SW" br0 1

vlans=(2 3 4)
for vlan in "${vlans[@]}"; do
  for side in a b; do
    host="l09_v${vlan}${side}"
    lab_new_ns "$host"
    lab_veth_pair "$host" "$SW" eth0 "p${vlan}${side}"
    lab_access_port "$SW" br0 "p${vlan}${side}" "$vlan"
  done
done

# Router physical interface <-> switch trunk.
lab_veth_pair "$ROUTER" "$SW" eth0 trunk0
lab_trunk_port "$SW" br0 trunk0 "${vlans[@]}"

for vlan in "${vlans[@]}"; do
  lab_vlan_interface "$ROUTER" eth0 "eth0.${vlan}" "$vlan"
  third="$(lab_octet "$vlan")"
  lab_addr "$ROUTER" "eth0.${vlan}" "192.168.${third}.1/24"
  for side in a b; do
    host="l09_v${vlan}${side}"
    host_last=10
    [[ "$side" == b ]] && host_last=11
    lab_addr "$host" eth0 "192.168.${third}.${host_last}/24"
    lab_route "$host" "192.168.${third}.1" eth0
  done
done

ip netns exec "$ROUTER" sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward'

lab_log 'Router-on-a-stick interfaces and routes'
ip netns exec "$ROUTER" ip -brief address show
ip netns exec "$ROUTER" ip route show
lab_show_vlan_state "$SW"

lab_log 'Connectivity inside each VLAN'
for vlan in "${vlans[@]}"; do
  third="$(lab_octet "$vlan")"
  lab_ping "l09_v${vlan}a" "192.168.${third}.11"
  lab_ping "l09_v${vlan}b" "192.168.${third}.10"
done

lab_log 'Routing between VLAN2, VLAN3 and VLAN4'
lab_ping l09_v2a "192.168.$(lab_octet 3).10"
lab_ping l09_v3a "192.168.$(lab_octet 4).10"
lab_ping l09_v4a "192.168.$(lab_octet 2).11"

lab_log 'Host routing tables'
for host in l09_v2a l09_v3a l09_v4a; do
  echo "--- $host ---"
  ip netns exec "$host" ip route show
done

lab_log 'Lab 09 completed.'
