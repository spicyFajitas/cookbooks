# Imported 2026-07-19 to match actual state after out-of-band config drift
# (previously-tracked droplet id 353961664 no longer exists; this droplet
# has been running unmanaged since 2025-12-13). Image is pinned by numeric
# id because "24.04 (LTS) x64" is now a retired image slug that DO no
# longer resolves by name for existing droplets.
resource "digitalocean_droplet" "web_application" {
    backups              = true
    image                = "195932981"
    ipv6                 = false
    monitoring           = false
    name                 = "ubuntu-s-1vcpu-512mb-10gb-nyc3-01"
    region               = "nyc3"
    resize_disk          = true
    size                 = "s-1vcpu-1gb"
    # No tags currently applied (drift) -- was previously
    # ["terraform", "uptime_kuma"] for Ansible dynamic-inventory grouping.
    tags                 = []
}

# magic-temp-cloud (DOKS) was the temporary cluster used during the
# 2026-07 cross-country move -- see kubernetes/magic-cloud-temp-teardown.md.
# Deleted 2026-08 directly via the DO console (cost), not through that
# doc's terraform destroy step, so state was reconciled after the fact
# with `terraform state rm`. Cutover back to k3s confirmed working
# (magic/homepage/grafana all serving) before this block was removed.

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
