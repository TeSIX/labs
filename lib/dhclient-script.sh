#!/bin/sh
# Safe dhclient event script for the lab network namespaces.
# Unlike the distribution script it never rewrites /etc/resolv.conf or reads
# host DHCP hooks. DNS results are written to LAB_DNS_FILE for inspection.

LAB_LOG=${LAB_DHCLIENT_LOG:-/tmp/debian-lab-dhclient.log}
LAB_DNS_FILE=${LAB_DNS_FILE:-/tmp/debian-lab-dns.conf}

log() {
  printf '%s reason=%s interface=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${reason:-unknown}" "${interface:-unknown}" >> "$LAB_LOG"
}

write_dns() {
  servers=$1
  : > "$LAB_DNS_FILE"
  for server in $servers; do
    printf 'nameserver %s\n' "$server" >> "$LAB_DNS_FILE"
  done
}

mask_prefix() {
  python3 - "$1" <<'PY'
import ipaddress
import sys
print(ipaddress.IPv4Network("0.0.0.0/" + sys.argv[1]).prefixlen)
PY
}

log
case "${reason:-}" in
  PREINIT|PREINIT6)
    ip link set dev "$interface" up
    ;;
  BOUND|RENEW|REBIND|REBOOT)
    if [ -n "${new_ip_address:-}" ]; then
      mask=${new_subnet_mask:-255.255.255.0}
      prefix=$(mask_prefix "$mask")
      ip address replace "$new_ip_address/$prefix" dev "$interface"
    fi
    if [ -n "${new_routers:-}" ]; then
      # The first router is sufficient for these single-gateway lab networks.
      set -- $new_routers
      ip route replace default via "$1" dev "$interface"
    fi
    write_dns "${new_domain_name_servers:-}"
    ;;
  BOUND6|RENEW6|REBIND6|REBOOT6)
    for address in ${new_ip6_address:-}; do
      prefix_len=${new_ip6_prefixlen:-64}
      ip -6 address replace "$address/$prefix_len" dev "$interface"
    done
    # Without a downstream override, retain the traditional safe behaviour:
    # record a delegated prefix as a route on the requesting interface.
    if [ -n "${new_ip6_prefix:-}" ] && [ -z "${LAB_PD_INTERFACE:-}" ]; then
      ip -6 route replace "$new_ip6_prefix" dev "$interface"
    fi
    # For the IA_PD lab, derive a /64 (or another requested prefix length) on
    # LAB_PD_INTERFACE. The Python helper uses only documentation prefixes and
    # the disposable namespace; it never touches the host resolver or /etc.
    if [ -n "${new_ip6_prefix:-}" ] && [ -n "${LAB_PD_INTERFACE:-}" ]; then
      if python3 - "$new_ip6_prefix" "$LAB_PD_INTERFACE" \
        "${LAB_PD_SLA_ID:-1}" "${LAB_PD_SLA_LEN:-16}" "${LAB_PD_IFID:-1}" <<'PY'
import ipaddress
import subprocess
import sys

prefix_text = sys.argv[1].split()[0]
interface = sys.argv[2]
sla_id = int(sys.argv[3])
sla_len = int(sys.argv[4])
ifid = int(sys.argv[5])
delegated = ipaddress.IPv6Network(prefix_text, strict=False)
new_len = delegated.prefixlen + sla_len
if sla_len < 0 or new_len > 128:
    raise ValueError("delegated prefix and SLA length do not fit in IPv6")
if sla_len == 0:
    if sla_id != 0:
        raise ValueError("SLA ID must be zero when SLA length is zero")
elif not 0 <= sla_id < (1 << sla_len):
    raise ValueError("SLA ID does not fit in the requested SLA field")
shift = 128 - new_len
derived_int = int(delegated.network_address) | (sla_id << shift)
derived = ipaddress.IPv6Network((derived_int, new_len))
address = derived.network_address + ifid
if address not in derived:
    raise ValueError("interface ID is outside the derived prefix")
subprocess.run(
    ["ip", "-6", "address", "replace", f"{address}/{new_len}", "dev", interface],
    check=True,
)
subprocess.run(
    ["ip", "-6", "route", "replace", str(derived), "dev", interface],
    check=True,
)
print(f"PD delegated={delegated} derived={derived} address={address}")
PY
      then
        :
      else
        log "PD configuration failed"
        exit 1
      fi
    fi
    dns_servers=${new_dhcp6_name_servers:-${new_domain_name_servers:-}}
    write_dns "$dns_servers"
    ;;
  EXPIRE|RELEASE|STOP)
    if [ -n "${old_ip_address:-}" ]; then
      mask=${old_subnet_mask:-255.255.255.0}
      prefix=$(mask_prefix "$mask")
      ip address del "$old_ip_address/$prefix" dev "$interface" 2>/dev/null || true
    fi
    ;;
  EXPIRE6|RELEASE6|STOP6)
    # This is safe because dhclient-script is used only in disposable lab namespaces.
    ip -6 address flush dev "$interface" scope global 2>/dev/null || true
    ;;
  *)
    log "unhandled event ${reason:-unknown}"
    ;;
esac
exit 0
