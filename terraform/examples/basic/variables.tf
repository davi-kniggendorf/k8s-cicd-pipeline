variable "name" {
  description = "Base name for the droplet and related resources."
  type        = string
  default     = "quotes-demo"
}

variable "environment" {
  description = "Environment name used for tags and the project (Development, Staging or Production)."
  type        = string
  default     = "Development"
}

variable "region" {
  description = "DigitalOcean region slug."
  type        = string
  default     = "fra1"
}

variable "size" {
  description = "Droplet size slug."
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "vpc_ip_range" {
  description = "Private CIDR for the VPC."
  type        = string
  default     = "10.10.10.0/24"
}

variable "ssh_key_names" {
  description = "Names of SSH keys already uploaded to the DigitalOcean account."
  type        = list(string)
}

variable "ssh_allowed_cidrs" {
  description = "CIDRs allowed to SSH into the droplet (e.g. your office or VPN egress IP)."
  type        = list(string)
  default     = []
}
