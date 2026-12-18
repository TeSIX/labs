#!/usr/bin/env bash
# Lab 12 extension: end-to-end DHCPv6 Prefix Delegation (IA_PD).
# upstream dhcp6s -> requesting router (dhclient -P) -> dnsmasq RA/DHCPv6 -> hosts
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
# shellcheck source=../lib/dhcp.sh
source "$LAB_ROOT/lib/dhcp.sh"
lab_init 12
lab_require_cmd ping dnsmasq dhclient dhcp6s sysctl timeout unshare mount python3

R=l12_pd_r
SW=l12_pd_s
SRV=l12_pd_server
C0=l12_pd_c0
C1=l12_pd_c1
for ns in "$R" "$SW" "$SRV" "$C0" "$C1"; do
  lab_new_ns "$ns"
done

# WAN: the upstream server and the requesting router.
lab_veth_pair "$R" "$SRV" wan0 eth0
wan_mac=02:00:00:12:34:56
# Set the MAC while the interface is down so dhclient's DUID-LL is deterministic.
ip netns exec "$R" ip link set dev wan0 down
ip netns exec "$R" ip link set dev wan0 address "$wan_mac"
ip netns exec "$R" ip link set dev wan0 up
wan_router=2001:db8:ffff::1
wan_server=2001:db8:ffff::10
lab_addr "$R" wan0 "$wan_router/64"
lab_addr "$SRV" eth0 "$wan_server/64"

# LAN: requesting router <-> Linux bridge <-> two stateless clients.
lab_veth_pair "$R" "$SW" lan0 trunk0
lab_bridge "$SW" br0
lab_enslave "$SW" br0 trunk0
for client in "$C0" "$C1"; do
  lab_veth_pair "$client" "$SW" eth0 "p${client##*_}"
  lab_enslave "$SW" br0 "p${client##*_}"
  ip netns exec "$client" sysctl -q -w net.ipv6.conf.eth0.accept_ra=1
  ip netns exec "$client" sysctl -q -w net.ipv6.conf.eth0.autoconf=1
  ip netns exec "$client" sysctl -q -w net.ipv6.conf.eth0.accept_ra_defroute=1
done
ip netns exec "$R" sh -c 'echo 1 > /proc/sys/net/ipv6/conf/all/forwarding'

# The server delegates a documentation /48. The client derives /64 with
# SLA ID 1, so the router's LAN address is known before the downstream RA starts.
delegated=2001:db8:1234::/48
lan_prefix=2001:db8:1234:1::/64
lan_router=2001:db8:1234:1::1
duid="00:03:00:01:${wan_mac}"
server_config="$LAB_RUN_DIR/dhcp6s.conf"
cat > "$server_config" <<EOF
option domain-name-servers ${lan_router};
host cpe {
    duid ${duid};
    prefix ${delegated} infinity;
};
EOF

# dhcp6s keeps its DUID in /var/lib/dhcpv6. Hide that directory with a private
# tmpfs and bind only this run's state directory into it. No host state file is
# read or written. The control key and PID file are also run-directory local.
state_dir="$LAB_RUN_DIR/dhcp6s-state"
mkdir -p "$state_dir"
server_log="$LAB_RUN_DIR/dhcp6s.log"
LAB_STATE_DIR="$state_dir" \
LAB_SERVER_NS="$SRV" \
LAB_SERVER_CONFIG="$server_config" \
LAB_SERVER_PID="$LAB_RUN_DIR/dhcp6s.pid" \
LAB_SERVER_KEY="$LAB_RUN_DIR/dhcp6sctlkey" \
unshare --mount --propagation private bash -c '
  set -e
  mount -t tmpfs tmpfs /var/lib
  mkdir -p /var/lib/dhcpv6
  mount --bind "$LAB_STATE_DIR" /var/lib/dhcpv6
  exec ip netns exec "$LAB_SERVER_NS" dhcp6s -f -d \
    -c "$LAB_SERVER_CONFIG" -P "$LAB_SERVER_PID" \
    -k "$LAB_SERVER_KEY" -p 15470 eth0
' > "$server_log" 2>&1 &
server_pid=$!
lab_register_pid "$server_pid"
sleep 2
if ! kill -0 "$server_pid" 2>/dev/null; then
  cat "$server_log" >&2 || true
  lab_die 'dhcp6s failed to start; check wide-dhcpv6-server and mount namespace support.'
fi

# Request IA_PD on wan0. The hook in lib/dhclient-script.sh derives and assigns
# lan_prefix/lan_router on lan0; it does not modify the host's resolver.
export LAB_PD_INTERFACE=lan0
export LAB_PD_SLA_ID=1
export LAB_PD_SLA_LEN=16
export LAB_PD_IFID=1
lab_run_dhclient "$R" wan0 6-pd "$LAB_RUN_DIR"
unset LAB_PD_INTERFACE LAB_PD_SLA_ID LAB_PD_SLA_LEN LAB_PD_IFID

if ! ip netns exec "$R" ip -6 address show dev lan0 | grep -Fq "$lan_router"; then
  lab_die "IA_PD did not configure $lan_router on $R/lan0"
fi
lab_log "Delegated $delegated; downstream prefix $lan_prefix; router $lan_router"

# dnsmasq now has a real address from which to construct the downstream /64.
# ra-stateless gives hosts SLAAC addresses and DNS through DHCPv6 Information-request.
downstream_config="$LAB_RUN_DIR/dnsmasq-pd-lan.conf"
cat > "$downstream_config" <<EOF
interface=lan0
bind-interfaces
enable-ra
dhcp-range=::,constructor:lan0,ra-stateless
dhcp-option=option6:dns-server,[${lan_router}]
EOF
lab_start_dnsmasq "$R" "$downstream_config" \
  "$LAB_RUN_DIR/pd-lan.leases" "$LAB_RUN_DIR/dnsmasq-pd-lan.log" 53
sleep 2

client_v6() {
  ip netns exec "$1" ip -6 -o address show dev eth0 scope global |
    awk 'NR == 1 {sub(/\/.*/, "", $4); print $4}'
}
wait_for_v6() {
  local ns="$1" attempt
  for attempt in {1..20}; do
    if [[ -n "$(client_v6 "$ns")" ]] && \
      ! ip netns exec "$ns" ip -6 address show dev eth0 scope global | grep -q tentative; then
      # Do not ping while DAD is still resolving the newly assigned address.
      sleep 1
      return 0
    fi
    sleep 1
  done
  lab_die "No delegated-prefix IPv6 address appeared on $ns/eth0"
}

lab_run_dhclient "$C0" eth0 6-stateless "$LAB_RUN_DIR"
lab_run_dhclient "$C1" eth0 6-stateless "$LAB_RUN_DIR"
wait_for_v6 "$C0"
wait_for_v6 "$C1"
ip0="$(client_v6 "$C0")"
ip1="$(client_v6 "$C1")"

# Check membership in the delegated-derived prefix, not merely any global address.
for address in "$ip0" "$ip1"; do
  python3 - "$address" "$lan_prefix" <<'PY'
import ipaddress
import sys
address = ipaddress.IPv6Address(sys.argv[1])
prefix = ipaddress.IPv6Network(sys.argv[2])
if address not in prefix:
    raise SystemExit(f"{address} is outside delegated prefix {prefix}")
PY
done

lab_log "IA_PD clients: $C0=$ip0, $C1=$ip1"
lab_ping "$C0" "$lan_router"
lab_ping "$C0" "$ip1"
lab_show_dhcp_leases "$LAB_RUN_DIR/$R.leases"
lab_show_dhcp_leases "$LAB_RUN_DIR/pd-lan.leases"
echo '--- downstream DNS options ---'
cat "$LAB_RUN_DIR/$C0.dns"
echo '--- dhcp6s log ---'
cat "$server_log" || true

lab_log 'Lab 12 IA_PD extension completed.'
