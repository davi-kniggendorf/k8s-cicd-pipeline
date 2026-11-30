locals {
  tags = distinct(concat(["managed-by:terraform", "module:digitalocean-droplet"], var.tags))

  all_ipv4 = "0.0.0.0/0"
  all_ipv6 = "::/0"

  project_resources = compact([
    digitalocean_droplet.this.urn,
    try(digitalocean_reserved_ip.this[0].urn, null),
  ])
}

data "digitalocean_ssh_key" "this" {
  for_each = toset(var.ssh_key_names)
  name     = each.value
}

resource "digitalocean_vpc" "this" {
  name        = "${var.name}-vpc"
  region      = var.region
  ip_range    = var.vpc_ip_range
  description = "Private network for ${var.name} (managed by Terraform)"
}

resource "digitalocean_droplet" "this" {
  name              = var.name
  region            = var.region
  size              = var.size
  image             = var.image
  vpc_uuid          = digitalocean_vpc.this.id
  ssh_keys          = [for key in data.digitalocean_ssh_key.this : tostring(key.id)]
  monitoring        = var.monitoring
  backups           = var.backups
  ipv6              = var.ipv6
  user_data         = var.user_data
  droplet_agent     = true
  graceful_shutdown = true
  tags              = local.tags
}

resource "digitalocean_reserved_ip" "this" {
  count = var.create_reserved_ip ? 1 : 0

  region     = var.region
  droplet_id = digitalocean_droplet.this.id
}

resource "digitalocean_firewall" "this" {
  name        = "${var.name}-fw"
  droplet_ids = [digitalocean_droplet.this.id]

  dynamic "inbound_rule" {
    for_each = length(var.ssh_allowed_cidrs) > 0 ? [var.ssh_allowed_cidrs] : []
    content {
      protocol         = "tcp"
      port_range       = "22"
      source_addresses = inbound_rule.value
    }
  }

  dynamic "inbound_rule" {
    for_each = toset([for port in var.public_tcp_ports : tostring(port)])
    content {
      protocol         = "tcp"
      port_range       = inbound_rule.value
      source_addresses = [local.all_ipv4, local.all_ipv6]
    }
  }

  dynamic "inbound_rule" {
    for_each = var.allow_vpc_internal_traffic ? toset(["tcp", "udp"]) : toset([])
    content {
      protocol         = inbound_rule.value
      port_range       = "1-65535"
      source_addresses = [var.vpc_ip_range]
    }
  }

  dynamic "inbound_rule" {
    for_each = var.allow_vpc_internal_traffic ? [var.vpc_ip_range] : []
    content {
      protocol         = "icmp"
      source_addresses = [inbound_rule.value]
    }
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = [local.all_ipv4, local.all_ipv6]
  }

  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = [local.all_ipv4, local.all_ipv6]
  }

  outbound_rule {
    protocol              = "icmp"
    destination_addresses = [local.all_ipv4, local.all_ipv6]
  }
}

resource "digitalocean_project" "this" {
  count = var.project.create ? 1 : 0

  name        = coalesce(var.project.name, var.name)
  description = var.project.description
  purpose     = var.project.purpose
  environment = var.project.environment
  resources   = local.project_resources
}
