#!/usr/bin/env bash
# DHCP server/client helpers for disposable network namespaces.

# shellcheck shell=bash

if [[ -z "${LAB_DHCP_LOADED:-}" ]]; then
  LAB_DHCP_LOADED=1

  lab_start_dnsmasq() {
    local ns="$1" config="$2" lease="$3" log="$4" dns_port="${5:-0}"
    # stateless DHCPv6 may legitimately produce no lease records; still create
    # the file so report generation does not emit a misleading missing-file warning.
    : >> "$lease"
    # Validate before launching a background process so a malformed generated
    # configuration produces a useful error instead of a silent DHCP timeout.
    ip netns exec "$ns" dnsmasq --test --conf-file="$config"
    ip netns exec "$ns" dnsmasq --no-daemon --port="$dns_port" --no-resolv --no-hosts \
      --conf-file="$config" --dhcp-leasefile="$lease" >"$log" 2>&1 &
    local pid=$!
    lab_register_pid "$pid"
    sleep 1
    if ! kill -0 "$pid" 2>/dev/null; then
      cat "$log" >&2 || true
      lab_die "dnsmasq failed to start in $ns"
    fi
  }

  lab_run_dhclient() {
    local ns="$1" interface="$2" mode="$3" directory="$4"
    local -a args=(-1 -v
      -lf "$directory/$ns.leases"
      -pf "$directory/$ns.pid"
      -cf "$directory/empty-dhclient.conf"
      -sf "$LAB_ROOT/lib/dhclient-script.sh")
    case "$mode" in
      4)
        args+=(-4)
        ;;
      6-stateless)
        args+=(-6 -S -df "$directory/$ns.duid")
        ;;
      6-stateful)
        args+=(-6 -N --address-prefix-len 64 -df "$directory/$ns.duid")
        ;;
      6-pd)
        # DUID-LL is deterministic from the lab interface MAC, allowing the
        # wide-dhcpv6 server host entry to be generated before the client starts.
        args+=(-6 -P -D LL -df "$directory/$ns.duid")
        ;;
      *)
        lab_die "Unknown DHCP client mode: $mode"
        ;;
    esac
    : > "$directory/empty-dhclient.conf"
    : > "$directory/$ns.leases"
    : > "$directory/$ns.dns"
    : > "$directory/$ns.client.log"
    lab_log "DHCP client $ns/$interface mode=$mode"
    if ! timeout 40 env \
      LAB_DHCLIENT_LOG="$directory/$ns.client.log" \
      LAB_DNS_FILE="$directory/$ns.dns" \
      ip netns exec "$ns" dhclient "${args[@]}" "$interface"; then
      cat "$directory/$ns.client.log" >&2 || true
      return 1
    fi
    # dhclient normally daemonizes after BOUND. Keep its PID in the lab's
    # cleanup list so deleting a namespace cannot be blocked by a client left
    # behind. The lease and configured address remain valid for the lab.
    if [[ -r "$directory/$ns.pid" ]]; then
      local client_pid
      client_pid="$(cat "$directory/$ns.pid")"
      if [[ "$client_pid" =~ ^[0-9]+$ ]]; then
        lab_register_pid "$client_pid"
      fi
    fi
    ip netns exec "$ns" ip -brief address show dev "$interface"
    ip netns exec "$ns" ip route show
    ip netns exec "$ns" ip -6 route show
    echo 'DNS received by the lab client:'
    cat "$directory/$ns.dns"
  }

  lab_show_dhcp_leases() {
    local lease="$1"
    if [[ -f "$lease" ]]; then
      cat "$lease"
    else
      lab_warn "No lease file at $lease"
    fi
  }
fi
