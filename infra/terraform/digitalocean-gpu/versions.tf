terraform {
  required_version = ">= 1.9"
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "2.111.0" # pinned; .terraform.lock.hcl pins its checksums
    }
    # Makes each launch's machine names unique (a destroyed node's name cannot be reused).
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
}

# The API token is read from the DIGITALOCEAN_TOKEN environment variable. It is never written
# to a file here. See README.md.
provider "digitalocean" {}
