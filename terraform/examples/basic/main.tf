# The provider reads the API token from the DIGITALOCEAN_TOKEN environment variable.
# Never hardcode tokens in .tf or .tfvars files.
provider "digitalocean" {}

module "app_server" {
  source = "../../modules/digitalocean-droplet"

  name              = var.name
  region            = var.region
  size              = var.size
  vpc_ip_range      = var.vpc_ip_range
  ssh_key_names     = var.ssh_key_names
  ssh_allowed_cidrs = var.ssh_allowed_cidrs
  public_tcp_ports  = [80, 443]
  user_data         = file("${path.module}/cloud-init.yaml")
  tags              = ["env:${lower(var.environment)}", "app:quotes-api"]

  project = {
    create      = true
    name        = "${var.name}-${lower(var.environment)}"
    environment = var.environment
  }
}
