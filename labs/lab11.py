#!/usr/bin/env python3
"""Lab 11: IPv6 text form, subnetting and EUI-64 calculations."""

from __future__ import annotations

import ipaddress
import os
import sys


def get_variant() -> int:
    raw = os.environ.get("LAB_VARIANT", os.environ.get("N", "12"))
    if not raw.isdigit() or len(raw) > 2:
        raise ValueError("LAB_VARIANT must be one or two decimal digits")
    return int(raw)


def fill(template: str, n: int) -> str:
    # In the original IPv6/MAC exercises [N] is two literal hexadecimal
    # digits, not the hexadecimal representation of the decimal number N.
    return template.replace("[N]", f"{n:02d}")


def show_v6_network(network: ipaddress.IPv6Network) -> None:
    print(f"  network: {network}")
    print(f"  prefix:  /{network.prefixlen}")
    print(f"  netmask: {network.netmask}")
    print(f"  first:   {network.network_address + 1}")
    print(f"  last:    {network.broadcast_address - 1}")
    print("  note:    IPv6 has no broadcast address; last is the final address")


def print_v6_samples(network: ipaddress.IPv6Network, new_prefix: int) -> None:
    if new_prefix < network.prefixlen or new_prefix > 128:
        raise ValueError(f"invalid new prefix /{new_prefix} for {network}")
    count = 1 << (new_prefix - network.prefixlen)
    indexes = list(range(min(5, count)))
    indexes += list(range(max(5, count - 5), count))
    indexes = sorted(set(indexes))
    host_bits = 128 - new_prefix
    print(f"  splitting {network} into {count} subnets with /{new_prefix}")
    for index in indexes:
        subnet = ipaddress.IPv6Network((int(network.network_address) + (index << host_bits), new_prefix))
        print(f"    subnet #{index}: {subnet}")
        print(f"      first: {subnet.network_address + 1}")
        print(f"      last:  {subnet.broadcast_address - 1}")


def eui64(mac_template: str, n: int) -> None:
    mac_text = fill(mac_template, n).replace(".", "").replace(":", "")
    if len(mac_text) != 12:
        raise ValueError(f"invalid MAC address template result: {mac_text}")
    octets = bytearray.fromhex(mac_text)
    original = bytes(octets)
    octets[0] ^= 0x02  # flip the universal/local bit
    eui = bytes(octets[:3]) + b"\xff\xfe" + bytes(octets[3:])
    groups = [int.from_bytes(eui[i : i + 2], "big") for i in range(0, 8, 2)]
    identifier = ":".join(f"{group:04X}" for group in groups)
    link_local = ipaddress.IPv6Address(int(ipaddress.IPv6Address("fe80::")) | int.from_bytes(eui, "big"))
    print(f"  MAC:         {original.hex(':')}")
    print(f"  EUI-64:      {identifier}")
    print(f"  link-local:  {link_local.compressed}/64")


def main() -> int:
    n = get_variant()
    print(f"Lab 11 — IPv6 and EUI-64 calculations, variant N={n:02d}")

    short_templates = [
        "FF80:0000:0000:0000:0123:1234:ABCD:[N]12",
        "FF02:0000:0000:0000:0000:0001:FF00:03[N]",
        "0000:0000:0000:0000:0000:0000:0000:0001",
        "2001:0DB8:0000:1[N]1:0000:0000:0000:0200",
        "0000:0000:0000:0000:0000:0000:0000:0000",
        "FE80:0000:0000:0000:[N]AA:00FF:FE9A:4CA2",
        "00ED:0000:BB43:0000:0000:0000:FC[N]:0AE0",
        "2001:[N]68:0000:0000:0000:0000:1986:69AF",
        "[N]AA:3400:F3FE:0000:0000:0000:0000:0010",
        "00DF:0000:0000:C6[N]:AA00:FB6C:132D:000B",
    ]
    print("\n1. Short and expanded IPv6 forms")
    for template in short_templates:
        filled = fill(template, n)
        address = ipaddress.IPv6Address(filled)
        print(f"  {filled}  ->  {address.compressed}  |  {address.exploded.upper()}")

    full_templates = [
        "AA::[N]6:0:23FD:A4FF",
        "::[N]:B340:A78E:1000",
        "21DA:D3:0:2F3B:2AA:FF:FE28:[N]5A",
        "7:D0:93A0:C3F::[N]:310",
        "B0:[N]:B7A::93B:B:54D",
        "D:30:[N]0D::ABC",
        "[N]47:E3::FB1:E:B6B:BBC",
        "2:F9C:[N]D::BC00:F0",
        "E410::A000:[N]70",
        "4DB::[N]CB:61:9F:0:3F",
    ]
    print("\n2. Expanded IPv6 forms")
    for template in full_templates:
        filled = fill(template, n)
        address = ipaddress.IPv6Address(filled)
        print(f"  {filled}  ->  {address.exploded.upper()}")

    print("\n3. IPv6 subnetting")
    base48 = ipaddress.IPv6Network("2001:0DB8:ACAD::/48")
    print_v6_samples(base48, 56)  # 256 subnets
    print()
    required_hosts = 65_000_000_000  # 6.5 * 10^10
    host_bits = 1
    while (1 << host_bits) - 2 < required_hosts:
        host_bits += 1
    new_prefix = 128 - host_bits
    print(f"  {required_hosts} hosts need {host_bits} host bits ({(1 << host_bits) - 2} usable addresses)")
    print_v6_samples(ipaddress.IPv6Network("2001:0DB8:ACAD::/64"), new_prefix)

    print("\n4. EUI-64 identifiers")
    mac_templates = [
        "[N]90.2BE2.610C",
        "00[N].2BE2.610C",
        "0002.[N]D5.8629",
        "0009.7C[N].A89A",
        "0050.0FB5.[N]80",
        "00D0.BCEB.7B[N]",
        "00E0.B056.[N]E3",
        "0030.A3[N].5B4C",
        "0060.[N]BE.55B1",
        "00[N].5831.CE99",
    ]
    for template in mac_templates:
        eui64(template, n)
        print()
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, ipaddress.AddressValueError, ipaddress.NetmaskValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
