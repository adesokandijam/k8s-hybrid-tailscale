#!/usr/bin/env bash
# Called by Terraform after the droplets exist, so `terraform apply` shows what is happening and
# fails if a machine does not join. Reads only: it asks the cluster about each node.
#
#   ./wait-for-nodes.sh gpu-a1b2-1 gpu-a1b2-2
#
# Needs kubectl on this machine with access to the cluster (context ai-platform).
set -uo pipefail

CTX=${KUBE_CONTEXT:-ai-platform}
TIMEOUT=${WAIT_TIMEOUT_SECONDS:-1800}   # driver install, reboot and join take about 10 minutes
[ "$#" -gt 0 ] || { echo "usage: $0 <node name>..." >&2; exit 2; }

k() { kubectl --context "$CTX" "$@"; }
k version --request-timeout=10s >/dev/null 2>&1 ||
  { echo "error: cannot reach the cluster with kubectl context $CTX (is Tailscale on?)" >&2; exit 1; }

start=$(date +%s)
nodes=("$@")
last=()   # indexed arrays only: macOS ships bash 3.2
while true; do
  pending=0
  for i in "${!nodes[@]}"; do
    n=${nodes[$i]}
    ready=$(k get node "$n" -o 'jsonpath={.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)
    gpu=$(k get node "$n" -o 'jsonpath={.status.allocatable.nvidia\.com/gpu}' 2>/dev/null || true)
    if [ -z "$ready" ]; then
      now="not in the cluster yet (installing the driver, rebooting, joining)"
    elif [ "$ready" != "True" ]; then
      now="joined, not Ready yet"
    elif [ -z "$gpu" ] || [ "$gpu" = "0" ]; then
      now="Ready, waiting for the GPU Operator to advertise the GPU"
    else
      now="Ready with $gpu GPU"
    fi
    case "$now" in "Ready with"*) ;; *) pending=1 ;; esac
    if [ "${last[$i]:-}" != "$now" ]; then
      printf '%s  %s: %s\n' "$(date +%H:%M:%S)" "$n" "$now"
      last[$i]=$now
    fi
  done
  [ "$pending" -eq 0 ] && { echo "All nodes are Ready with their GPU."; exit 0; }
  if [ $(( $(date +%s) - start )) -ge "$TIMEOUT" ]; then
    echo "error: not all nodes were ready after $((TIMEOUT / 60)) minutes." >&2
    echo "Look on a machine (break-glass SSH or Tailscale SSH):  journalctl -u gpu-worker-join --no-pager | tail -40" >&2
    exit 1
  fi
  sleep 15
done
