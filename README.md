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

The vLLM example serves a small 0.5B model. A 32B model that fills an 80 GB GPU is in `kubernetes/apps/vllm-test/values-32b.yaml` (see the comment in that file); it needs adequate RAM and disk. Use either Helm via Make or Argo CD, not both for the same releases. Review the pinned versions and example RKE2 settings before deploying.

## Driver: the first-boot script, not the GPU Operator

By default (`gpu_driver = "host"`) each droplet installs the NVIDIA driver and container toolkit itself and reboots once, and the GPU Operator provides the device plugin and discovery (its driver and toolkit are off). This is the tested path.

Letting the GPU Operator install the driver (`gpu_driver = "operator"`) does not work on RKE2 yet. It was tried: the driver built and loaded, but the operator's validator failed with `runc create failed: expected cgroupsPath to be of format "slice:prefix:name" for systemd cgroups`, because the `nvidia` runtime that the toolkit wrote had no `SystemdCgroup = true`. No GPU was advertised. Do not use it, and do not switch on the Operator's driver or toolkit, until that is fixed and tested on one node.

## Commands

Run `make help` for the full command list. Use `make logs` to follow inference logs. Use `make vllm-stop` before draining GPU nodes with `make drain NODE=<gpu-node>` (repeat for each worker; ephemeral data is deleted), then `make destroy` to stop cloud billing. Confirm deletion in DigitalOcean.

Use short-lived tagged keys and a dedicated agent token. Never commit state or plans; cloud user data retains secrets. Protect local state and revoke bootstrap credentials after use.
