variable "mealie_deploy_ssh_public_key" {
  description = "Public half of the GitHub Actions deploy key (private half is the MEALIE_DEPLOY_SSH_KEY repo secret)."
  type        = string
}

locals {
  fcos_version = "45.20261030.3.1"
}

resource "digitalocean_custom_image" "fcos" {
  name         = "fedora-coreos-${local.fcos_version}"
  url          = "https://builds.coreos.fedoraproject.org/prod/streams/stable/builds/${local.fcos_version}/x86_64/fedora-coreos-${local.fcos_version}-digitalocean.x86_64.qcow2.gz"
  regions      = ["nyc3"]
  distribution = "Fedora"
}

data "digitalocean_ssh_keys" "all" {}

data "ct_config" "mealie" {
  content = templatefile("${path.module}/mealie.bu", {
    deploy_ssh_public_key = var.mealie_deploy_ssh_public_key
  })
  strict = true
}

resource "digitalocean_droplet" "mealie" {
  name       = "mealie"
  image      = digitalocean_custom_image.fcos.id
  region     = "nyc3"
  size       = "s-1vcpu-1gb"
  backups    = true
  monitoring = false
  ipv6       = false
  ssh_keys   = data.digitalocean_ssh_keys.all.ssh_keys[*].id
  user_data  = data.ct_config.mealie.rendered
  tags       = ["terraform", "mealie"]

  # Ignition only runs on first boot and Zincati updates the OS in place,
  # so neither a newer image nor a Butane edit should rebuild the droplet.
  # Rebuild on purpose with -replace (see podman/mealie/readme.md).
  lifecycle {
    ignore_changes = [image, user_data]
  }
}

resource "digitalocean_firewall" "mealie" {
  name        = "mealie"
  droplet_ids = [digitalocean_droplet.mealie.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

output "mealie_ipv4" {
  value = digitalocean_droplet.mealie.ipv4_address
}
