resource "digitalocean_ssh_key" "this" {
  name       = "${var.name}-${random_id.run.hex}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# New on every launch (created again after a destroy), so names are never reused.
resource "random_id" "run" {
  byte_length = 2
}

locals {
  names = [for i in range(var.node_count) : "${var.name}-${random_id.run.hex}-${i + 1}"]
}

resource "digitalocean_droplet" "gpu" {
  count      = var.node_count
  depends_on = [terraform_data.node_cleanup]
  name       = local.names[count.index]
  region     = var.region
  size       = var.size
  image      = var.image
  ssh_keys   = [digitalocean_ssh_key.this.fingerprint]
  monitoring = true
  ipv6       = false
  tags       = ["homelab", "gpu", "managed-by-terraform"]

  # Joins the tailnet on first boot. sensitive() keeps the key out of plan output.
  user_data = sensitive(templatefile("${path.module}/tailscale-init.sh.tftpl", {
    auth_key        = var.tailscale_auth_key
    hostname        = local.names[count.index]
    tags            = join(",", var.tailscale_tags)
    tailscale_ssh   = var.tailscale_ssh
    join            = var.rke2_join_token != ""
    rke2_token      = var.rke2_join_token
    gpu_driver      = var.gpu_driver
    rke2_server     = var.rke2_server
    join_script_b64 = base64encode(file("${path.module}/../../../bootstrap/join-gpu-worker.sh"))
  }))
}

# Inbound: nothing, unless allowed_ssh_cidrs is set (break-glass). Reach the droplet over
# Tailscale, which only needs outbound traffic. Outbound: open (downloads models, updates).
# The scan flags outgoing traffic to any address. This box needs it: Tailscale, package
# downloads and model downloads. The owner approved this one exception on 2026-12-19
# (scripts/security/scan.sh allows it in this file only). Inbound traffic stays closed.
#trivy:ignore:DIG-0003
resource "digitalocean_firewall" "gpu" {
  name        = "${var.name}-${random_id.run.hex}-fw"
  droplet_ids = digitalocean_droplet.gpu[*].id

  dynamic "inbound_rule" {
    for_each = length(var.allowed_ssh_cidrs) > 0 ? [1] : []
    content {
      protocol         = "tcp"
      port_range       = "22"
      source_addresses = var.allowed_ssh_cidrs
    }
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

# On `terraform destroy` (and when the machines are replaced), removes the machines' node objects
# from the cluster once the droplets are gone, so no NotReady nodes stay behind. The droplets depend
# on this resource, which makes Terraform destroy them first and run this afterwards. Removing a
# node while its machine still ran would only make the machine register again. Only GPU-labelled
# nodes are touched (remove-nodes.sh). It never fails the destroy: if kubectl cannot reach the
# cluster it prints the command to run by hand. It does nothing on apply.
resource "terraform_data" "node_cleanup" {
  triggers_replace = local.names
  input            = local.names

  provisioner "local-exec" {
    when    = destroy
    command = "bash ${path.module}/remove-nodes.sh ${join(" ", self.input)}"
  }
}

# Makes `terraform apply` wait and show progress until every node is in the cluster, Ready, with
# its GPU. It fails after 30 minutes if not. Only with a join token. Needs kubectl on this machine.
# If it fails, run apply again: only this step repeats, the droplets are not touched.
resource "terraform_data" "wait_for_nodes" {
  count            = var.rke2_join_token != "" ? 1 : 0
  triggers_replace = digitalocean_droplet.gpu[*].id

  provisioner "local-exec" {
    command = "bash ${path.module}/wait-for-nodes.sh ${join(" ", local.names)}"
  }
}
