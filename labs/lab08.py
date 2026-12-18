#!/usr/bin/env python3
"""Lab 08: IPv4 addressing and subnetting calculations (no root required)."""

from __future__ import annotations

import ipaddress
import os
import sys


def get_variant() -> int:
    raw = os.environ.get("LAB_VARIANT", os.environ.get("N", "12"))
    if not raw.isdigit() or len(raw) > 2:
        raise ValueError("LAB_VARIANT must be one or two decimal digits")
    return int(raw)


def addr(first: int, second: int, third: int, fourth: int) -> str:
    return f"{first}.{second}.{third}.{fourth}"


def show_network(network: ipaddress.IPv4Network) -> None:
    usable = max(network.num_addresses - 2, 0)
    if network.prefixlen <= 30:
        first = network.network_address + 1
        last = network.broadcast_address - 1
        host_range = f"{first} – {last}"
    else:
        host_range = "point-to-point/special prefix; see RFC 3021" if network.prefixlen == 31 else "no usable host addresses"
    print(f"  network:       {network}")
    print(f"  mask:          {network.netmask}")
    print(f"  addresses:     {network.num_addresses}")
    print(f"  usable hosts:  {usable}")
    print(f"  host range:    {host_range}")
    print(f"  broadcast:     {network.broadcast_address}")


def compare_pair(first: str, second: str) -> None:
    a = ipaddress.ip_interface(first)
    b = ipaddress.ip_interface(second)
    print(f"  {first}  -> {a.network}")
    print(f"  {second} -> {b.network}")
    same = a.network == b.network
    print(f"  result: {'YES' if same else 'NO'} — {'same' if same else 'different'} subnet")


def range_mask(start_text: str, end_text: str) -> None:
    start = ipaddress.IPv4Address(start_text)
    end = ipaddress.IPv4Address(end_text)
    if int(start) > int(end):
        raise ValueError(f"range start is after end: {start_text} – {end_text}")
    difference = int(start) ^ int(end)
    prefix = 32 if difference == 0 else 32 - difference.bit_length()
    # Integer arithmetic avoids leading-zero and signed-bit issues.
    mask_int = (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF if prefix else 0
    network = ipaddress.IPv4Network((int(start) & mask_int, prefix))
    if not (int(network.network_address) <= int(start) <= int(end) <= int(network.broadcast_address)):
        raise ValueError("the supplied range is not contained in the calculated network")
    print(f"  requested range: {start} – {end}")
    print(f"  smallest common prefix: /{prefix}")
    show_network(network)


def print_subnet_samples(network: ipaddress.IPv4Network, new_prefix: int) -> None:
    if new_prefix < network.prefixlen or new_prefix > 32:
        raise ValueError(f"invalid new prefix /{new_prefix} for {network}")
    count = 1 << (new_prefix - network.prefixlen)
    indexes = list(range(min(5, count)))
    indexes += list(range(max(5, count - 5), count))
    indexes = sorted(set(indexes))
    print(f"  splitting {network} into {count} subnets with /{new_prefix}")
    host_bits = 32 - new_prefix
    for index in indexes:
        subnet = ipaddress.IPv4Network((int(network.network_address) + (index << host_bits), new_prefix))
        print(f"    subnet #{index}: {subnet}  mask={subnet.netmask}")
        if new_prefix <= 30:
            print(f"      hosts: {subnet.network_address + 1} – {subnet.broadcast_address - 1}")
            print(f"      broadcast: {subnet.broadcast_address}")
        else:
            print("      special prefix; no conventional broadcast host range")


def main() -> int:
    n = get_variant()
    print(f"Lab 08 — IPv4 calculations, variant N={n:02d}")
    print("\n1. Are the nodes in one subnet?")
    compare_pair(addr(215, n, 159, 36) + "/19", addr(215, n, 153, 56) + "/19")
    compare_pair(addr(94, n, 16, 59) + "/20", addr(94, n, 23, 240) + "/20")
    compare_pair(addr(131, n, 15, 6) + "/21", addr(131, n, 23, 240) + "/21")

    print("\n2. Host count and range")
    for network_text in (addr(192, 168, n, 0) + "/24", addr(110, n, 0, 0) + "/13", addr(88, 217, n, 0) + "/17"):
        # Some variant values are host addresses within the named prefix;
        # calculate the containing network rather than rejecting the input.
        show_network(ipaddress.IPv4Network(network_text, strict=False))
        print()

    print("3. Mask for the supplied ranges")
    range_mask(addr(119, n, 0, 1), addr(119, n, 255, 254))
    print()
    range_mask(addr(n, 96, 0, 1), addr(n, 103, 255, 254))
    print()
    range_mask(addr(n, 192, 0, 1), addr(n, 255, 255, 254))

    print("\n4. IPv4 subnetting — first and last five subnets")
    base16 = ipaddress.IPv4Network(addr(185, n, 0, 0) + "/16")
    print_subnet_samples(base16, 24)  # 256 subnets
    print()
    # 4000 hosts need 12 host bits: 2^12 - 2 = 4094 usable addresses.
    print_subnet_samples(base16, 20)
    print()
    base17 = ipaddress.IPv4Network(addr(185, n, 0, 0) + "/17")
    print_subnet_samples(base17, 25)  # 256 subnets
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, ipaddress.AddressValueError, ipaddress.NetmaskValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(2)
