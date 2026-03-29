#!/bin/bash
set -euo pipefail

echo "=== Installing CLI tools ==="

# kubectl (if not already from RKE2 PATH)
if ! command -v kubectl &>/dev/null; then
  echo "Installing kubectl..."
  curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
  chmod +x kubectl
  sudo mv kubectl /usr/local/bin/
fi
echo "kubectl: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"

# Helm
if ! command -v helm &>/dev/null; then
  echo "Installing Helm..."
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
fi
echo "helm: $(helm version --short)"

# vcluster CLI
if ! command -v vcluster &>/dev/null; then
  echo "Installing vcluster CLI..."
  curl -L -o vcluster "https://github.com/loft-sh/vcluster/releases/latest/download/vcluster-linux-amd64"
  chmod +x vcluster
  sudo mv vcluster /usr/local/bin/
fi
echo "vcluster: $(vcluster --version)"

# kustomize
if ! command -v kustomize &>/dev/null; then
  echo "Installing kustomize..."
  curl -s "https://raw.githubusercontent.com/kubernetes-sigs/kustomize/master/hack/install_kustomize.sh" | bash
  sudo mv kustomize /usr/local/bin/
fi
echo "kustomize: $(kustomize version)"

echo "=== All tools installed ==="
