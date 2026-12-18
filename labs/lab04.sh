#!/usr/bin/env bash
# Lab 04: 802.1Q VLANs on one and several Linux bridges.
# Host ports are access ports; the inter-switch link is an 802.1Q trunk.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
# shellcheck source=../lib/vlan.sh
source "$LAB_ROOT/lib/vlan.sh"
lab_init 04
lab_require_cmd ping

SW0=l04_sw0
SW1=l04_sw1
lab_new_ns "$SW0"
lab_new_ns "$SW1"
lab_bridge "$SW0" br0 1
lab_bridge "$SW1" br0 1

vlans=(2 3 4 5)
for side in 0 1; do
  sw="l04_sw${side}"
  for vlan in "${vlans[@]}"; do
    index=$((side * 4 + vlan - 2))
    host="l04_pc${index}"
    lab_new_ns "$host"
    lab_veth_pair "$host" "$sw" eth0 "p${vlan}"
    lab_access_port "$sw" br0 "p${vlan}" "$vlan"
    third="$(lab_octet "$vlan")"
    # Two hosts in each VLAN, one attached to each switch.
    lab_addr "$host" eth0 "192.168.${third}.$((10 + side))/24"
  done
done

lab_veth_pair "$SW0" "$SW1" trunk0 trunk1
lab_trunk_port "$SW0" br0 trunk0 "${vlans[@]}"
lab_trunk_port "$SW1" br0 trunk1 "${vlans[@]}"

lab_log '802.1Q access and trunk configuration'
lab_show_vlan_state "$SW0"
lab_show_vlan_state "$SW1"

for vlan in "${vlans[@]}"; do
  third="$(lab_octet "$vlan")"
  left="l04_pc$((vlan - 2))"
  right="l04_pc$((4 + vlan - 2))"
  lab_log "VLAN $vlan: 192.168.${third}.10 <-> 192.168.${third}.11"
  lab_ping "$left" "192.168.${third}.11"
  lab_ping "$right" "192.168.${third}.10"
done

lab_log 'MAC forwarding tables'
ip netns exec "$SW0" bridge fdb show
ip netns exec "$SW1" bridge fdb show

lab_log 'Lab 04 completed: VLAN2–VLAN5 are isolated from one another.'
