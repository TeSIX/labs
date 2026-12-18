# DHCPv6 Prefix Delegation (IA_PD)

`labs/lab12.sh` автоматически демонстрирует SLAAC, stateless DHCPv6 и
stateful IA_NA address assignment. **dnsmasq is not a complete upstream IA_PD
server**: it can use an already delegated prefix, but not delegate one itself.
For the original prefix-delegation exercise, run `labs/lab12-pd.sh`: it uses
`wide-dhcpv6-server` as the upstream server, ISC `dhclient -6 -P` as the
requesting router, and dnsmasq for downstream SLAAC/DNS. The server state is
isolated in a private mount namespace and tmpfs.

The manual Kea/wide-dhcpv6 recipe below remains available as a fallback or for
reading the configuration without running the automatic lab.

## Logical topology

```text
upstream DHCPv6 server
        |  WAN link
        v
requesting router: wan0 + lan0
        |  LAN link (SLAAC and/or DHCPv6)
        v
downstream host
```

The requesting router asks for a prefix on `wan0`, derives a `/64` on `lan0`,
and advertises that prefix on the LAN. Do not run this on a production
interface.

## Manual wide-dhcpv6 recipe

The following is a documentation recipe, not an automatic lab script. Replace
interface names and addresses with those of your isolated lab. The client DUID
must exactly match the `host` entry on the server.

1. Choose a documentation prefix, for example `2001:db8:1234::/48`, and
   delegate a `/56` to the requesting router.
2. On the server, configure an interface in that prefix and create a host
   entry. A DUID-LL for Ethernet is `00:03:00:01:` followed by the client
   interface MAC address:

   ```text
   option domain-name-servers 2001:db8:ffff::53;
   host cpe {
       duid 00:03:00:01:02:00:00:12:34:56;
       prefix 2001:db8:1234::/56 infinity;
   };
   ```

   Start `dhcp6s` with this configuration and the server-facing interface.
3. On the requesting router, configure `dhcp6c` to request IA_PD and to use a
   downstream interface:

   ```text
   interface wan0 {
       send ia-pd 0;
       request domain-name-servers;
   };
   id-assoc pd 0 {
       prefix-interface lan0 {
           sla-id 1;
           sla-len 8;
           ifid 1;
       };
   };
   ```

   Here `sla-len 8` turns a `/56` delegation into a `/64` LAN. Start `dhcp6c`
   on `wan0` and inspect the resulting address/route on `lan0`.
4. Advertise the delegated LAN prefix with dnsmasq or radvd on `lan0`. For
   dnsmasq, a constructor-based range can follow an address assigned to
   `lan0`; for radvd, use the assigned prefix explicitly. Then verify that the
   downstream host receives a global IPv6 address.

## ISC dhclient alternative

ISC `dhclient` can request a prefix without wide-dhcpv6:

```bash
dhclient -6 -P -v -lf /tmp/lab6.leases -pf /tmp/lab6.pid wan0
```

A prefix received this way is **not automatically distributed to another
interface** unless a lab-specific exit hook derives and assigns it. The safe
hook in this repository only records/routes the prefix by default and never
changes the host's resolver configuration. `lab12-pd.sh` sets
`LAB_PD_INTERFACE=lan0` (plus SLA ID/length and interface ID), so the hook
derives the downstream `/64` and assigns the router address there.
`lab12-pd.sh` provides the complete end-to-end demonstration; the manual
Kea/wide-dhcpv6 recipe above is an alternative.

## Verification

- Compare the DUID on client and server.
- Inspect the DHCPv6 lease for an `ia-pd`/`iaprefix` entry.
- Check `ip -6 address show dev lan0` and `ip -6 route show`.
- Check that the downstream host gets an address from the delegated `/64`, not
  from a static address configured on the WAN link.
