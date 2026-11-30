output "public_ip" {
  description = "Public address of the server."
  value       = module.app_server.public_ip
}

output "private_ip" {
  description = "Private address inside the VPC."
  value       = module.app_server.ipv4_address_private
}

output "ssh_command" {
  description = "SSH command (reachable only from ssh_allowed_cidrs)."
  value       = module.app_server.ssh_command
}

output "firewall_id" {
  description = "ID of the cloud firewall attached to the droplet."
  value       = module.app_server.firewall_id
}
