# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

This is a Terraform and Ansible-based infrastructure-as-code solution for provisioning Ubuntu VMs on LXD with automated deployment. The project uses Gitea Actions for CI/CD automation and manages state through MinIO.

## Key Components

### Terraform Infrastructure
- **Core Module**: `terraform/modules/lxd-vm/` - Reusable LXD VM provisioning module
- **Environments**: Separate Terraform configurations per environment (`dev`, `prod`) in `terraform/env/`
- **State Management**: Uses MinIO as backend for Terraform state storage
- **VM Naming Convention**: `<environment>-<os_type>-<vm_name>` (e.g., `dev-ubuntu-vm-dev01`)

### Ansible Deployment
- **Playbook**: `ansible/playbook.yml` - Main deployment playbook
- **Roles**: Located in `ansible/roles/` directory 
- **Inventory**: Dynamic, set via environment variable `VM_IP`
- **SSH Configuration**: Uses SSH keys for both Terraform LXD connections and Ansible deployment

### Gitea Actions Workflows
- **Workflows**: Defined in `.gitea/workflows/` directory
- **Secrets Management**: All secrets configured at Gitea org level (Infra org)
- **Variables**: Workflow inputs must match specific patterns (`environment = dev/prod`, `vm_name = <name>.tfvars`)

## Important Commands

### Terraform Operations
```bash
# Validate configuration
terraform validate

# Format all .tf files  
terraform fmt -check -diff

# Initialize environment (example for dev)
cd terraform/env/dev
terraform init -backend-config="endpoint=http://minio-host:9000" \
  -backend-config="bucket=terraform-state" \
  -backend-config="key=state/dev/dev01/terraform.tfstate" \
  -backend-config="region=us-east-1" \
  -backend-config="access_key=<key>" \
  -backend-config="secret_key=<secret>" \
  -backend-config="skip_credentials_validation=true" \
  -backend-config="skip_metadata_api_check=true" \
  -backend-config="skip_requesting_account_id=true" \
  -backend-config="force_path_style=true"

# Plan and apply changes
terraform plan -var-file="dev01.tfvars"
terraform apply -auto-approve -var-file="dev01.tfvars"

# Show outputs
terraform output vm_ip

# Destroy VM
terraform destroy -var-file="dev01.tfvars"
```

### Ansible Operations
```bash
# Lint playbook
ansible-lint ansible/playbook.yml

# Validate syntax
ansible-playbook ansible/playbook.yml --syntax-check

# Run playbook manually (example)
VM_IP=192.168.1.100
ansible-playbook -i "$VM_IP," \
  -u ansible \
  --private-key ~/.ssh/id_rsa \
  ansible/playbook.yml
```

## Key Constraints and Requirements

1. **Version Compatibility**: 
   - Terraform ≥ 1.5 required
   - LXD installed via snap on Ubuntu 24.04 host

2. **Secrets Management**:
   - All secrets configured at Gitea org level for workflows
   - Required secrets: `LXD_ADDRESS`, `LXD_CLIENT_CERT`, `LXD_CLIENT_KEY`
   - MinIO secrets: `MINIO_ENDPOINT`, `MINIO_ACCESS_KEY`, `MINIO_SECRET_KEY`
   - Ansible SSH keys: `ANSIBLE_SSH_PUBLIC_KEY`, `ANSIBLE_SSH_PRIVATE_KEY`

3. **Deployment Flow**:
   - Terraform first creates the VM, then Ansible configures it
   - State stored in MinIO at path: `s3://terraform-state/state/<environment>/<vm_name>/terraform.tfstate`
   - SSH hardening enabled in cloud-init template with password authentication disabled for ansible user

## Development Workflow

1. **Terraform**: Use `terraform/env/dev` or `terraform/env/prod` directories
2. **Ansible**: Modify playbooks and roles in `ansible/` directory
3. **Gitea Actions**: Update workflows in `.gitea/workflows/` directory
4. **State Management**: All operations run from repository root directory

## Security Considerations

- SSH hardening enabled in cloud-init template
- Password authentication disabled for ansible user
- SSH keys used for both Terraform LXD connections and Ansible deployment
- Secrets managed through Gitea organization-level settings