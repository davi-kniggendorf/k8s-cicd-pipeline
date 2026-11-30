output "droplet_id" {
  description = "ID of the droplet."
  value       = digitalocean_droplet.this.id
}

output "droplet_urn" {
  description = "URN of the droplet (used to assign it to projects)."
  value       = digitalocean_droplet.this.urn
}

output "ipv4_address" {
  description = "Public IPv4 address of the droplet."
  value       = digitalocean_droplet.this.ipv4_address
}

output "ipv4_address_private" {
  description = "Private IPv4 address inside the VPC."
  value       = digitalocean_droplet.this.ipv4_address_private
}

output "ipv6_address" {
  description = "Public IPv6 address (empty when ipv6 = false)."
  value       = digitalocean_droplet.this.ipv6_address
}

output "reserved_ip" {
  description = "Reserved IPv4 address, or null when create_reserved_ip = false."
  value       = try(digitalocean_reserved_ip.this[0].ip_address, null)
}

output "public_ip" {
  description = "Address clients should use: the reserved IP when present, otherwise the droplet IPv4."
  value       = try(digitalocean_reserved_ip.this[0].ip_address, digitalocean_droplet.this.ipv4_address)
}

output "vpc_id" {
  description = "ID of the VPC."
  value       = digitalocean_vpc.this.id
}

output "firewall_id" {
  description = "ID of the cloud firewall."
  value       = digitalocean_firewall.this.id
}

output "project_id" {
  description = "ID of the project, or null when project.create = false."
  value       = try(digitalocean_project.this[0].id, null)
}

output "ssh_command" {
  description = "Convenience SSH command (only reachable from ssh_allowed_cidrs)."
  value       = "ssh root@${try(digitalocean_reserved_ip.this[0].ip_address, digitalocean_droplet.this.ipv4_address)}"
}
