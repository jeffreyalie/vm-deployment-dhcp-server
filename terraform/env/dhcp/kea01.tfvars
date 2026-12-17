# ---------------------------------------------------------------
# Rename this file to terraform.tfvars and fill in your values.
# DO NOT commit terraform.tfvars with real keys to the repository.
# Use Gitea Secrets (TF_VAR_ansible_ssh_public_key) instead.
# ---------------------------------------------------------------

# vm_name = Combination of input from GHA and os_type

# Paste your ansible user's SSH public key here
# ansible_ssh_public_key = "ssh-ed25519 AAAA... user@host"


# DHCP: just omit static_ip
# Static IP
static_ip   = "10.206.213.230/24"
gateway     = "10.206.213.1"
nameservers = ["10.206.213.250", "8.8.8.8", "1.1.1.1"]
domain      = "jeffrey.com"

storage_pool = "default"
os_type      = "ubuntu-vm"
image        = "ubuntu-26.04-vm"
network      = "lxdbr0"
disk_size    = "10GiB"
cpu_count    = 2
memory_size  = "2GiB"
