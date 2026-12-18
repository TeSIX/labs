#!/usr/bin/env bash
# Lab 01: Cisco IOS -> Debian/Linux basic network-device administration.
# The original console/AUX/VTY password steps are represented by safe local
# administration examples; this script does not change the VM's hostname,
# passwords, SSH configuration or timezone.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
lab_init 01
lab_require_cmd ping

ROUTER="l01_router"
CLIENT="l01_client"
lab_new_ns "$ROUTER"
lab_new_ns "$CLIENT"
lab_veth_pair "$ROUTER" "$CLIENT" eth0 eth0

third="$(lab_octet 0)"
router_ip="192.168.${third}.1"
client_ip="192.168.${third}.2"
lab_addr "$ROUTER" eth0 "${router_ip}/24"
lab_addr "$CLIENT" eth0 "${client_ip}/24"
lab_route "$CLIENT" "$router_ip" eth0
ip netns exec "$ROUTER" sh -c 'echo 1 > /proc/sys/net/ipv4/ip_forward'

# A lab-local configuration file is the Debian analogue of "write memory".
# It is deliberately not installed into /etc.
cat > "$LAB_RUN_DIR/router.conf" <<EOF
# Lab 01 persistent configuration example; not applied to the host.
hostname=debian-router-${N}
banner.login=Authorized lab users only
banner.motd=Debian 13 network laboratory
timezone=Europe/Paris
interface=eth0
address=${router_ip}/24
EOF
chmod 600 "$LAB_RUN_DIR/router.conf"

lab_log '1. Linux CLI and interface information'
ip netns exec "$ROUTER" ip -details link show
ip netns exec "$ROUTER" ip address show
ip netns exec "$ROUTER" ip route show

lab_log '2. Addressing and connectivity (FastEthernet analogue)'
lab_ping "$CLIENT" "$router_ip"
lab_ping "$ROUTER" "$client_ip"
ip netns exec "$CLIENT" ip neighbour show

lab_log '3. Remote-administration commands (read-only)'
# SSH is the secure replacement for Telnet/VTY. Do not enable Telnet in a lab
# or on a production VM.
ip netns exec "$ROUTER" ss -lntup || true

lab_log '4. Lab-local saved configuration'
cat "$LAB_RUN_DIR/router.conf"
printf 'Host hostname (unchanged): '; hostname
printf 'Host timezone (unchanged): '; timedatectl show -p Timezone --value 2>/dev/null || true

lab_log 'Lab 01 completed. Use LAB_KEEP=1 to inspect the namespaces.'
