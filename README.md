# Kea DHCP (kea01) with DDNS to BIND: Ansible

Installs and configures Kea 3.0.3 (Ubuntu 26.04 packages) on `kea01`
(10.206.213.230): DHCPv4, DHCPv6 and the DHCP-DDNS daemon (D2), which registers
client names in the BIND server `dns01` with signed (TSIG) updates. The Stork
agent role is included and is run last.

Extract this folder's contents into the repo root, so `ansible/` and
`.gitea/workflows/` land in place.

## Layout

```
ansible/
  ansible.cfg
  inventory/
    inventory.yml                  # all -> dhcp_servers -> kea01
    group_vars/dhcp_servers.yml    # common settings (DHCPv6 on/off)
    host_vars/kea01/
      main.yml                     # kea01 identity
      network.yml                  # ansible_host, ansible_user, interface
  vars/                            # the Kea configuration itself
    kea_dhcp4.yml                  # subnet, pool, options, per-scope DDNS
    kea_dhcp6.yml                  # DHCPv6 (no subnet until you add a prefix)
    kea_ddns.yml                   # D2: TSIG key, forward/reverse zones, DNS server
    stork_agent.yml
  playbooks/  kea_install.yml  kea_config.yml  stork_agent.yml
  roles/      kea_install  kea_config  stork_agent
.gitea/workflows/
  kea-install-openbao.yml          # 1. install packages
  kea-config-openbao.yml           # 2. configure
  kea-add-stork-agent.yml          # 3. LAST, after the Stork server exists
```

The files in `vars/` hold the real Kea parameter names as YAML; the role writes
them as JSON to `/etc/kea/*.conf`. So the Kea manual applies directly, and the
role checks each file with `kea-dhcp4 -t` (and the D2 and DHCPv6 equivalents)
before it replaces the live one. A bad config never reaches the server.

## Run order

1. `kea-install-openbao` (manual run)
2. `kea-config-openbao` (manual run)
3. Later, once stork01 is configured and the token is in OpenBao:
   `kea-add-stork-agent`

## OpenBao secrets (KV v2, mount `homelab`)

| Secret | Key | Used for |
|---|---|---|
| `homelab/ansible` | `ssh_private_key` | SSH as `ansible` (already exists) |
| `homelab/dns` | `dhcp01_tsig_secret` | D2 signs DDNS updates (already exists; same value as in BIND) |
| `homelab/stork` | `stork_server_token` | agent registration (Stork run only) |

The AppRole used by this repo must be allowed to read `homelab/data/dns`.

## What is configured

| Item | Value |
|---|---|
| Scope | 10.206.213.0/24, pool 10.206.213.50 - .100, router .1 |
| Options | DNS servers 10.206.213.250, 8.8.8.8, 1.1.1.1; domain jeffrey.com |
| Lifetime | 12 h |
| DDNS | on for this scope only (`ddns-send-updates: true` in the subnet); names get the suffix `jeffrey.com.`; forward zone `jeffrey.com.`, reverse zone `213.206.10.in-addr.arpa.` |
| Conflict handling | `check-with-dhcid`: a client cannot take over a name owned by someone else |
| Hostnames | characters other than letters, digits, `.` and `-` become `-` (`My_Laptop3` becomes `my-laptop3`) |
| Control API | HTTP on 127.0.0.1: DHCPv4 8004, DHCPv6 8006 (Stork 2.4+ uses these; the deprecated Control Agent is not installed) |
| Leases | memfile in `/var/lib/kea`; logs in `/var/log/kea` |

Static servers (.230, .235, .250, ...) stay outside the pool and are managed in
the DNS repo (`vars/hosts.yml`), never through DHCP.

## Day-to-day changes

| Change | Edit | Workflow |
|---|---|---|
| Pool, options, lifetimes, reservations | `vars/kea_dhcp4.yml` | Configure Kea |
| Turn DDNS on or off for a scope | `ddns-send-updates` in that subnet | Configure Kea |
| Another scope | add an entry to `subnet4` (new `id`) | Configure Kea |
| IPv6 prefix | `subnet6` in `vars/kea_dhcp6.yml` | Configure Kea |
| DNS server or zones D2 updates | `vars/kea_ddns.yml` | Configure Kea |

## Verify

```bash
# on kea01
systemctl status kea-dhcp4-server kea-dhcp-ddns-server kea-dhcp6-server
curl -s -X POST -H 'Content-Type: application/json' -d '{"command":"version-get"}' http://127.0.0.1:8004/
journalctl -u kea-dhcp4-server -n 20
tail -f /var/log/kea/kea-dhcp4.log /var/log/kea/kea-ddns.log

# from a DHCP client, then
dig @10.206.213.250 <client-hostname>.jeffrey.com +short
```

If `kea-ddns.log` shows `DHCP_DDNS_FORWARD_ADD_REJECTED`, BIND refused the
update. That is expected when a client asks for a name that is static in
`hosts.yml`: the client still gets its lease, only the DNS name is refused.

## Important before the first DHCP lease

- **Only one DHCP server per network.** If `lxdbr0` runs its own DHCP
  (`lxc network get lxdbr0 ipv4.dhcp`), turn it off
  (`lxc network set lxdbr0 ipv4.dhcp false`) or Kea and dnsmasq will answer
  the same clients.
- **IPv6:** DHCPv6 runs without a subnet until you add your prefix to
  `subnet6`. IPv6 DDNS is off because BIND has no `ip6.arpa` zone yet.
  Clients also need router advertisements to use DHCPv6.
- **TSIG key name:** `dhcp01-ddns` is the key BIND already knows. The VM is
  called kea01 while the DNS record is `dhcp01`; both work, they are just labels.

## High availability later (kea02)

Add `kea02` under `dhcp_servers` in `inventory/inventory.yml`, give it
`host_vars/kea02/`, and add the `libdhcp_lease_cmds.so` and `libdhcp_ha.so`
hook libraries (both ship in the Kea package) to `hooks-libraries` in
`vars/kea_dhcp4.yml`. kea02 needs its own TSIG key in BIND (DNS repo
`vars/dhcp_server.yml`). The HA peer settings differ per host, so they will move into `host_vars/`.

## Stork

The agent role adds the `stork-agent` user to the `_kea` group so it can read
`/etc/kea`, then registers with the server using the token. Use Stork 2.4 or
newer: it is the version that talks to Kea 3.0 daemons directly. The DDNS
daemon has no control socket (see the comment in `vars/kea_ddns.yml`).

## What was tested

Against the real Kea 3.0.3 packages from Ubuntu 26.04 and BIND 9.18, in a lab:
config checks, the DHCP-to-DNS chain (new client gets A, PTR and DHCID records;
a client claiming a static name is refused while it still gets a lease; hostname
cleanup; renewal), and the role's idempotency. Not tested: systemd, the
AppArmor profiles on a live system (the settings follow the shipped profiles),
and the playbooks against your VM. Watch the first run.
