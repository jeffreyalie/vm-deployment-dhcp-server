# Homelab DNS automation — BIND9, DDNS, static records and Stork agent

This repository deploys DNS services to the `dns01` Ubuntu LXD VM using Ansible and Gitea Actions. Each deployment phase has its own workflow. Every phase runs the existing reusable YAML and Ansible linting workflows before deploying; there are no repository helper shell scripts.

## Scope and deployment boundaries

| Phase | Gitea workflow | Ansible playbook | Target | Responsibility |
|---|---|---|---|---|
| 1 | `dns-install.yml` | `playbooks/dns-install.yml` | `dns01` | Install and enable BIND9 only |
| 2 | `dns-config.yml` | `playbooks/dns-config.yml` | `dns01` | Configure listeners, ACLs, recursion, forwarders, DNSSEC validation, statistics, forward/reverse zones and the Ansible TSIG identity |
| 3 | `dns-hosts.yml` | `playbooks/dns-hosts.yml` | DNS updates sent from Gitea runner | Reconcile Ansible-managed static DNS records using TSIG-authenticated DDNS |
| 4 | `dns-ddns-clients.yml` | `playbooks/dhcp-server.yml` | `dns01` | Authorize Kea DHCP-DDNS clients in BIND; it does **not** install Kea |
| 5 | `stork-agent.yml` | `playbooks/stork-agent.yml` | `dns01` | Reserved Stork-agent scaffold; installation is not implemented yet |

The DNS server is `dns01` (`10.206.213.250`). `dhcp01` (`10.206.213.230`) and `stork01` (`10.206.213.235`) are static infrastructure addresses. The Stork **agent** belongs on `dns01`; `stork01` is the separate Stork server.

## Design choices

- BIND9 is authoritative for the internal-only `jeffrey.com` zone and is also a recursive resolver for trusted LAN clients.
- Internet DNS queries are forwarded to configurable upstream resolvers. The default is Cloudflare (`1.1.1.1`, `1.0.0.1`) with `forward first`, allowing normal recursion if the forwarders fail.
- The reverse zone for `10.206.213.0/24` is `213.206.10.in-addr.arpa`.
- DNSSEC validation (`dnssec-validation auto`) validates recursive Internet answers; it does not sign the private `jeffrey.com` zone.
- Forward and reverse zones are stored under `/var/lib/bind`, a writable location for zones receiving dynamic updates on Ubuntu.
- Static records and DHCP-generated records use different TSIG identities. Ansible uses `ansible-dns-key.`; the future Kea D2 client uses `kea01-ddns-key.`.
- BIND `update-policy` rules limit the record types each identity may update.
- Zone seed files are created with `force: false`. They are not overwritten on subsequent deployments because BIND owns the live zone data and its `.jnl` journal after dynamic updates begin.

## Repository layout

```text
.
├── .gitea/
│   └── workflows/
│       ├── dns-install.yml
│       ├── dns-config.yml
│       ├── dns-hosts.yml
│       ├── dns-ddns-clients.yml
│       └── stork-agent.yml
├── ansible/
│   ├── group_vars/dns_servers/
│   │   ├── main.yml
│   │   └── static_records.yml
│   ├── host_vars/dns01.yml
│   ├── inventory/hosts.yml
│   ├── playbooks/
│   ├── roles/
│   │   ├── bind9_install/
│   │   ├── bind9_config/
│   │   ├── bind9_ddns_clients/
│   │   ├── bind9_static_records/
│   │   └── stork_agent/
│   └── requirements.yml
├── ansible.cfg
└── .gitignore
```

## Gitea Actions workflow pattern

Each deployment workflow follows the same sequence:

1. Call `admin/reusable-linting/.gitea/workflows/lint.yaml@main`.
2. Call `admin/reusable-linting/.gitea/workflows/ansible_lint.yaml@main`, passing `WORKING_DIR: ansible` and the phase playbook as `ANSIBLE_FILE`.
3. Run the deployment job only after both linting jobs succeed.
4. Install Ansible and `community.general` in a runner-local Python virtual environment.
5. Login to OpenBao using AppRole, fetch the Ansible SSH private key, and fetch DNS TSIG keys only for phases that require them.
6. Run the corresponding playbook directly from the workflow YAML.

All steps are inline in the workflow files. There is no `.gitea/scripts` directory and no shell-script wrapper to maintain.

The workflows use `workflow_dispatch`, so deployments are manually started and independently executable. Each deployment workflow uses `runs-on: ubuntu-latest`; change that label to match your Gitea runner label if necessary.

## Before the first run

### 1. Check the inventory SSH user

Edit `ansible/inventory/hosts.yml`. The starter uses `ubuntu` as the SSH user placeholder. Change `ansible_user` to the account created by your cloud-init configuration. That account must be able to use sudo on `dns01` because installation and configuration playbooks use privilege escalation.

The inventory includes `stork01` for later reference, but the Stork agent playbook targets `dns_servers` (`dns01`), not the Stork server.

### 2. Review DNS variables

Review:

- `ansible/group_vars/dns_servers/main.yml`
- `ansible/group_vars/dns_servers/static_records.yml`
- `ansible/host_vars/dns01.yml`

The defaults match the homelab addresses supplied for this project. Change the trusted subnet, forwarders, listener addresses, or zone values there if your network changes.

### 3. Configure OpenBao KV v2 secrets

The workflow uses the AppRole login API and KV v2 read API.

**`homelab/data/ansible`**

```json
{
  "ssh_private_key": "-----BEGIN OPENSSH PRIVATE KEY-----\n...\n-----END OPENSSH PRIVATE KEY-----"
}
```

**`homelab/data/dns`**

```json
{
  "tsig_keys": {
    "ansible": "BASE64_TSIG_SECRET_FOR_ANSIBLE",
    "kea01": "BASE64_TSIG_SECRET_FOR_KEA_D2"
  }
}
```

The `ansible` TSIG key is required by DNS configuration and static-record workflows. The `kea01` key is required by the DNS DDNS clients workflow. Generate high-entropy TSIG secrets; the strings above are placeholders, not usable keys.

The AppRole policy used by the runner must be able to read:

- `homelab/data/ansible`
- `homelab/data/dns`

The DNS workflows retrieve the entire `tsig_keys` object, verify that the phase's required keys exist, mask the values in the Gitea log, and pass the compact JSON map to Ansible through the job environment. The Ansible playbooks read `DNS_DDNS_SECRETS_JSON` on the controller. The secret map is not committed to the repository or written to a helper JSON file.

The workflows default to `homelab/data/dns`. To use another KV v2 path, set the Gitea Actions variable `DNS_OPENBAO_KV_PATH` to the path relative to the OpenBao mount, for example `homelab/data/dns`.

### 4. Configure Gitea Actions secrets

Add these repository Actions secrets:

| Secret | Purpose |
|---|---|
| `VAULT_ADDR` | OpenBao base URL, e.g. `https://openbao.example.internal:8200` |
| `VAULT_ROLE_ID` | OpenBao AppRole Role ID |
| `VAULT_SECRET_ID` | OpenBao AppRole Secret ID |
| `SSH_KNOWN_HOSTS` | Recommended: verified `known_hosts` line(s) for `10.206.213.250` |

Optional Actions variable:

| Variable | Default |
|---|---|
| `DNS_OPENBAO_KV_PATH` | `homelab/data/dns` |

The workflow currently follows the `curl -fsSk` pattern in your existing pipelines, which skips OpenBao TLS certificate verification. For a more secure production setup, install your OpenBao CA certificate in the runner and replace `-k` with `--cacert /path/to/ca.crt`.

`SSH_KNOWN_HOSTS` is strongly recommended. Generate a candidate line on a trusted management machine with `ssh-keyscan -H 10.206.213.250`, verify the fingerprint against the VM through a trusted channel, and save the verified line as the Gitea secret. When it is absent, the workflow falls back to `ssh-keyscan`; that encrypts the connection but does not independently authenticate the first-seen host key.

### 5. Runner requirements

The deployment job installs these tools directly in each workflow:

- Python 3 and `python3-venv`
- `ansible-core` and `dnspython` in a runner-local virtual environment
- the `community.general` collection from `ansible/requirements.yml`
- `curl`, `jq`, OpenSSH client and `netcat-openbsd`

The runner needs network access to OpenBao, `dns01` over SSH, the DNS service on `10.206.213.250:53` for static record updates, and PyPI/Ansible Galaxy unless dependencies are mirrored or cached.

## Deployment sequence

Run the five workflows manually in this order:

1. **DNS Install** — installs `bind9`, utilities, and enables the service. It does not configure zones.
2. **DNS Config** — configures BIND and seeds the forward/reverse zones. It requires the `ansible` TSIG secret.
3. **DNS Static Hosts** — applies `dns_static_records` through `community.general.nsupdate`. Add or remove records in `ansible/group_vars/dns_servers/static_records.yml`, then run this workflow.
4. **DNS DDNS Clients** — after Kea/D2 is ready, authorizes its TSIG key in BIND. This workflow targets `dns01` only; Kea is installed and configured separately on `dhcp01` in a future phase.
5. **Stork Agent** — intentionally scaffolded and currently fails with an explanatory message. Implement the ISC Stork repository/package, agent configuration, and server registration steps before using it.

Every phase runs the two reusable linting workflows before its deployment job. A lint failure prevents that phase from deploying.

## Adding static DNS records

Edit `ansible/group_vars/dns_servers/static_records.yml`. Each record is applied using `record`, `zone`, `type`, and `value`. Include both a forward record and a PTR record when you want forward/reverse parity.

```yaml
dns_static_records:
  - record: printer
    zone: jeffrey.com
    type: A
    value: 10.206.213.45
    ttl: 3600
    state: present

  - record: 45
    zone: 213.206.10.in-addr.arpa
    type: PTR
    value: printer.jeffrey.com.
    ttl: 3600
    state: present
```

To remove a record, change its `state` to `absent` and run the DNS Static Hosts workflow. Keep the `record` and `zone` values matching the owner name and zone where the record was created.

`community.general.nsupdate` runs on the Gitea runner (via `delegate_to: localhost`), so the runner must be able to reach `10.206.213.250` on DNS port 53. `dnspython` is installed by the workflow.

## Adding another DHCP/DDNS client later

1. Add a unique TSIG secret under `homelab/data/dns` → `tsig_keys`, for example `kea02`.
2. Add a `kea02` entry under `dns_ddns_clients` in `ansible/group_vars/dns_servers/main.yml`, with a unique `key_name`, `secret_id: kea02`, algorithm and permitted record types.
3. Add `kea02` to `dns_ddns_enabled_clients` and `dns_ddns_required_clients` in `ansible/playbooks/dhcp-server.yml`.
4. Configure the matching key name, algorithm and secret in that Kea D2 instance.
5. Run **DNS DDNS Clients**. The workflow fetches the complete TSIG map and checks the required keys before it runs Ansible.

Do not reuse one TSIG secret across multiple DHCP servers unless you intentionally want them to share the same DNS update identity.

## BIND operational notes

- BIND owns the zone data under `/var/lib/bind` and maintains its dynamic-update journal. Do not overwrite live zone files with a regular Ansible template.
- If you intentionally need to change SOA/NS seed data after the zone has become dynamic, use an appropriate `rndc freeze` / edit / `rndc thaw` maintenance procedure. Back up the zone and journal first.
- `jeffrey.com` is an internal-only authoritative zone. A missing name inside this zone receives an authoritative negative answer; BIND does not forward that name to public DNS.
- DNSSEC validation applies to recursive Internet lookups. Internal zone signing is a separate design decision.
- Restrict UDP/TCP 53 to trusted LAN clients. The statistics channel defaults to loopback only on TCP 8053. Do not expose it to untrusted networks.
- These roles do not configure UFW or an external firewall. Apply equivalent restrictions in your host/network firewall.

## Manual validation commands

Run from the repository root after setting up Ansible on your workstation:

```bash
ansible-playbook -i ansible/inventory/hosts.yml ansible/playbooks/dns-install.yml --syntax-check
ansible-playbook -i ansible/inventory/hosts.yml ansible/playbooks/dns-config.yml --syntax-check
ansible-playbook -i ansible/inventory/hosts.yml ansible/playbooks/dns-hosts.yml --syntax-check
ansible-playbook -i ansible/inventory/hosts.yml ansible/playbooks/dhcp-server.yml --syntax-check
ansible-playbook -i ansible/inventory/hosts.yml ansible/playbooks/stork-agent.yml --syntax-check
```

On `dns01`:

```bash
sudo named-checkconf
sudo named-checkzone jeffrey.com /var/lib/bind/db.jeffrey.com
sudo named-checkzone 213.206.10.in-addr.arpa /var/lib/bind/db.213.206.10
sudo systemctl status bind9
```

From a LAN client:

```bash
dig @10.206.213.250 dns01.jeffrey.com A
dig @10.206.213.250 -x 10.206.213.250
dig @10.206.213.250 example.org A
```

## References

- [Ubuntu Server — DNS / BIND9](https://ubuntu.com/server/docs/how-to/networking/install-dns/)
- [BIND 9 Administrator Reference Manual — Dynamic Update Policies](https://bind9.readthedocs.io/en/latest/reference.html)
- [Ansible `community.general.nsupdate` module](https://docs.ansible.com/projects/ansible/latest/collections/community/general/nsupdate_module.html)
- [Gitea Actions documentation](https://docs.gitea.com/usage/actions/quickstart/)
