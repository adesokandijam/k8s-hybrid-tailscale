#!/usr/bin/env bash
# Joins a GPU machine to the cluster as a worker. Run as root. Safe to run again. Nothing here
# changes the server.
#
# By hand:   sudo NODE_NAME=gpu-a1b2-1 ./join-gpu-worker.sh   (asks for the token, hidden)
# By Terraform: the droplet's first-boot script installs this file and a systemd service runs it
#   with AUTO_REBOOT=1 and RKE2_TOKEN_FILE set, so it needs no one at the keyboard.
#
# GPU_DRIVER picks who installs the NVIDIA driver and container toolkit:
#   operator  (default) the GPU Operator rolls them out from Git (kubernetes/infrastructure/
#             gpu-operator), the same version on every GPU node. This script installs neither
#             and does not reboot. Needs the Operator's driver and toolkit switched on in Git
#             (they are); without that a node gets no driver and no GPUs.
#   host      this script installs a pinned driver and the toolkit on the machine, then reboots
#             once. Only for a cluster whose Operator has its driver off.
#
# Needs: the machine is on the tailnet, and the tailnet policy lets tag:gpu reach the server
# (docs/runbooks/gpu-worker.md).
set -euo pipefail

SERVER=${RKE2_SERVER:?Set control-plane Tailscale IPv4}
RKE2_VERSION=v1.36.6+rke2r1      # must match the server (bootstrap/up.sh)
# The node name must be unique in the cluster and on the tailnet. A destroyed machine's name
# cannot be reused: the server remembers the old node's password. Terraform adds a random part.
NODE_NAME=${NODE_NAME:-$(hostname)}
DONE=/var/lib/gpu-worker-joined
GPU_DRIVER=${GPU_DRIVER:-operator}
case "$GPU_DRIVER" in host|operator) ;; *) echo "error: GPU_DRIVER must be host or operator" >&2; exit 1;; esac

[ "$(id -u)" -eq 0 ] || { echo "error: run as root (sudo)" >&2; exit 1; }
[ -f /etc/os-release ] && . /etc/os-release
[ "${ID:-}" = ubuntu ] || { echo "error: written for Ubuntu" >&2; exit 1; }
[ ! -e "$DONE" ] || { echo "Already joined as $NODE_NAME."; exit 0; }
echo "$NODE_NAME" | grep -qE '^[a-z0-9]([-a-z0-9]*[a-z0-9])?$' ||
  { echo "error: node name must be lowercase letters, digits and dashes" >&2; exit 1; }

# 1. Tailscale is up, and the server is reachable over it (wait: it may still be starting).
command -v tailscale >/dev/null || { echo "error: Tailscale is not installed" >&2; exit 1; }
for _ in $(seq 60); do
  NODE_IP=$(tailscale ip -4 2>/dev/null | head -n1 || true)
  [ -n "$NODE_IP" ] &&
    timeout 5 bash -c "exec 3<>/dev/tcp/$SERVER/9345" 2>/dev/null &&
    timeout 5 bash -c "exec 3<>/dev/tcp/$SERVER/6443" 2>/dev/null && break
  NODE_IP=""
  sleep 10
done
[ -n "$NODE_IP" ] ||
  { echo "error: no tailnet address or cannot reach $SERVER:9345 and :6443. Check the tailnet policy for tag:gpu." >&2; exit 1; }
echo "Tailscale address $NODE_IP; server reachable."

# 2 and 3. NVIDIA driver and container toolkit.
if [ "$GPU_DRIVER" = operator ]; then
  echo "GPU_DRIVER=operator: the GPU Operator installs the driver and toolkit after the node joins."
else
  # 2. NVIDIA driver, one pinned branch for every machine, installed on the machine (not by the
  #    GPU Operator). Installed once: a new driver needs a reboot, and if it still does not work
  #    after that, stop with an error rather than reinstalling and rebooting for ever.
  DRIVER_BRANCH=${DRIVER_BRANCH:-595}
  if ! nvidia-smi >/dev/null 2>&1; then
    if [ -e /var/lib/gpu-driver-installed ]; then
      echo "error: the NVIDIA driver was installed but nvidia-smi still fails. Look at: nvidia-smi; dmesg | grep -i nvidia" >&2
      exit 1
    fi
    echo "Installing the NVIDIA driver $DRIVER_BRANCH..."
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y
    apt-get install -y "nvidia-headless-no-dkms-${DRIVER_BRANCH}-server-open" \
      "nvidia-utils-${DRIVER_BRANCH}-server" "linux-modules-nvidia-${DRIVER_BRANCH}-server-open-generic"
    touch /var/lib/gpu-driver-installed
    if [ "${AUTO_REBOOT:-0}" = 1 ]; then
      echo "Driver installed. Rebooting; this runs again after the reboot."
      systemctl reboot
      exit 0
    fi
    echo "Driver installed. Reboot, then run this script again:  sudo reboot" >&2
    exit 0
  fi
  nvidia-smi -L

  # 3. NVIDIA container toolkit. RKE2 finds nvidia-container-runtime when it starts and sets up
  #    containerd with it (the GPU Operator's toolkit is switched off in Git).
  if ! command -v nvidia-container-runtime >/dev/null; then
    echo "Installing the NVIDIA container toolkit..."
    export DEBIAN_FRONTEND=noninteractive
    install -d -m 0755 /usr/share/keyrings
    curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey |
      gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
    curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list |
      sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' \
        > /etc/apt/sources.list.d/nvidia-container-toolkit.list
    apt-get update -y
    apt-get install -y nvidia-container-toolkit
  fi
fi

# 4. The join token: an agent token (it joins workers only, never servers). From a file, from
#    the environment, or typed at a hidden prompt. Never printed.
token_file=${RKE2_TOKEN_FILE:-}
if [ -n "$token_file" ] && [ -f "$token_file" ]; then
  RKE2_TOKEN=$(cat "$token_file")
fi
if [ -z "${RKE2_TOKEN:-}" ]; then
  read -rsp "RKE2 agent token (from the server, input hidden): " RKE2_TOKEN
  echo
fi
[ -n "$RKE2_TOKEN" ] || { echo "error: no token" >&2; exit 1; }

# 5. RKE2 agent config, readable by root only. The taint keeps every app that does not ask for
#    a GPU off this machine, which is often switched off.
hostnamectl set-hostname "$NODE_NAME"
install -d -m 755 /etc/rancher/rke2
umask 077
cat > /etc/rancher/rke2/config.yaml <<EOF
server: https://$SERVER:9345
token: $RKE2_TOKEN
node-name: $NODE_NAME
node-ip: $NODE_IP
node-label:
  - node-pool=gpu
node-taint:
  - nvidia.com/gpu=true:NoSchedule
EOF
unset RKE2_TOKEN
[ -z "$token_file" ] || [ ! -f "$token_file" ] || shred -u "$token_file"

# 6. Install and start the RKE2 agent, the same version as the server.
if ! PATH="$PATH:/usr/local/bin" rke2 --version 2>/dev/null | grep -qF "$RKE2_VERSION"; then
  curl -sfL https://get.rke2.io -o /tmp/rke2-install.sh
  INSTALL_RKE2_VERSION="$RKE2_VERSION" INSTALL_RKE2_TYPE=agent sh /tmp/rke2-install.sh
fi
systemctl enable --now rke2-agent.service
touch "$DONE"
echo "Started. On your Mac:  kubectl get nodes -w   (look for $NODE_NAME Ready)"
