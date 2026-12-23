#!/usr/bin/env bash
# Called by Terraform after the droplets are destroyed, and usable by hand:
#
#   ./remove-nodes.sh gpu-a1b2-1 gpu-a1b2-2
#
# Deletes the Kubernetes node objects of machines that no longer exist, so they do not stay
# behind as NotReady. Only nodes labelled node-pool=gpu are touched, whatever name is given.
# Never fails the caller: if kubectl cannot reach the cluster it says so and the nodes can be
# removed later by hand.
set -uo pipefail

CTX=${KUBE_CONTEXT:-ai-platform}
[ "$#" -gt 0 ] || { echo "usage: $0 <node name>..." >&2; exit 2; }

k() { kubectl --context "$CTX" "$@"; }
if ! k version --request-timeout=10s >/dev/null 2>&1; then
  echo "warning: cannot reach the cluster (context $CTX). Remove the nodes later:  kubectl delete node $*" >&2
  exit 0
fi

for n in "$@"; do
  pool=$(k get node "$n" -o 'jsonpath={.metadata.labels.node-pool}' 2>/dev/null || true)
  if [ -z "$pool" ]; then
    echo "$n: not in the cluster, nothing to remove"
  elif [ "$pool" != "gpu" ]; then
    echo "warning: $n is not a GPU node (node-pool=$pool). Left alone." >&2
  else
    k delete node "$n" --wait=false && echo "$n: removed from the cluster"
  fi
done
exit 0
