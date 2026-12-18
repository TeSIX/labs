#!/usr/bin/env bash
# Lab 12: SLAAC, stateless DHCPv6 and stateful DHCPv6 (IA_NA).
# dnsmasq supplies both Router Advertisements and DHCPv6 in isolated namespaces.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LAB_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$LAB_ROOT/lib/common.sh"
# shellcheck source=../lib/dhcp.sh
source "$LAB_ROOT/lib/dhcp.sh"
lab_init 12
lab_require_cmd ping dnsmasq dhclient sysctl timeout

wait_for_v6() {
  local ns="$1" interface="$2" attempt
  for attempt in {1..20}; do
    if ip netns exec "$ns" ip -6 -o address show dev "$interface" scope global | grep -q . && \
      ! ip netns exec "$ns" ip -6 address show dev "$interface" scope global | grep -q tentative; then
      sleep 1
      return 0
    fi
    sleep 1
  done
  lab_die "No global IPv6 address appeared on $ns/$interface"
}

client_v6() {
  ip netns exec "$1" ip -6 -o address show dev eth0 scope global |
    awk 'NR == 1 {sub(/\/.*/, "", $4); print $4}'
}

run_mode() {
  local mode="$1" offset="$2"
  local tag="${mode//-/_}"
  local router="l12_${tag}_r" sw="l12_${tag}_s"
  local c0="l12_${tag}_c0" c1="l12_${tag}_c1"
  local ns
  for ns in "$router" "$sw" "$c0" "$c1"; do
    lab_new_ns "$ns"
  done
  lab_bridge "$sw" br0
  lab_veth_pair "$router" "$sw" eth0 trunk0
  lab_enslave "$sw" br0 trunk0
  lab_veth_pair "$c0" "$sw" eth0 p0
  lab_veth_pair "$c1" "$sw" eth0 p1
  lab_enslave "$sw" br0 p0
  lab_enslave "$sw" br0 p1

  local prefix base router_address dns_address
  prefix="$(lab_ipv6_prefix "$offset")"
  base="${prefix%%/*}"
  router_address="$(lab_ipv6_host "$prefix" 1)"
  # Use the router itself as the lab DNS endpoint. Advertising an unassigned
  # ::53 address would make the DHCP option point to a nonexistent server.
  dns_address="${router_address%/*}"
  lab_addr "$router" eth0 "$router_address"
  ip netns exec "$router" sh -c 'echo 1 > /proc/sys/net/ipv6/conf/all/forwarding'

  local client_mode=none autoconf=1
  case "$mode" in
    slaac)
      client_mode=none
      ;;
    stateless)
      client_mode=6-stateless
      ;;
    stateful)
      client_mode=6-stateful
      autoconf=0
      ;;
    *)
      lab_die "Unknown IPv6 mode $mode"
      ;;
  esac
  for ns in "$c0" "$c1"; do
    ip netns exec "$ns" sysctl -q -w net.ipv6.conf.eth0.accept_ra=1
    ip netns exec "$ns" sysctl -q -w net.ipv6.conf.eth0.autoconf="$autoconf"
    ip netns exec "$ns" sysctl -q -w net.ipv6.conf.eth0.accept_ra_defroute=1
  done

  local config="$LAB_RUN_DIR/dnsmasq-${tag}.conf"
  {
    echo 'interface=eth0'
    echo 'bind-interfaces'
    echo 'enable-ra'
    case "$mode" in
      slaac)
        # No end address: RA-only mode gives SLAAC without a DHCPv6 pool.
        echo 'dhcp-range=::,constructor:eth0,ra-only'
        ;;
      stateless)
        # SLAAC for the address, DHCPv6 Information-request for DNS/options.
        echo 'dhcp-range=::,constructor:eth0,ra-stateless'
        echo "dhcp-option=option6:dns-server,[${dns_address}]"
        ;;
      stateful)
        # A real pool and default RA mode request IA_NA addresses.
        echo "dhcp-range=${base}100,${base}200,64,12h"
        echo "dhcp-option=option6:dns-server,[${dns_address}]"
        ;;
    esac
  } > "$config"

  lab_log "IPv6 mode=$mode prefix=$prefix"
  # Port 53 is namespace-local; it makes the advertised DNS endpoint real,
  # while --no-resolv/--no-hosts keep this lab independent of host DNS.
  lab_start_dnsmasq "$router" "$config" "$LAB_RUN_DIR/${tag}.leases" "$LAB_RUN_DIR/dnsmasq-${tag}.log" 53

  if [[ "$client_mode" != none ]]; then
    lab_run_dhclient "$c0" eth0 "$client_mode" "$LAB_RUN_DIR"
    lab_run_dhclient "$c1" eth0 "$client_mode" "$LAB_RUN_DIR"
  fi
  wait_for_v6 "$c0" eth0
  wait_for_v6 "$c1" eth0

  local ip0 ip1
  ip0="$(client_v6 "$c0")"
  ip1="$(client_v6 "$c1")"
  [[ -n "$ip0" && -n "$ip1" ]] || lab_die "IPv6 address detection failed in $mode mode."
  lab_log "Clients: $c0=$ip0, $c1=$ip1; router=$router_address"
  lab_ping "$c0" "${router_address%/*}"
  lab_ping "$c0" "$ip1"
  ip netns exec "$c0" ip -6 address show dev eth0
  ip netns exec "$c0" ip -6 route show
  if [[ "$mode" == stateful || "$mode" == stateless ]]; then
    lab_show_dhcp_leases "$LAB_RUN_DIR/${tag}.leases"
    echo "DNS for $c0:"
    cat "$LAB_RUN_DIR/$c0.dns"
  fi
}

run_mode slaac 20
run_mode stateless 21
run_mode stateful 22

cat <<'EOF'
Prefix delegation (IA_PD) note:
The three modes above cover SLAAC, stateless DHCPv6 and stateful IA_NA address
assignment. dnsmasq can consume an already delegated prefix, but it is not a
full upstream IA_PD delegating server. For the original prefix-delegation step,
run labs/lab12-pd.sh (wide-dhcpv6-server + dhclient -6 -P), or see the manual
Kea/wide-dhcpv6 recipe in docs/PREFIX-DELEGATION.md.
EOF

lab_log 'Lab 12 completed.'
