# Kea DHCP on kea01 with DDNS to BIND: Ansible

Installs and configures Kea 3.0.3 (the Ubuntu 26.04 packages) on `kea01`
(10.206.213.230): DHCPv4 for 10.206.213.0/24 and the DHCP-DDNS daemon (D2), which
registers client names in the BIND server `dns01` with signed (TSIG) updates.
The Stork agent role is included and is run last.

Extract the zip into the repo root so `ansible/` and `.gitea/workflows/` land in place.

## What you edit, and what Kea does for you

- **DNS names for DHCP clients: nothing to add.** Kea registers every client's name in DNS by
  itself (A, PTR and DHCID records) when the client gets a lease, for the scopes that have
  DDNS switched on. The DDNS settings are configured once in `group_vars` and `host_vars`.
- **Reservations (a client that always gets the same address):** the one file you edit day to
  day is `ansible/vars/add_reservation.yml`.
- **Static servers with a hand-set IP:** they go in the DNS repo (`hosts.yml`), not here.

## Layout

```
ansible/
  ansible.cfg                          # inventory = inventory/inventory.yml
  inventory/
    inventory.yml                      # all -> dhcp_servers -> kea01
    group_vars/dhcp_servers/           # COMMON to every Kea server (one file per concern)
      main.yml                         # domain, reverse zone, DNS server, DHCPv6 on/off
      dhcp4.yml                        # subnet, pool, options, DDNS switches, logging
      ddns.yml                         # D2: zones and DNS server to update
      dhcp6.yml                        # DHCPv6 (idle, no subnet)
      stork.yml                        # Stork server URL, port, groups (common)
    host_vars/kea01/                   # SPECIFIC to kea01 (the folder must be named host_vars)
      main.yml                         # identity
      network.yml                      # ansible_host, ansible_user, interface
      ddns.yml                         # this server's TSIG key name and secret
      stork.yml                        # stork_agent_host: this server's address for Stork
  vars/
    add_reservation.yml                # reservations: the only file you edit day to day
  playbooks/  kea_install.yml  kea_config.yml  stork_agent.yml   # all target the dhcp_servers group
  roles/      kea_install  kea_config  stork_agent
.gitea/workflows/
  kea-install-openbao.yml              # 1. install the packages
  kea-config-openbao.yml               # 2. configure Kea
  kea-add-stork-agent.yml              # 3. LAST, after the Stork server exists
```

Where a value lives: shared by every Kea server means `group_vars/dhcp_servers/`; different
per server (address, interface, DDNS key) means `host_vars/<host>/`. A second server
(kea02, high availability) gets its own `host_vars/kea02/` and inherits everything else.

The Kea settings in `group_vars` use the real Kea parameter names as YAML, and the role writes
them as JSON. So the Kea manual applies directly. A config is never written blindly: the role
renders it to `/etc/kea/<name>.conf.candidate`, checks it with Kea itself (`kea-dhcp4 -t`,
and the D2 and DHCPv6 equivalents), and only then replaces the live file, which restarts that
daemon. If the check fails, the run stops with Kea's own error message and the live config is
left untouched. The candidate sits in `/etc/kea` because Ubuntu's AppArmor profiles let the
daemons read only that folder, so Ansible's temporary directory cannot be used. The candidate
is removed afterwards.

Precedence (highest first): `vars_files` in the playbook, `host_vars`, `group_vars`. Define a
variable in one place only; a copy at a lower level is silently ignored.

## Managed by the roles today

| File on kea01 | What it holds | Source in the repo | Created by |
|---|---|---|---|
| `/etc/kea/kea-dhcp4.conf` | DHCPv4: interface, subnet, pool, options, per-scope DDNS, reservations, logging | `group_vars/.../dhcp4.yml`, `vars/add_reservation.yml`, `host_vars/.../network.yml` | Ansible, rewritten only when the rendered file differs |
| `/etc/kea/kea-dhcp-ddns.conf` | D2: TSIG key, forward and reverse zones, the DNS server to update | `group_vars/.../ddns.yml`, `main.yml`, `host_vars/.../ddns.yml` | Ansible, same |
| `/etc/kea/kea-dhcp6.conf` | DHCPv6 (no subnet, so it serves nothing) | `group_vars/.../dhcp6.yml` | Ansible, same |
| `/etc/stork/agent.env` | Stork agent settings (last step) | `group_vars/.../stork.yml`, `host_vars/.../stork.yml` | Ansible |

A change restarts the affected daemon. Leases are kept in a file, so clients keep their
addresses; there is only a short pause in answering.

## Present but not touched by the roles

| Path | Purpose |
|---|---|
| `/var/lib/kea/kea-leases4.csv*` | Lease database. Kea rewrites and compacts it itself; never edit it while Kea runs. |
| `/var/lib/kea/kea-dhcp6-serverid` | DHCPv6 server identity, created by Kea. |
| `/var/log/kea/kea-dhcp4.log`, `kea-ddns.log`, `kea-dhcp6.log` | Logs, rotated by Kea at 10 MB. |
| `/run/kea/` | PID files, created by systemd. |
| `/etc/kea/radius/` | Shipped with the package, unused. |
| `/etc/apparmor.d/usr.sbin.kea-*` | AppArmor profiles from the package. The settings in this repo follow them. |
| `kea-dhcp4-server`, `kea-dhcp6-server`, `kea-dhcp-ddns-server` units | systemd services from the package. |

## Reservations

Edit `ansible/vars/add_reservation.yml`: delete the `kea_reservations: []` line, uncomment the
entries, edit them, push, and run the **Configure Kea** workflow.

```yaml
kea_reservations:
  - hw-address: "aa:bb:cc:dd:ee:01"
    ip-address: 10.206.213.101
    hostname: printer
  - hw-address: "aa:bb:cc:dd:ee:02"
    ip-address: 10.206.213.102
    hostname: tv
    option-data:          # optional options for this device only
      - name: domain-name-servers
        data: 10.206.213.250
```

Rules, all checked in a lab with the real Kea and BIND:

- The device gets exactly that address, matched by MAC (`hw-address`). Use `client-id` or
  `duid` for clients that identify themselves that way.
- Use addresses outside the pool (.50 - .100) and away from your static servers (.230,
  .235, .250). The range .101 - .199 is free.
- The `hostname` is registered in DNS (A and PTR) when the device gets its lease, and it
  replaces any name the client sends. A reserved device that never comes online has no DNS
  name.
- Do not reuse a name that is in the DNS repo's `hosts.yml`. The device still gets its
  address, but BIND refuses the DNS update and `kea-ddns.log` shows
  `DHCP_DDNS_FORWARD_ADD_REJECTED`. That protection is intended.

## Sample files

### ansible/vars/add_reservation.yml

```yaml
---
# DHCP reservations: a client that always gets the same address.
# This is the ONLY file you edit day to day. DDNS needs no entries: Kea registers
# every client's name in DNS by itself. Everything else lives in
# inventory/group_vars/dhcp_servers/ and inventory/host_vars/kea01/.
#
# - hw-address is the client's MAC. Use client-id or duid instead for clients
#   that identify themselves that way.
# - Choose addresses OUTSIDE the pool (.50 - .100) and away from the static
#   servers (.230, .235, .250): .101 - .199 is free.
# - hostname is registered in DNS (A and PTR) when the device gets its lease,
#   and replaces any name the client sends. Do not use a name from the DNS
#   repo's hosts.yml: those are protected, so the device gets its address but
#   the DNS update is refused.
# - Servers where you set the IP by hand are not reservations; they belong in
#   the DNS repo (hosts.yml).
#
# To add one: remove "kea_reservations: []", uncomment and edit the entries
# below, push, run the Configure Kea workflow.
kea_reservations: []
# kea_reservations:
#   - hw-address: "aa:bb:cc:dd:ee:01"
#     ip-address: 10.206.213.101
#     hostname: printer
#   - hw-address: "aa:bb:cc:dd:ee:02"
#     ip-address: 10.206.213.102
#     hostname: tv
#     option-data:          # optional options for this device only
#       - name: domain-name-servers
#         data: 10.206.213.250
```

### ansible/inventory/group_vars/dhcp_servers/main.yml

```yaml
---
# Settings shared by every Kea DHCP server (group dhcp_servers).
# One file per concern in this folder; Ansible loads them all.
# Host-specific values (address, interface, DDNS key) are in host_vars/<host>/.
# The only file edited day to day is vars/add_reservation.yml.

kea_domain: jeffrey.com
kea_reverse_zone: 213.206.10.in-addr.arpa
# BIND server that Kea registers client names with
kea_dns_server_ip: 10.206.213.250

# Run DHCPv6 (installed but idle: dhcp6.yml has no subnet).
kea_dhcp6_enabled: true
```

### ansible/inventory/group_vars/dhcp_servers/dhcp4.yml

```yaml
---
# Kea DHCPv4. This structure is written as JSON to /etc/kea/kea-dhcp4.conf.
# Keys are the real Kea parameter names, so the Kea manual applies directly.
# DDNS needs no per-client setup: Kea registers every client name by itself.
kea_dhcp4:
  interfaces-config:
    interfaces:
      - "{{ kea_interface }}"

  # Direct API (the Control Agent is deprecated in Kea 3.0); Stork 2.4+ uses this.
  control-sockets:
    - socket-type: http
      socket-address: 127.0.0.1
      socket-port: 8004

  lease-database:
    type: memfile
    persist: true
    lfc-interval: 3600

  authoritative: true
  valid-lifetime: 43200
  renew-timer: 21600
  rebind-timer: 37800

  # DDNS: send name updates to the local kea-dhcp-ddns (D2) daemon.
  # Global default is OFF; each subnet below opts in with ddns-send-updates: true.
  dhcp-ddns:
    enable-updates: true
    server-ip: 127.0.0.1
    server-port: 53001
    sender-ip: 127.0.0.1
    sender-port: 0
    ncr-protocol: UDP
    ncr-format: JSON
  ddns-send-updates: false
  ddns-conflict-resolution-mode: check-with-dhcid
  ddns-replace-client-name: never
  ddns-update-on-renew: false
  hostname-char-set: "[^A-Za-z0-9.-]"
  hostname-char-replacement: "-"

  loggers:
    - name: kea-dhcp4
      severity: INFO
      debuglevel: 0
      output-options:
        - output: /var/log/kea/kea-dhcp4.log
          maxsize: 10485760
          maxver: 4

  # Add hook libraries here later (e.g. high availability with kea02):
  #   - library: /usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_lease_cmds.so
  #   - library: /usr/lib/x86_64-linux-gnu/kea/hooks/libdhcp_ha.so
  hooks-libraries: []

  subnet4:
    - id: 1
      subnet: 10.206.213.0/24
      pools:
        - pool: 10.206.213.50 - 10.206.213.100
      option-data:
        - name: routers
          data: 10.206.213.1
        # dns01 first; the public resolvers are a fallback like on your VMs.
        - name: domain-name-servers
          data: 10.206.213.250, 8.8.8.8, 1.1.1.1
        - name: domain-name
          data: "{{ kea_domain }}"
        - name: domain-search
          data: "{{ kea_domain }}"
      # DDNS is switched on for this scope only. Leave these two lines out of
      # a subnet to keep its clients out of DNS.
      ddns-send-updates: true
      ddns-qualifying-suffix: "{{ kea_domain }}."
      # Fixed addresses: edit vars/add_reservation.yml (the only file you edit).
      reservations: "{{ kea_reservations }}"
```

### ansible/inventory/group_vars/dhcp_servers/ddns.yml

```yaml
---
# Kea DHCP-DDNS (D2). Written as JSON to /etc/kea/kea-dhcp-ddns.conf.
# D2 receives name changes from kea-dhcp4 and sends signed (TSIG) updates to BIND.
# The key name and secret are per server: host_vars/<host>/ddns.yml.
kea_ddns:
  ip-address: 127.0.0.1
  port: 53001
  dns-server-timeout: 500
  ncr-protocol: UDP
  ncr-format: JSON

  # No control socket on purpose: Ubuntu's AppArmor profile for kea-dhcp-ddns
  # allows no TCP (so no HTTP socket) and a Unix socket needs /run/kea to exist
  # with mode 0750 before the config check. Stork does not need it.

  tsig-keys:
    - name: "{{ kea_ddns_key_name }}"
      algorithm: HMAC-SHA256
      secret: "{{ kea_ddns_tsig_secret }}"

  forward-ddns:
    ddns-domains:
      - name: "{{ kea_domain }}."
        key-name: "{{ kea_ddns_key_name }}"
        dns-servers:
          - ip-address: "{{ kea_dns_server_ip }}"
            port: 53

  reverse-ddns:
    ddns-domains:
      - name: "{{ kea_reverse_zone }}."
        key-name: "{{ kea_ddns_key_name }}"
        dns-servers:
          - ip-address: "{{ kea_dns_server_ip }}"
            port: 53

  loggers:
    - name: kea-dhcp-ddns
      severity: INFO
      debuglevel: 0
      output-options:
        - output: /var/log/kea/kea-ddns.log   # the name the AppArmor profile allows
          maxsize: 10485760
          maxver: 4
```

### ansible/inventory/host_vars/kea01/network.yml

```yaml
---
# How to reach kea01 and which NIC Kea listens on.
ansible_host: 10.206.213.230
# This SSH user is created by your cloud-init configuration.
ansible_user: ansible

# Default: the interface holding the default route. Set a name (e.g. enp5s0)
# to pin it.
kea_interface: "{{ ansible_default_ipv4.interface }}"
```

### ansible/inventory/host_vars/kea01/ddns.yml

```yaml
---
# This server's DDNS identity. The key must match the one BIND has for it
# (dns repo: vars/dhcp_server.yml, tsig_key_name and tsig_secret).
kea_ddns_key_name: dhcp01-ddns
# Exported from OpenBao (homelab/dns: dhcp01_tsig_secret) by the workflow.
kea_ddns_tsig_secret: "{{ lookup('env', 'DHCP01_TSIG_SECRET') }}"
```

## Running ansible-playbook after changing a file

The workflows run these for you. Manually, run from the `ansible/` folder:

| Changed file | Command |
|---|---|
| `vars/add_reservation.yml` (reservations) | `ansible-playbook playbooks/kea_config.yml` |
| `group_vars/dhcp_servers/` `main.yml`, `dhcp4.yml`, `ddns.yml`, `dhcp6.yml` | `ansible-playbook playbooks/kea_config.yml` |
| `host_vars/kea01/` (interface, DDNS key) | `ansible-playbook playbooks/kea_config.yml` |
| `roles/kea_config/**` | `ansible-playbook playbooks/kea_config.yml` |
| `roles/kea_install/**` | `ansible-playbook playbooks/kea_install.yml` |
| `group_vars/dhcp_servers/stork.yml`, `host_vars/kea01/stork.yml`, `roles/stork_agent/**` | `ansible-playbook playbooks/stork_agent.yml` |
| First deployment | `kea_install.yml`, then `kea_config.yml`, and last `stork_agent.yml` |

A manual run needs the secrets in your shell (the workflow does this for you) and the SSH
key in `~/.ssh/id_ed25519`:

```bash
export DHCP01_TSIG_SECRET='...'     # kea_config
export STORK_SERVER_TOKEN='...'     # stork_agent only
ansible-playbook playbooks/kea_config.yml
```

## OpenBao secrets (KV v2, mount `homelab`)

| Secret | Key | Used for |
|---|---|---|
| `homelab/ansible` | `ssh_private_key` | SSH as the `ansible` user (exists) |
| `homelab/dns` | `dhcp01_tsig_secret` | D2 signs DDNS updates. Same value BIND has (exists) |
| `homelab/stork` | `stork_server_token` | agent registration (Stork run only) |

The AppRole used by this repo must be allowed to read `homelab/data/dns`.

## Verify

```bash
# on kea01
systemctl status kea-dhcp4-server kea-dhcp-ddns-server
curl -s -X POST -H 'Content-Type: application/json' -d '{"command":"version-get"}' http://127.0.0.1:8004/
tail -f /var/log/kea/kea-dhcp4.log /var/log/kea/kea-ddns.log
cut -d, -f1,2,9 /var/lib/kea/kea-leases4.csv      # address, MAC, hostname

# from any machine, after a client got a lease
dig @10.206.213.250 <client-hostname>.jeffrey.com +short
```

## Notes

- **One DHCP server per network.** If `lxdbr0` has its own DHCP
  (`lxc network get lxdbr0 ipv4.dhcp`), turn it off with
  `lxc network set lxdbr0 ipv4.dhcp false`, or two servers answer the same clients.
- **DDNS is per scope:** only a subnet with `ddns-send-updates: true` registers names. New
  scopes are added to `subnet4` in `dhcp4.yml` with a new `id` and are off unless you set it.
- **Hostnames** are cleaned: other characters than letters, digits, `.` and `-` become `-`,
  and the name is lower-cased (`My_Laptop3` becomes `my-laptop3`).
- **A client cannot take a name that someone else owns** (`check-with-dhcid`).
- **IPv4 only:** DHCPv6 is installed but has no subnet, so it does nothing. To stop the idle
  daemon, set `kea_dhcp6_enabled: false` in `group_vars/dhcp_servers/main.yml`.
- **No Control Agent.** Kea 3.0 deprecates it, so the daemons answer on HTTP control
  sockets (DHCPv4 127.0.0.1:8004, DHCPv6 8006). Stork 2.4 or newer talks to them
  directly. The D2 daemon has no control socket on purpose; the reason is in
  `group_vars/dhcp_servers/ddns.yml`.
- **Names:** the VM is kea01 while the DNS record is `dhcp01`, and the TSIG key is
  `dhcp01-ddns`. They are labels and all match what BIND already has.
- **High availability later (kea02):** create `host_vars/kea02/` first (`network.yml` with
  its address and interface, `ddns.yml` with its own TSIG key name and secret, which also
  needs adding in the DNS repo's `vars/dhcp_server.yml`, and `stork.yml` with its
  `stork_agent_host`). Add the host to `inventory.yml` only once the VM exists, because the
  playbooks run on the whole `dhcp_servers` group; use `--limit kea02` to run one server.
  Then add the
  `libdhcp_lease_cmds.so` and `libdhcp_ha.so` hooks (both ship with the package) to
  `hooks-libraries` in `dhcp4.yml`. The per-server HA settings (this server's name, the
  peer's URL) will go in `host_vars/`. See "Reservations with high availability" below.

## Reservations with high availability

Kea's HA keeps the two servers' **leases** in step, but it does **not** copy the
configuration: reservations, pools and options are read from each server's own config
file, and both servers must have the same ones. With this repo that is automatic. There is
one `vars/add_reservation.yml` and one set of `group_vars`, so every server in the
`dhcp_servers` group gets an identical config. You add a reservation once and the
Configure Kea workflow writes it to both. When kea02 arrives, the playbooks must run on the
whole group (`hosts: dhcp_servers` instead of `hosts: kea01`). If a reservation existed on
the primary only, the standby could hand that address to another client after a failover.

## Stork (run last)

After the Stork server on stork01 is up, put its token in `homelab/stork`
(`stork_server_token`) and run **add stork agent (Kea)**. The role adds the `stork-agent`
user to the `_kea` group so it can read `/etc/kea`, then registers with the token. Each
server's agent address is `stork_agent_host` in its `host_vars/<host>/stork.yml`. Only the Stork
role reads it, so reservations and other config runs never touch the agent.

## What was tested

With the real Kea 3.0.3 packages from Ubuntu 26.04 and BIND 9.18 in a lab: config checks,
a client getting a lease and its A, PTR and DHCID records appearing in BIND, a client
claiming a static name (lease granted, DNS update refused), hostname cleanup, renewal,
reservations (fixed address, reserved hostname registered, clash with a static name
refused), moving the variables between files (the written configs are byte-identical), and
re-running the role (nothing changes). Not tested: systemd and the AppArmor profiles on a live system (the candidate-file check
exists because of them), and the playbooks against your own VM. Watch the first run.
