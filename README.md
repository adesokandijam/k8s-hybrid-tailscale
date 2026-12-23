# Hybrid Kubernetes GPU workers over Tailscale

Blog companion for extending an existing RKE2 cluster with DigitalOcean GPU workers. Reference implementation; validate before deploying. GPU droplets incur hourly charges.

Configure the Terraform example in `infra/terraform/digitalocean-gpu`, supply DIGITALOCEAN_TOKEN, TF_VAR_tailscale_auth_key and TF_VAR_rke2_join_token via environment, and set KUBE_CONTEXT to your cluster. Use short-lived tagged keys and a dedicated agent token. Never commit state or plans; cloud user data retains secrets. Review costs before apply; drain workers before destroy.
