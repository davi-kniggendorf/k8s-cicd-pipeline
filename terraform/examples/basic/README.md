# Example: basic application server

Root configuration that uses the [`digitalocean-droplet`](../../modules/digitalocean-droplet)
module to create a VPC, a hardened Ubuntu droplet (cloud-init in `cloud-init.yaml`), a cloud
firewall and a DigitalOcean project.

This repository only **validates** it (`make tf-validate`, CI job `terraform`). To use it for real:

```bash
export DIGITALOCEAN_TOKEN=...            # never commit tokens
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

The provider version is pinned exactly in `versions.tf` and locked in `.terraform.lock.hcl`.
A commented S3-compatible (Spaces) remote backend is included in `versions.tf`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.6.0 |
| <a name="requirement_digitalocean"></a> [digitalocean](#requirement\_digitalocean) | 2.109.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_app_server"></a> [app\_server](#module\_app\_server) | ../../modules/digitalocean-droplet | n/a |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name used for tags and the project (Development, Staging or Production). | `string` | `"Development"` | no |
| <a name="input_name"></a> [name](#input\_name) | Base name for the droplet and related resources. | `string` | `"quotes-demo"` | no |
| <a name="input_region"></a> [region](#input\_region) | DigitalOcean region slug. | `string` | `"fra1"` | no |
| <a name="input_size"></a> [size](#input\_size) | Droplet size slug. | `string` | `"s-1vcpu-1gb"` | no |
| <a name="input_ssh_allowed_cidrs"></a> [ssh\_allowed\_cidrs](#input\_ssh\_allowed\_cidrs) | CIDRs allowed to SSH into the droplet (e.g. your office or VPN egress IP). | `list(string)` | `[]` | no |
| <a name="input_ssh_key_names"></a> [ssh\_key\_names](#input\_ssh\_key\_names) | Names of SSH keys already uploaded to the DigitalOcean account. | `list(string)` | n/a | yes |
| <a name="input_vpc_ip_range"></a> [vpc\_ip\_range](#input\_vpc\_ip\_range) | Private CIDR for the VPC. | `string` | `"10.10.10.0/24"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_firewall_id"></a> [firewall\_id](#output\_firewall\_id) | ID of the cloud firewall attached to the droplet. |
| <a name="output_private_ip"></a> [private\_ip](#output\_private\_ip) | Private address inside the VPC. |
| <a name="output_public_ip"></a> [public\_ip](#output\_public\_ip) | Public address of the server. |
| <a name="output_ssh_command"></a> [ssh\_command](#output\_ssh\_command) | SSH command (reachable only from ssh\_allowed\_cidrs). |
<!-- END_TF_DOCS -->
