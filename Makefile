SHELL := /bin/bash
.DEFAULT_GOAL := help
TF_DIR := infra/terraform/digitalocean-gpu
GPU_CHART := kubernetes/infrastructure/gpu-operator
VLLM_CHART := kubernetes/apps/vllm-test
KUBE_CONTEXT ?= ai-platform
export KUBE_CONTEXT
K := kubectl --context "$(KUBE_CONTEXT)"
H := helm --kube-context "$(KUBE_CONTEXT)"
.PHONY: help setup init fmt validate plan apply destroy gpu-operator vllm vllm-stop status logs port-forward drain
help:
	@printf '%s\n' 'setup          Create local tfvars (edit before planning)' 'init           Initialize Terraform' 'fmt            Format Terraform' 'validate       Check Terraform and render Helm charts' 'plan           Review infrastructure changes' 'apply          Apply saved plan (billable)' 'gpu-operator   Install GPU Operator using Helm' 'vllm           Deploy vLLM (one replica)' 'vllm-stop      Scale vLLM to zero' 'status         Inspect GPU nodes and pods' 'logs           Follow vLLM logs' 'port-forward   Local vLLM API on port 8000' 'drain          Drain a named GPU node (NODE=...)' 'destroy        Destroy cloud infrastructure (interactive)'
setup:
	@test -f $(TF_DIR)/terraform.tfvars || cp $(TF_DIR)/terraform.tfvars.example $(TF_DIR)/terraform.tfvars
init:
	terraform -chdir=$(TF_DIR) init
fmt:
	terraform -chdir=$(TF_DIR) fmt -recursive
validate: init
	terraform -chdir=$(TF_DIR) validate
	helm dependency build $(GPU_CHART)
	helm dependency build $(VLLM_CHART)
	helm template gpu-operator $(GPU_CHART) --namespace gpu-operator >/dev/null
	helm template vllm-test $(VLLM_CHART) --namespace gpu-test >/dev/null
plan: init
	terraform -chdir=$(TF_DIR) plan -out=plan.tfplan
apply:
	@read -r -p "Apply saved plan and incur cloud charges? Type yes: " answer; [[ "$$answer" == yes ]]
	terraform -chdir=$(TF_DIR) apply plan.tfplan
gpu-operator:
	helm dependency build $(GPU_CHART)
	$(K) create namespace gpu-operator --dry-run=client -o yaml | $(K) apply -f -
	$(K) label namespace gpu-operator pod-security.kubernetes.io/enforce=privileged --overwrite
	$(H) upgrade --install gpu-operator $(GPU_CHART) -n gpu-operator
vllm:
	helm dependency build $(VLLM_CHART)
	$(H) upgrade --install vllm-test $(VLLM_CHART) -n gpu-test --create-namespace --set gpu-workload.replicas=1
vllm-stop:
	$(H) upgrade vllm-test $(VLLM_CHART) -n gpu-test --reuse-values --set gpu-workload.replicas=0
status:
	$(K) get nodes -l node-pool=gpu -o wide
	$(K) get pods -n gpu-operator -o wide
	$(K) get pods -n gpu-test -o wide
logs:
	$(K) -n gpu-test logs deployment/vllm-test -f
port-forward:
	$(K) -n gpu-test port-forward svc/vllm-test 8000:80
drain:
	@test -n "$(NODE)" || { echo "Usage: make drain NODE=<gpu-node>"; exit 1; }
	@test "$$($(K) get node "$(NODE)" -o 'jsonpath={.metadata.labels.node-pool}')" = gpu
	$(K) drain "$(NODE)" --ignore-daemonsets --delete-emptydir-data
destroy:
	terraform -chdir=$(TF_DIR) destroy
