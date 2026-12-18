#!/usr/bin/env bash
# 802.1Q helpers. All commands run inside the selected network namespace.

# shellcheck shell=bash

if [[ -z "${LAB_VLAN_LOADED:-}" ]]; then
  LAB_VLAN_LOADED=1

  lab_vlan_delete_default() {
    local ns="$1" port="$2"
    ip netns exec "$ns" bridge vlan del dev "$port" vid 1 self 2>/dev/null || true
    ip netns exec "$ns" bridge vlan del dev "$port" vid 1 master 2>/dev/null || true
  }

  # An access port receives untagged frames from its attached host and tags
  # them with the configured VLAN inside the bridge.
  lab_access_port() {
    local ns="$1" bridge="$2" port="$3" vlan="$4"
    lab_enslave "$ns" "$bridge" "$port"
    lab_vlan_delete_default "$ns" "$port"
    ip netns exec "$ns" bridge vlan add dev "$port" vid "$vlan" pvid untagged self
    ip netns exec "$ns" bridge vlan add dev "$port" vid "$vlan" master
  }

  # A trunk port carries tagged frames for every VLAN in the remaining args.
  lab_trunk_port() {
    local ns="$1" bridge="$2" port="$3"
    shift 3
    lab_enslave "$ns" "$bridge" "$port"
    lab_vlan_delete_default "$ns" "$port"
    local vlan
    for vlan in "$@"; do
      ip netns exec "$ns" bridge vlan add dev "$port" vid "$vlan" self
      ip netns exec "$ns" bridge vlan add dev "$port" vid "$vlan" master
    done
  }

  lab_vlan_interface() {
    local ns="$1" parent="$2" name="$3" vlan="$4"
    ip netns exec "$ns" ip link add link "$parent" name "$name" type vlan id "$vlan"
    ip netns exec "$ns" ip link set dev "$name" up
  }

  lab_show_vlan_state() {
    local ns="$1"
    ip netns exec "$ns" bridge vlan show
    ip netns exec "$ns" bridge fdb show
  }
fi
