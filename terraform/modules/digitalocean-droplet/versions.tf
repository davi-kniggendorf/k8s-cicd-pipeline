terraform {
  required_version = ">= 1.6.0"

  required_providers {
    digitalocean = {
      source = "digitalocean/digitalocean"
      # Pessimistic constraint for a reusable module; root configurations pin the exact version.
      version = "~> 2.109"
    }
  }
}
