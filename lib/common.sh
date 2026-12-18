#!/usr/bin/env bash
# Common, deliberately namespace-local helpers for the Debian lab scripts.
# This file is sourced by lab scripts; it is not meant to be executed directly.

# shellcheck shell=bash

if [[ -z "${LAB_COMMON_LOADED:-}" ]]; then
  LAB_COMMON_LOADED=1

  lab_log() {
    printf '\n==> %s\n' "$*"
  }

  lab_warn() {
    printf 'WARNING: %s\n' "$*" >&2
  }

  lab_die() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
  }

  lab_require_root() {
    if (( EUID != 0 )); then
      lab_die "Run this script with sudo (the lab uses network namespaces)."
    fi
  }

  lab_require_cmd() {
    local cmd
    for cmd in "$@"; do
      command -v "$cmd" >/dev/null 2>&1 || lab_die "Missing command: $cmd. Run install.sh first."
    done
  }

  lab_load_variant() {
    local raw="${LAB_VARIANT:-${N:-12}}"
    if [[ ! "$raw" =~ ^[0-9]{1,2}$ ]]; then
      lab_die "LAB_VARIANT must be one or two decimal digits (for example 07 or 12)."
    fi
    N_NUM=$((10#$raw))
    N=$(printf '%02d' "$N_NUM")
    export N N_NUM
  }

  # Return the decimal third octet used by the original [N+offset] notation.
  lab_octet() {
    local offset="${1:-0}"
    local value=$((N_NUM + offset))
    if (( value < 0 || value > 255 )); then
      lab_die "N+$offset does not fit in an IPv4 octet."
    fi
    printf '%d' "$value"
  }

  lab_ipv4_network() {
    printf '192.168.%s.0/24' "$(lab_octet "$1")"
  }

  # A documentation-only IPv6 /64 prefix. The numeric third hextet keeps the
  # result valid for every variant instead of interpolating decimal digits into
  # an arbitrary IPv6 address.
  lab_ipv6_prefix() {
    local offset="${1:-20}"
    local value=$((N_NUM + offset))
    if (( value > 65535 )); then
      lab_die "IPv6 prefix offset is too large."
    fi
    printf '2001:db8:%04x:0000::/64' "$value"
  }

  lab_ipv6_host() {
    local prefix="$1"
    local host="${2:-1}"
    local base="${prefix%%/*}"
    base="${base%::}"
    printf '%s::%x/%s' "$base" "$host" "${prefix##*/}"
  }

  lab_cleanup_stale() {
    local ns
    while IFS= read -r ns; do
      [[ -n "$ns" ]] && ip netns del "$ns" 2>/dev/null || true
    done < <(ip netns list 2>/dev/null | awk -v p="${LAB_NS_PREFIX}" 'index($1, p) == 1 {print $1}')
  }

  lab_new_ns() {
    local ns="$1"
    ip netns add "$ns"
    LAB_NAMESPACES+=("$ns")
    ip netns exec "$ns" ip link set lo up
  }

  # Create a veth pair and move its ends into two existing namespaces.
  # Interface names are local to each namespace and can therefore be reused.
  lab_veth_pair() {
    local ns_a="$1" ns_b="$2" if_a="$3" if_b="$4"
    LAB_LINK_SEQ=$((LAB_LINK_SEQ + 1))
    local left="v${LAB_ID}x${LAB_LINK_SEQ}a"
    local right="v${LAB_ID}x${LAB_LINK_SEQ}b"
    ip link add "$left" type veth peer name "$right"
    ip link set "$left" netns "$ns_a"
    ip link set "$right" netns "$ns_b"
    ip netns exec "$ns_a" ip link set "$left" name "$if_a"
    ip netns exec "$ns_b" ip link set "$right" name "$if_b"
    ip netns exec "$ns_a" ip link set "$if_a" up
    ip netns exec "$ns_b" ip link set "$if_b" up
  }

  lab_bridge() {
    local ns="$1" name="$2" vlan_filtering="${3:-0}" stp="${4:-0}"
    # Set options after creation as well as supporting creation-time options on
    # older iproute2 versions. This also gives a useful error on kernels built
    # without CONFIG_BRIDGE_VLAN_FILTERING.
    if [[ "$vlan_filtering" == "1" ]] && command -v modprobe >/dev/null 2>&1; then
      # Some Debian kernels provide these as modules rather than built-ins.
      modprobe bridge 2>/dev/null || true
      modprobe 8021q 2>/dev/null || true
    fi
    ip netns exec "$ns" ip link add name "$name" type bridge
    if [[ "$vlan_filtering" == "1" ]]; then
      if ! ip netns exec "$ns" ip link set dev "$name" type bridge vlan_filtering 1; then
        lab_die "This kernel does not support 802.1Q bridge VLAN filtering. Use the Debian 13 generic kernel (CONFIG_BRIDGE_VLAN_FILTERING=y)."
      fi
    fi
    if [[ "$stp" == "1" ]]; then
      if ! ip netns exec "$ns" ip link set dev "$name" type bridge stp_state 1; then
        lab_die "This kernel does not support the Linux bridge STP state."
      fi
    fi
    ip netns exec "$ns" ip link set "$name" up
  }

  lab_enslave() {
    local ns="$1" bridge="$2" port="$3"
    ip netns exec "$ns" ip link set dev "$port" master "$bridge"
    ip netns exec "$ns" ip link set dev "$port" up
  }

  lab_addr() {
    local ns="$1" interface="$2" address="$3"
    ip netns exec "$ns" ip address replace "$address" dev "$interface"
    ip netns exec "$ns" ip link set dev "$interface" up
  }

  lab_route() {
    local ns="$1" gateway="$2" interface="$3"
    ip netns exec "$ns" ip route replace default via "$gateway" dev "$interface"
  }

  lab_ping() {
    local ns="$1" destination="$2"
    ip netns exec "$ns" ping -c 1 -W 2 "$destination"
  }

  lab_show_addr() {
    local ns="$1"
    ip netns exec "$ns" ip -brief address show
    ip netns exec "$ns" ip route show
    ip netns exec "$ns" ip -6 route show
  }

  lab_register_pid() {
    LAB_PIDS+=("$1")
  }

  lab_cleanup() {
    local pid ns
    if ((${#LAB_PIDS[@]})); then
      for pid in "${LAB_PIDS[@]}"; do
        kill "$pid" 2>/dev/null || true
      done
      # Give daemonized dhclient/dnsmasq processes a moment to leave the
      # namespace before ip netns del checks for busy references.
      sleep 1
      for pid in "${LAB_PIDS[@]}"; do
        wait "$pid" 2>/dev/null || true
      done
    fi
    while ((${#LAB_NAMESPACES[@]})); do
      local last=$((${#LAB_NAMESPACES[@]} - 1))
      ns="${LAB_NAMESPACES[$last]}"
      unset "LAB_NAMESPACES[$last]"
      ip netns del "$ns" 2>/dev/null || true
    done
    if [[ -n "${LAB_RUN_DIR:-}" && -d "$LAB_RUN_DIR" ]]; then
      rm -rf -- "$LAB_RUN_DIR"
    fi
  }

  lab_on_exit() {
    local rc=$?
    trap - EXIT INT TERM
    if [[ "${LAB_KEEP:-0}" == "1" ]]; then
      lab_warn "LAB_KEEP=1: namespaces were left for inspection. Run: sudo bash $LAB_ROOT/labs/cleanup.sh $LAB_ID"
      if ((${#LAB_PIDS[@]})); then
        kill "${LAB_PIDS[@]}" 2>/dev/null || true
      fi
    else
      lab_cleanup
    fi
    exit "$rc"
  }

  lab_init() {
    lab_require_root
    lab_require_cmd ip python3
    LAB_ID="$1"
    [[ "$LAB_ID" =~ ^[0-9]{2}$ ]] || lab_die "Internal lab id must contain two digits."
    LAB_NS_PREFIX="l${LAB_ID}_"
    LAB_LINK_SEQ=0
    LAB_NAMESPACES=()
    LAB_PIDS=()
    LAB_RUN_DIR="${TMPDIR:-/tmp}/debian-labs-${LAB_ID}-$$"
    if [[ -z "${LAB_VARIANT:-}" && -z "${N:-}" && -f "$LAB_ROOT/config/lab.env" ]]; then
      # The config file is intentionally a small, editable shell fragment.
      # shellcheck disable=SC1091
      source "$LAB_ROOT/config/lab.env"
    fi
    lab_load_variant
    lab_cleanup_stale
    mkdir -p -- "$LAB_RUN_DIR"
    chmod 700 "$LAB_RUN_DIR"
    trap lab_on_exit EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    lab_log "Lab $LAB_ID, variant N=$N; all network changes are namespace-local"
  }
fi
