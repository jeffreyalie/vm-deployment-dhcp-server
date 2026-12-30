# Kea DHCP with DDNS to BIND: Terraform & Ansible Deployment

This repository provides a complete infrastructure-as-code solution for provisioning and configuring DHCP servers using Kea DHCP with DDNS integration to BIND DNS. The project uses Terraform for infrastructure provisioning and Ansible for software configuration, managed through Gitea Actions CI/CD workflows.

## Project Overview

This solution automates the deployment of Kea DHCP servers with integrated DDNS functionality to BIND DNS servers. It provides a robust, scalable, and maintainable approach to managing DHCP services in a cloud-native environment using Terraform and Ansible for infrastructure provisioning and configuration management respectively.

## Folder Architecture

```
.
├── terraform/                    # Terraform configurations
│   ├── modules/                  # Reusable modules
│   │   └── lxd-vm/               # LXD VM provisioning module
│   └── env/                      # Environment-specific configurations
│       └── dhcp/                 # DHCP environment configuration
├── ansible/                      # Ansible playbooks and roles
│   ├── playbooks/                # Main playbooks
│   │   ├── kea_install.yml       # Installs Kea DHCP packages
│   │   ├── kea_config.yml        # Configures Kea DHCPv4, DHCPv6 and DHCP-DDNS
│   │   └── stork_agent.yml       # Installs and registers Stork agent
│   ├── roles/                    # Ansible roles
│   │   ├── kea_install/          # Installs Kea packages and verifies versions
│   │   ├── kea_config/           # Configures all Kea components using Jinja2 templates
│   │   └── stork_agent/          # Installs and registers the Stork agent
│   ├── inventory/                # Inventory structure
│   │   ├── inventory.yml         # Main inventory file defining groups
│   │   ├── group_vars/           # Group variables for all Kea servers
│   │   └── host_vars/            # Host-specific variables
│   └── vars/                     # Variables files
├── .gitea/workflows/             # Gitea Actions workflows
│   ├── terraform-apply-openbao.yml  # Terraform apply workflow using OpenBao for secrets
│   ├── terraform-destroy.yaml     # Terraform destroy workflow
│   ├── kea-config-openbao.yml     # Ansible configuration workflow
│   ├── kea-install-openbao.yml    # Ansible installation workflow
│   └── kea-add-stork-agent.yml    # Stork agent deployment workflow
├── Makefile                      # Development utilities
└── CLAUDE.md                     # Project documentation for Claude Code
```

## Current Workflow Diagram

```mermaid
graph TD
    A[Terraform Apply] --> B[Create LXD VM]
    B --> C[Ansible Install Kea]
    C --> D[Ansible Configure Kea]
    D --> E[Ansible Add Stork Agent]
    E --> F[Deployment Complete]

    subgraph "Infrastructure Provisioning"
        A
        B
    end

    subgraph "Configuration Management"
        C
        D
        E
    end
```

## Current GHA Deployment Steps

The deployment workflow follows these steps:

1. **Terraform Provisioning**:
   - Terraform creates LXD VMs using the `lxd-vm` module
   - Infrastructure state is managed through S3-compatible storage (SeaweedFS)
   - VM naming convention: `<environment>-<os_type>-<vm_name>` (e.g., `dhcp-ubuntu-kea01`)

2. **Ansible Configuration**:
   - Install Kea DHCP packages (`kea_install.yml`)
   - Configure Kea DHCPv4, DHCPv6 and DHCP-DDNS components (`kea_config.yml`)
   - Install and register Stork agent (`stork_agent.yml`)

3. **State Management**:
   - All operations run from repository root directory
   - State stored in S3-compatible storage at path: `s3://tfstate/state/<environment>/<vm_name>/terraform.tfstate`
   - SSH hardening enabled in cloud-init template with password authentication disabled for ansible user

## Secrets Used

All secrets are managed through Gitea organization-level settings and OpenBao:

### Required Secrets:
- `LXD_ADDRESS`: LXD server address for Terraform connections
- `LXD_CLIENT_CERT`: LXD client certificate for secure connections  
- `LXD_CLIENT_KEY`: LXD client private key for secure connections
- `S3_ENDPOINT`: S3-compatible storage endpoint URL
- `S3_ACCESS_KEY`: Access key for S3 storage
- `S3_SECRET_KEY`: Secret key for S3 storage
- `ANSIBLE_SSH_PUBLIC_KEY`: SSH public key for Ansible deployments
- `ANSIBLE_SSH_PRIVATE_KEY`: SSH private key for Ansible deployments

### OpenBao Secrets (KV v2, mount `homelab`):
- `homelab/ansible/ssh_private_key`: SSH private key for ansible user access
- `homelab/dns/dhcp01_tsig_secret`: TSIG secret for DDNS updates to BIND
- `homelab/stork/stork_server_token`: Token for Stork agent registration

## Development Workflow

1. **Terraform Operations**:
   ```bash
   cd terraform/env/dhcp
   terraform init -backend-config="endpoint=http://minio-host:9000" \
     -backend-config="bucket=terraform-state" \
     -backend-config="key=state/dhcp/kea01/terraform.tfstate" \
     -backend-config="region=us-east-1" \
     -backend-config="access_key=<key>" \
     -backend-config="secret_key=<secret>" \
     -backend-config="skip_credentials_validation=true" \
     -backend-config="skip_metadata_api_check=true" \
     -backend-config="skip_requesting_account_id=true" \
     -backend-config="force_path_style=true"
   terraform plan -var-file="kea01.tfvars"
   terraform apply -auto-approve -var-file="kea01.tfvars"
   ```

2. **Ansible Operations**:
   ```bash
   # Lint playbooks
   ansible-lint ansible/playbooks/kea_config.yml
   
   # Validate syntax
   ansible-playbook ansible/playbooks/kea_config.yml --syntax-check
   
   # Run specific playbooks
   ansible-playbook ansible/playbooks/kea_install.yml
   ansible-playbook ansible/playbooks/kea_config.yml
   ansible-playbook ansible/playbooks/stork_agent.yml
   ```

3. **Makefile Commands**:
   ```bash
   make lint-yaml          # Lint YAML files
   make lint-action        # Lint workflow actions
   make lint-helm          # Lint Helm charts
   ```

## Key Features

- **Modular Architecture**: Separate Terraform and Ansible components for clear separation of concerns
- **Idempotent Operations**: All configurations are designed to be safe for repeated execution
- **DDNS Integration**: Automatic DNS registration with BIND using TSIG updates
- **Stork Integration**: Monitoring and management through Stork agent
- **Security Hardening**: SSH hardening in cloud-init templates, password authentication disabled
- **High Availability Support**: Ready for HA deployment with kea02 server

## Configuration Files Structure

- **Main configuration**: `ansible/vars/add_reservation.yml` - Contains DHCP reservations
- **Group variables**: `ansible/inventory/group_vars/dhcp_servers/` - Shared across all Kea servers  
- **Host variables**: `ansible/inventory/host_vars/kea01/` - Per-server specific settings
- **Templates**: `ansible/roles/*/templates/` - Jinja2 templates for configuration files
- **Roles**: `ansible/roles/*` - Modular Ansible roles for installation, configuration and Stork agent

## Common Development Tasks

1. **Adding DHCP reservations**: Edit `ansible/vars/add_reservation.yml`
2. **Modifying Kea server settings**: Modify files in `ansible/inventory/group_vars/dhcp_servers/`
3. **Changing host-specific settings**: Modify files in `ansible/inventory/host_vars/kea01/`  
4. **Updating configuration templates**: Modify Jinja2 templates in `ansible/roles/*/templates/`
5. **Adding new Kea server**: Create corresponding host_vars directory and inventory entries

## Security Considerations

- SSH hardening enabled in cloud-init template
- Password authentication disabled for ansible user
- SSH keys used for both Terraform LXD connections and Ansible deployment
- Secrets managed through Gitea organization-level settings
- All configuration files are properly templated to avoid hardcoding sensitive data