#!/usr/bin/env bash
# Lab 05: VTP/DTP -> explicit, static 802.1Q provisioning on Debian.
# VTP and DTP are Cisco protocols and are deliberately NOT emulated. This
# script shows the Debian equivalent: the same VLAN database is installed on
# every switch and trunks are configured explicitly.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
# shellcheck source=../lib/vlan.sh
source "$LAB_ROOT/lib/vlan.sh"
lab_init 05
lab_require_cmd ping

lab_warn 'VTP and DTP are Cisco proprietary; Debian uses static VLAN/trunk configuration.'
lab_warn 'The server/client and dynamic-mode steps below are documentation analogies, not VTP/DTP packets.'

SW0=l05_sw0
SW1=l05_sw1
lab_new_ns "$SW0"
lab_new_ns "$SW1"
lab_bridge "$SW0" br0 1
lab_bridge "$SW1" br0 1

vlans=(2 3 4 5)
for side in 0 1; do
  sw="l05_sw${side}"
  for vlan in "${vlans[@]}"; do
    index=$((side * 4 + vlan - 2))
    host="l05_pc${index}"
    lab_new_ns "$host"
    lab_veth_pair "$host" "$sw" eth0 "p${vlan}"
    lab_access_port "$sw" br0 "p${vlan}" "$vlan"
    third="$(lab_octet "$vlan")"
    lab_addr "$host" eth0 "192.168.${third}.$((10 + side))/24"
  done
done

lab_veth_pair "$SW0" "$SW1" trunk0 trunk1
lab_trunk_port "$SW0" br0 trunk0 "${vlans[@]}"
lab_trunk_port "$SW1" br0 trunk1 "${vlans[@]}"

# Lab-local descriptions of the Cisco roles. They are not applied to a host.
cat > "$LAB_RUN_DIR/vtp-domain.conf" <<EOF
domain=debian-lab-${N}
mode=server
revision=1
vlans=2,3,4,5
# Debian applies this database explicitly to both switches.
EOF
cat > "$LAB_RUN_DIR/dtp-mode.conf" <<EOF
# Explicit trunk is the safe Debian replacement for dynamic auto/desirable.
link=trunk0 <-> trunk1
mode=trunk
allowed_vlans=2,3,4,5
EOF

lab_log 'Static VLAN database (the Debian replacement for VTP synchronization)'
cat "$LAB_RUN_DIR/vtp-domain.conf"
cat "$LAB_RUN_DIR/dtp-mode.conf"
lab_show_vlan_state "$SW0"
lab_show_vlan_state "$SW1"

for vlan in "${vlans[@]}"; do
  third="$(lab_octet "$vlan")"
  lab_ping "l05_pc$((vlan - 2))" "192.168.${third}.11"
done

lab_log 'Lab 05 completed. For a real multi-switch VTP/DTP lab use Cisco equipment.'
