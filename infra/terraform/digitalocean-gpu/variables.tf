# No defaults for what costs money or opens access: you choose each time.

variable "name" {
  description = "Prefix for machine names. Each machine is named <prefix>-<random>-<number>, on the tailnet and in the cluster, so two launches never collide."
  type        = string
  default     = "gpu"
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,20}$", var.name))
    error_message = "Lowercase letters, digits and dashes, starting with a letter."
  }
}

variable "node_count" {
  description = "How many one-GPU droplets to launch. Each bills per hour."
  type        = number
  default     = 1
  validation {
    condition     = var.node_count >= 1 && var.node_count <= 4 && floor(var.node_count) == var.node_count
    error_message = "Between 1 and 4."
  }
}

variable "rke2_join_token" {
  description = "RKE2 agent token (TF_VAR_rke2_join_token). Set it to join each machine to the cluster on first boot; leave empty to only join Tailscale. It is stored in local state and sent to the droplet as user data."
  type        = string
  sensitive   = true
  default     = ""
  validation {
    condition     = var.rke2_join_token == "" || can(regex("^[A-Za-z0-9:._-]+$", var.rke2_join_token))
    error_message = "That does not look like an RKE2 token."
  }
}

variable "region" {
  description = "Region slug that offers the GPU size, for example tor1 or nyc2."
  type        = string
}

variable "size" {
  description = "GPU droplet size slug (list them with: doctl compute size list). Billed per hour while it exists."
  type        = string
  validation {
    condition     = can(regex("^gpu-", var.size))
    error_message = "This stack launches GPU droplets only: the size must start with gpu-."
  }
}

variable "image" {
  description = "Image slug (list with: doctl compute image list-distribution, or the GPU base images). Pin it."
  type        = string
}

variable "ssh_public_key_path" {
  description = "Path to the public key (.pub) to log in with."
  type        = string
}

variable "allowed_ssh_cidrs" {
  description = "Break-glass: public addresses allowed to reach SSH. Empty (the default) means no public inbound at all: use Tailscale."
  type        = list(string)
  default     = []
  validation {
    condition     = !contains(var.allowed_ssh_cidrs, "0.0.0.0/0") && !contains(var.allowed_ssh_cidrs, "::/0")
    error_message = "Do not open SSH to the whole internet."
  }
}

variable "tailscale_auth_key" {
  description = "Tailscale auth key, passed as TF_VAR_tailscale_auth_key. Reusable keys work for repeated tests but anyone holding one can join the tailnet: use ephemeral, tagged, short expiry, and revoke it when done. It is stored in local state and sent to the droplet as user data."
  type        = string
  sensitive   = true
  validation {
    condition     = can(regex("^tskey-auth-[A-Za-z0-9-]+$", var.tailscale_auth_key))
    error_message = "Expected an auth key that starts with tskey-auth-."
  }
}

variable "tailscale_tags" {
  description = "Tags to advertise, such as [\"tag:gpu\"]. The key must be allowed to use them in your tailnet policy. Empty means none."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for t in var.tailscale_tags : can(regex("^tag:[a-z0-9-]+$", t))])
    error_message = "Each tag looks like tag:name."
  }
}

variable "gpu_driver" {
  description = "Who installs the NVIDIA driver: operator (the GPU Operator rolls it out from Git, the same on every node; the default) or host (the first-boot script installs it and reboots, for a cluster whose Operator driver is off)."
  type        = string
  default     = "operator"
  validation {
    condition     = contains(["host", "operator"], var.gpu_driver)
    error_message = "gpu_driver must be host or operator."
  }
}

variable "tailscale_ssh" {
  description = "Let Tailscale SSH handle SSH logins over the tailnet."
  type        = bool
  default     = true
}

variable "rke2_server" {
  type = string
  validation {
    condition = can(cidrhost("${var.rke2_server}/32", 0))
    error_message = "Provide an IPv4 address."
  }
}
