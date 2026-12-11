# What's included

| Component | Included |
| --------- | -------- |
| BIND9 installation role	| Ready |
| BIND9 configuration role	| Ready |
| Static DNS records role	| Ready |
| DHCP DDNS authorization role	| Ready |
| Stork agent role	| Scaffold |
| Five deployment workflows	| Included |
| Ansible CI workflow	| Included |
| OpenBao AppRole integration	| Included |
| SSH key retrieval	| Included |
| Documentation | Included |

## Before pushing to Gitea
There are three things to configure:

1. SSH user

Open ```ansible/inventory/hosts.yml``` and replace the placeholder ```ubuntu``` with your actual cloud-init SSH user.

2. OpenBao secrets
```bash
The repository expects:
homelab/data/ansible:
  ssh_private_key: "..."

homelab/data/dns:
  tsig_keys:
    ansible: "..."
    kea01: "..."
```

The kea01 key will be used when you implement Kea DHCP-DDNS.

3. Gitea Actions secrets

Configure:
- VAULT_ADDR
- VAULT_ROLE_ID
- VAULT_SECRET_ID
- SSH_KNOWN_HOSTS (recommended)

**Deployment order**

1. DNS Install — install BIND9.
2. DNS Config — configure zones, recursion, forwarders, ACLs, DNSSEC validation and TSIG.
3. DNS Static Hosts — manage A and PTR records through Ansible.
4. DNS DDNS Clients — authorize Kea D2 in BIND.
5. Stork Agent — implement when ready.

**Two important notes:**
- Dynamic zone files are initialized only once under ```/var/lib/bind;``` subsequent deployments won't overwrite BIND's dynamically updated records. 
  Ubuntu+1
- Static updates use ```community.general.nsupdate```, executed on the Gitea runner, with dnspython installed by the deployment script. 
  Ansible Community Documentation
I've verified the YAML parsing, shell syntax and archive integrity. I haven't executed Ansible against your VM or performed a live BIND validation, so run the CI workflow before the first deployment.

You can now extract this ZIP into your homelab Gitea repository and begin with the DNS Install workflow.