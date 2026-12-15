# ---------------------------------------------------------------------------
# LXD Virtual Machine Module
# ---------------------------------------------------------------------------
terraform {
  required_version = ">= 1.5.0"

  required_providers {
    lxd = {
      source  = "terraform-lxd/lxd"
      version = "~> 2.0"
    }
  }

}

# ---------------------------------------------------------------------------
# Cloud-init template - ssh key for ansible user (defined in cloud-init/user-data.yaml) and vm hostname
# ---------------------------------------------------------------------------
locals {
  instance_name = "${var.environment}-${var.os_type}-${var.vm_name}"

  user_data = templatefile("${path.module}/cloud-init/user-data.yaml", {
    ansible_ssh_public_key = var.ansible_ssh_public_key
    vm_hostname            = var.vm_name
    domain                 = var.domain
  })

  network_config = templatefile("${path.module}/cloud-init/network-config.yaml.tftpl", {
    static_ip   = var.static_ip
    gateway     = var.gateway
    nameservers = var.nameservers
    domain      = var.domain
  })
}

resource "lxd_instance" "ubuntu_vm" {
  name    = local.instance_name
  image   = var.image
  type    = "virtual-machine"
  running = true

  config = {
    "user.user-data"      = local.user_data
    "user.network-config" = local.network_config
    "boot.autostart"      = "true"
  }

  # NIC – attach to lxdbr0 (DHCP is handled by cloud-init / netplan)
  device {
    name = "eth0"
    type = "nic"
    properties = {
      network = var.network
    }
  }

  # Root disk
  device {
    name = "root"
    type = "disk"
    properties = {
      pool = var.storage_pool
      path = "/"
      size = var.disk_size
    }
  }

  # CPU & memory limits
  limits = {
    cpu    = tostring(var.cpu_count)
    memory = var.memory_size
  }

  lifecycle {
    precondition {
      condition     = var.static_ip == null || var.gateway != null
      error_message = "gateway must be set when static_ip is set."
    }
  }
}
