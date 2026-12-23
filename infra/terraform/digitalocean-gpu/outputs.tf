output "machines" {
  description = "Each machine: its name (tailnet and cluster), id and public address."
  value = [for d in digitalocean_droplet.gpu : {
    name = d.name
    id   = d.id
    ipv4 = d.ipv4_address
  }]
}

output "tailnet_names" {
  description = "Find these in your tailnet, then ssh root@<name> (Tailscale SSH). With a join token they also become cluster nodes of the same name."
  value       = local.names
}
