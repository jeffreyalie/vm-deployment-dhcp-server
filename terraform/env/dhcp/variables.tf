# ---------------------------------------------------------------------------
# LXD Provider Configuration
# ---------------------------------------------------------------------------

variable "lxd_address" {
  type = string
}

# variable "lxd_trust_password" {
#   type        = string
#   description = "The trust password for the LXD host"
#   sensitive   = true
# }

# ---------------------------------------------------------------------------
# VM Configuration (defined in tfvars)
# ---------------------------------------------------------------------------

variable "vm_name" {
  type = string
}

variable "domain" {
  description = "domain name"
  type        = string
  default = "local"
}

variable "os_type" {
  type    = string
  description = "Combined in locals to form vm name"
}

variable "environment" {
  type        = string
  description = "Passed from GHA input TFVAR_environment (e.g. dev, staging, prod) amd Combined in locals to form vm name"
}

variable "static_ip" {
  description = "Static IPv4 in CIDR form (e.g. 192.168.1.50/24). Leave null for DHCP."
  type        = string
  default     = null
}

variable "gateway" {
  description = "Default gateway. Required when static_ip is set."
  type        = string
  default     = null
}

variable "nameservers" {
  description = "DNS servers used when static_ip is set."
  type        = list(string)
  default     = ["1.1.1.1", "8.8.8.8"]
}

variable "image" {
  type    = string
  default = "ubuntu-26.04-vm"
}

variable "network" {
  type    = string
  default = "lxdbr0"
}

variable "storage_pool" {
  type = string
}

variable "disk_size" {
  type = string
}

variable "cpu_count" {
  type = number
}

variable "memory_size" {
  type = string
}

# ---------------------------------------------------------------------------
# SSH Configuration (Ansible) - cloud init will use this to setup the VM for Ansible access
# ---------------------------------------------------------------------------

variable "ansible_ssh_public_key" {
  type = string
}
