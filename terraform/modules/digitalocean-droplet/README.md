# digitalocean-droplet

Reusable Terraform module that provisions a single application server on DigitalOcean with a
secure-by-default network setup:

- **VPC** with a private RFC 1918 range (validated, /16 to /28).
- **Droplet** attached to the VPC, SSH-key only (keys referenced by name), metrics agent,
  optional backups, IPv6 and cloud-init user data.
- **Cloud firewall**: SSH only from an allow-list (opening it to `0.0.0.0/0` is rejected by
  validation), configurable public TCP ports, intra-VPC traffic, unrestricted egress.
- Optional **reserved IP** and **project** assignment. Default tags
  `managed-by:terraform` and `module:digitalocean-droplet` are always applied.

## Usage

```hcl
module "app_server" {
  source = "../../modules/digitalocean-droplet"

  name              = "quotes-demo"
  region            = "fra1"
  ssh_key_names     = ["workstation"]
  ssh_allowed_cidrs = ["203.0.113.10/32"]
  public_tcp_ports  = [80, 443]

  project = {
    create      = true
    environment = "Development"
  }
}
```

A complete root configuration lives in [`../../examples/basic`](../../examples/basic).

The tables below are generated with `make tf-docs` (terraform-docs).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.6.0 |
| <a name="requirement_digitalocean"></a> [digitalocean](#requirement\_digitalocean) | ~> 2.109 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_digitalocean"></a> [digitalocean](#provider\_digitalocean) | 2.109.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [digitalocean_droplet.this](https://registry.terraform.io/providers/digitalocean/digitalocean/latest/docs/resources/droplet) | resource |
| [digitalocean_firewall.this](https://registry.terraform.io/providers/digitalocean/digitalocean/latest/docs/resources/firewall) | resource |
| [digitalocean_project.this](https://registry.terraform.io/providers/digitalocean/digitalocean/latest/docs/resources/project) | resource |
| [digitalocean_reserved_ip.this](https://registry.terraform.io/providers/digitalocean/digitalocean/latest/docs/resources/reserved_ip) | resource |
| [digitalocean_vpc.this](https://registry.terraform.io/providers/digitalocean/digitalocean/latest/docs/resources/vpc) | resource |
| [digitalocean_ssh_key.this](https://registry.terraform.io/providers/digitalocean/digitalocean/latest/docs/data-sources/ssh_key) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_allow_vpc_internal_traffic"></a> [allow\_vpc\_internal\_traffic](#input\_allow\_vpc\_internal\_traffic) | Allow all TCP/UDP/ICMP traffic originating from inside the VPC. | `bool` | `true` | no |
| <a name="input_backups"></a> [backups](#input\_backups) | Enable weekly droplet backups (billed extra). | `bool` | `false` | no |
| <a name="input_create_reserved_ip"></a> [create\_reserved\_ip](#input\_create\_reserved\_ip) | Allocate a reserved (static) public IPv4 and attach it to the droplet. | `bool` | `false` | no |
| <a name="input_image"></a> [image](#input\_image) | Droplet image slug (or image ID). | `string` | `"ubuntu-24-04-x64"` | no |
| <a name="input_ipv6"></a> [ipv6](#input\_ipv6) | Assign a public IPv6 address. | `bool` | `true` | no |
| <a name="input_monitoring"></a> [monitoring](#input\_monitoring) | Install the DigitalOcean metrics agent (enables droplet monitoring and alerts). | `bool` | `true` | no |
| <a name="input_name"></a> [name](#input\_name) | Base name for every resource (droplet, VPC, firewall). Lowercase letters, digits and hyphens. | `string` | n/a | yes |
| <a name="input_project"></a> [project](#input\_project) | Optionally create a DigitalOcean project and assign the droplet (and reserved IP) to it. | <pre>object({<br/>    create      = optional(bool, false)<br/>    name        = optional(string)<br/>    description = optional(string, "Managed by Terraform")<br/>    purpose     = optional(string, "Web Application")<br/>    environment = optional(string, "Development")<br/>  })</pre> | `{}` | no |
| <a name="input_public_tcp_ports"></a> [public\_tcp\_ports](#input\_public\_tcp\_ports) | TCP ports open to the internet (IPv4 and IPv6). | `list(number)` | <pre>[<br/>  80,<br/>  443<br/>]</pre> | no |
| <a name="input_region"></a> [region](#input\_region) | DigitalOcean region slug, e.g. fra1, ams3, nyc3. | `string` | `"fra1"` | no |
| <a name="input_size"></a> [size](#input\_size) | Droplet size slug, e.g. s-1vcpu-1gb or s-2vcpu-4gb. | `string` | `"s-1vcpu-1gb"` | no |
| <a name="input_ssh_allowed_cidrs"></a> [ssh\_allowed\_cidrs](#input\_ssh\_allowed\_cidrs) | Source CIDRs allowed to reach SSH (port 22). Empty list disables SSH ingress entirely. | `list(string)` | `[]` | no |
| <a name="input_ssh_key_names"></a> [ssh\_key\_names](#input\_ssh\_key\_names) | Names of SSH keys already registered in the DigitalOcean account. At least one is required (no password logins). | `list(string)` | n/a | yes |
| <a name="input_tags"></a> [tags](#input\_tags) | Extra tags for the droplet. Default tags 'managed-by:terraform' and 'module:digitalocean-droplet' are always added. | `list(string)` | `[]` | no |
| <a name="input_user_data"></a> [user\_data](#input\_user\_data) | Optional cloud-init user data. Changing it replaces the droplet. | `string` | `null` | no |
| <a name="input_vpc_ip_range"></a> [vpc\_ip\_range](#input\_vpc\_ip\_range) | Private CIDR for the VPC. Must be RFC 1918 and between /16 and /28. | `string` | `"10.10.10.0/24"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_droplet_id"></a> [droplet\_id](#output\_droplet\_id) | ID of the droplet. |
| <a name="output_droplet_urn"></a> [droplet\_urn](#output\_droplet\_urn) | URN of the droplet (used to assign it to projects). |
| <a name="output_firewall_id"></a> [firewall\_id](#output\_firewall\_id) | ID of the cloud firewall. |
| <a name="output_ipv4_address"></a> [ipv4\_address](#output\_ipv4\_address) | Public IPv4 address of the droplet. |
| <a name="output_ipv4_address_private"></a> [ipv4\_address\_private](#output\_ipv4\_address\_private) | Private IPv4 address inside the VPC. |
| <a name="output_ipv6_address"></a> [ipv6\_address](#output\_ipv6\_address) | Public IPv6 address (empty when ipv6 = false). |
| <a name="output_project_id"></a> [project\_id](#output\_project\_id) | ID of the project, or null when project.create = false. |
| <a name="output_public_ip"></a> [public\_ip](#output\_public\_ip) | Address clients should use: the reserved IP when present, otherwise the droplet IPv4. |
| <a name="output_reserved_ip"></a> [reserved\_ip](#output\_reserved\_ip) | Reserved IPv4 address, or null when create\_reserved\_ip = false. |
| <a name="output_ssh_command"></a> [ssh\_command](#output\_ssh\_command) | Convenience SSH command (only reachable from ssh\_allowed\_cidrs). |
| <a name="output_vpc_id"></a> [vpc\_id](#output\_vpc\_id) | ID of the VPC. |
<!-- END_TF_DOCS -->
