#!/usr/bin/env bash
# Install only the packages needed by the lab scripts. No lab network is changed.
set -euo pipefail

if (( EUID != 0 )); then
  echo 'Run this installer with sudo: sudo bash install.sh' >&2
  exit 1
fi

if [[ ! -r /etc/os-release ]]; then
  echo 'Cannot determine the operating system.' >&2
  exit 1
fi
# shellcheck disable=SC1091
source /etc/os-release
if [[ "${ID:-}" != debian || "${VERSION_ID:-}" != 13 ]]; then
  echo "This installer targets Debian 13; detected: ${PRETTY_NAME:-unknown}." >&2
  echo 'The scripts may work on another Debian release, but Debian 13 is the supported target.' >&2
  exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  bash \
  make \
  python3 \
  iproute2 \
  iputils-ping \
  kmod \
  procps \
  util-linux \
  mount \
  wide-dhcpv6-server \
  ethtool \
  tcpdump \
  bridge-utils \
  vlan \
  dnsmasq \
  isc-dhcp-client \
  isc-dhcp-relay \
  radvd \
  lldpd

# These drivers are part of the kernel. Loading them is sufficient for the
# bonding/VLAN labs; it is harmless when a module is built in or a custom kernel
# does not provide it (the lab will then report the missing capability).
if command -v modprobe >/dev/null 2>&1; then
  for module in bridge 8021q bonding; do
    modprobe "$module" 2>/dev/null || true
  done
else
  echo 'WARNING: modprobe is unavailable; load bridge, 8021q and bonding modules manually if needed.' >&2
fi

cat <<'EOF'
Installation finished.

Next steps:
  1. Set LAB_VARIANT in config/lab.env (or pass LAB_VARIANT=NN to a lab).
  2. Run a lab from the repository, for example:
       sudo env LAB_VARIANT=12 bash labs/lab01.sh
  3. Add LAB_KEEP=1 when you want to inspect namespaces interactively.
  4. Remove lab namespaces with: sudo bash labs/cleanup.sh

The scripts use network namespaces, not the VM's physical network interfaces.
EOF
