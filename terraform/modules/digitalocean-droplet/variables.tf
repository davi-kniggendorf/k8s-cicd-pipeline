variable "name" {
  description = "Base name for every resource (droplet, VPC, firewall). Lowercase letters, digits and hyphens."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,48}[a-z0-9])?$", var.name))
    error_message = "name must be 1-50 chars of lowercase letters, digits or hyphens, and must not start or end with a hyphen."
  }
}

variable "region" {
  description = "DigitalOcean region slug, e.g. fra1, ams3, nyc3."
  type        = string
  default     = "fra1"

  validation {
    condition     = can(regex("^[a-z]{3}[0-9]$", var.region))
    error_message = "region must be a region slug such as fra1, ams3 or nyc3."
  }
}

variable "size" {
  description = "Droplet size slug, e.g. s-1vcpu-1gb or s-2vcpu-4gb."
  type        = string
  default     = "s-1vcpu-1gb"

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)+$", var.size))
    error_message = "size must be a size slug such as s-1vcpu-1gb."
  }
}

variable "image" {
  description = "Droplet image slug (or image ID)."
  type        = string
  default     = "ubuntu-24-04-x64"

  validation {
    condition     = length(trimspace(var.image)) > 0
    error_message = "image must not be empty."
  }
}

variable "vpc_ip_range" {
  description = "Private CIDR for the VPC. Must be RFC 1918 and between /16 and /28."
  type        = string
  default     = "10.10.10.0/24"

  validation {
    condition = (
      can(cidrhost(var.vpc_ip_range, 0)) &&
      tonumber(split("/", var.vpc_ip_range)[1]) >= 16 &&
      tonumber(split("/", var.vpc_ip_range)[1]) <= 28 &&
      can(regex("^(10\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|192\\.168\\.)", var.vpc_ip_range))
    )
    error_message = "vpc_ip_range must be a valid RFC 1918 CIDR with a prefix between /16 and /28."
  }
}

variable "ssh_key_names" {
  description = "Names of SSH keys already registered in the DigitalOcean account. At least one is required (no password logins)."
  type        = list(string)

  validation {
    condition     = length(var.ssh_key_names) > 0
    error_message = "Provide at least one SSH key name."
  }
}

variable "ssh_allowed_cidrs" {
  description = "Source CIDRs allowed to reach SSH (port 22). Empty list disables SSH ingress entirely."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for cidr in var.ssh_allowed_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Every entry in ssh_allowed_cidrs must be a valid CIDR (e.g. 203.0.113.10/32)."
  }

  validation {
    condition     = !anytrue([for cidr in var.ssh_allowed_cidrs : contains(["0.0.0.0/0", "::/0"], cidr)])
    error_message = "SSH must not be open to the whole internet; restrict ssh_allowed_cidrs to known addresses."
  }
}

variable "public_tcp_ports" {
  description = "TCP ports open to the internet (IPv4 and IPv6)."
  type        = list(number)
  default     = [80, 443]

  validation {
    condition     = alltrue([for port in var.public_tcp_ports : port >= 1 && port <= 65535 && floor(port) == port])
    error_message = "public_tcp_ports must contain integers between 1 and 65535."
  }

  validation {
    condition     = !contains(var.public_tcp_ports, 22)
    error_message = "Port 22 is managed by ssh_allowed_cidrs; do not expose it publicly."
  }
}

variable "allow_vpc_internal_traffic" {
  description = "Allow all TCP/UDP/ICMP traffic originating from inside the VPC."
  type        = bool
  default     = true
}

variable "monitoring" {
  description = "Install the DigitalOcean metrics agent (enables droplet monitoring and alerts)."
  type        = bool
  default     = true
}

variable "backups" {
  description = "Enable weekly droplet backups (billed extra)."
  type        = bool
  default     = false
}

variable "ipv6" {
  description = "Assign a public IPv6 address."
  type        = bool
  default     = true
}

variable "user_data" {
  description = "Optional cloud-init user data. Changing it replaces the droplet."
  type        = string
  default     = null

  validation {
    condition     = var.user_data == null || length(coalesce(var.user_data, "")) <= 65536
    error_message = "user_data must be at most 64 KiB."
  }
}

variable "create_reserved_ip" {
  description = "Allocate a reserved (static) public IPv4 and attach it to the droplet."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Extra tags for the droplet. Default tags 'managed-by:terraform' and 'module:digitalocean-droplet' are always added."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for tag in var.tags : can(regex("^[A-Za-z0-9:_-]{1,255}$", tag))])
    error_message = "Tags may only contain letters, digits, colons, hyphens and underscores (max 255 chars)."
  }
}

variable "project" {
  description = "Optionally create a DigitalOcean project and assign the droplet (and reserved IP) to it."
  type = object({
    create      = optional(bool, false)
    name        = optional(string)
    description = optional(string, "Managed by Terraform")
    purpose     = optional(string, "Web Application")
    environment = optional(string, "Development")
  })
  default = {}

  validation {
    condition     = contains(["Development", "Staging", "Production"], var.project.environment)
    error_message = "project.environment must be one of Development, Staging or Production."
  }
}
