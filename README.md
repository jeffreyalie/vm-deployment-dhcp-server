# Kea DHCP Ansible deployment scaffold

This is a starter repository structure for `kea01`, designed to accommodate a future
`kea02`. It uses:

- DHCPv4 address allocation and reservations.
- Stateless DHCPv6 information service alongside the existing LXD SLAAC/RA service.
- Kea DHCP-DDNS (D2) to update BIND9 using a TSIG secret fetched from OpenBao at deployment time.
- A prepared Stork-agent playbook, not intended to run until the Stork server is available.

## Important before deploying

This scaffold is intentionally a **configuration starting point**, not a production-ready
Kea deployment. Confirm the installed Kea version, package names, service names, configuration
paths, and supported JSON schema on the target Ubuntu release before enabling the roles.

The DHCPv6 design has no address pool: LXD continues to advertise
`fd42:d066:613b:a423::/64` with SLAAC enabled and M=0/O=1. Kea DHCPv6 supplies options
such as DNS and domain search only. DHCPv6 does not supply the default gateway.

The existing LXD RA currently advertises its link-local address as RDNSS. Review that
separately if clients should consistently use BIND9 instead.

## Known lab values

- Kea host: `kea01` / `10.206.213.230`
- Kea interface: `enp5s0`
- BIND host: `dns01` / `10.206.213.250`
- BIND IPv6: `fd42:d066:613b:a423:216:3eff:fef0:6fff`
- IPv4 subnet: `10.206.213.0/24`
- IPv4 pool: `10.206.213.50-10.206.213.100`
- IPv4 gateway: `10.206.213.1`
- IPv6 prefix: `fd42:d066:613b:a423::/64`
- DNS zone: `jeffrey.com`
- IPv4 reverse zone: `213.206.10.in-addr.arpa`
- OpenBao KV v2 path: `homelab/data/dns`
- TSIG identity: `kea01` (`kea01-ddns-key.`)

## Layout

- `inventory/group_vars/dhcp_servers.yml`: settings shared by all Kea hosts.
- `inventory/host_vars/kea01/`: host-specific identity, interface, addresses and HA settings.
- `vars/add_reservations.yml`: centrally maintained DHCPv4 reservations.
- `vars/dns_ddns.yml`: DNS endpoints and DDNS zone metadata.
- `vars/stork_agent.yml`: future Stork-agent settings.
- `playbooks/`: exactly three main playbooks.
- `roles/`: role scaffolding and Jinja templates.

## Run lint / syntax checks

From this repository root:

```bash
ansible-playbook --syntax-check -i ansible/inventory/hosts.yml ansible/playbooks/kea-install.yml
ansible-playbook --syntax-check -i ansible/inventory/hosts.yml ansible/playbooks/kea-config.yml
ansible-playbook --syntax-check -i ansible/inventory/hosts.yml ansible/playbooks/stork-agent.yml
```

The Stork playbook is a scaffold and should not be deployed until the Stork server exists.

## Reservations

Edit `ansible/vars/add_reservations.yml`. Entries with `state: present` are intended
to be rendered into Kea's DHCPv4 reservation list. Entries with `state: absent` are
excluded from the generated list. Replace example MAC addresses before use.

## Secrets

Never commit TSIG material or SSH private keys. Retrieve them from OpenBao in your
Gitea workflow and pass them to Ansible using protected runtime variables or a
temporary, permission-restricted vars file. Ensure tasks handling secrets use `no_log: true`.

## Future HA

`kea02` can be added to the `dhcp_servers` inventory group with its own `host_vars/kea02/`
directory. Do not enable two independent servers with the same dynamic pool. A future HA
implementation must configure Kea HA hooks, peer communication, lease synchronization,
and a tested failover mode.
