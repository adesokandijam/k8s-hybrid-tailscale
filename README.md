# Hybrid Kubernetes GPU workers over Tailscale

Blog companion for extending an existing RKE2 cluster with DigitalOcean GPU workers. Reference implementation; validate before deploying. GPU droplets incur hourly charges.

## Prerequisites

An existing RKE2/Cilium cluster, Tailscale connectivity, Terraform >= 1.9, Helm, kubectl and GNU Make. Configure tailnet access between cluster nodes and the control plane. Set the correct Kubernetes context (default: ai-platform).

## Quick start

```bash
make setup
# Edit infra/terraform/digitalocean-gpu/terraform.tfvars
# Supply DIGITALOCEAN_TOKEN, TF_VAR_tailscale_auth_key and TF_VAR_rke2_join_token securely.
export KUBE_CONTEXT=your-context
make validate
make gpu-operator
make plan
make apply
make status
make vllm
make port-forward
```

The vLLM example serves a 32B model and requires an 80 GB GPU and adequate RAM/disk. Use either Helm via Make or Argo CD, not both for the same releases. Operator-managed driver provisioning has not been tested end-to-end. Review the pinned versions and example RKE2 settings before deploying.

## Commands

Run `make help` for the full command list. Use `make logs` to follow inference logs. Use `make vllm-stop` before draining GPU nodes with `make drain NODE=<gpu-node>` (repeat for each worker; ephemeral data is deleted), then `make destroy` to stop cloud billing. Confirm deletion in DigitalOcean.

Use short-lived tagged keys and a dedicated agent token. Never commit state or plans; cloud user data retains secrets. Protect local state and revoke bootstrap credentials after use.
