#!/bin/bash
set -euo pipefail

echo "=== Installing RKE2 Server ==="

# Copy RKE2 config
sudo mkdir -p /etc/rancher/rke2
sudo cp "$(dirname "$0")/../config/rke2-config.yaml" /etc/rancher/rke2/config.yaml

# Install RKE2
curl -sfL https://get.rke2.io | sudo sh -

# Enable and start RKE2
sudo systemctl enable rke2-server.service
sudo systemctl start rke2-server.service

echo "Waiting for RKE2 to be ready..."
sleep 30

# Setup kubeconfig for current user
mkdir -p ~/.kube
sudo cp /etc/rancher/rke2/rke2.yaml ~/.kube/config
sudo chown "$(id -u):$(id -g)" ~/.kube/config
chmod 600 ~/.kube/config

# Add RKE2 bins to PATH
export PATH="$PATH:/var/lib/rancher/rke2/bin"
if ! grep -q 'rke2/bin' ~/.bashrc; then
  echo 'export PATH="$PATH:/var/lib/rancher/rke2/bin"' >> ~/.bashrc
fi

echo "Waiting for node to be Ready..."
until kubectl get nodes | grep -q " Ready"; do
  echo "  Node not ready yet, waiting..."
  sleep 10
done

echo "=== RKE2 installed and running ==="
kubectl get nodes
