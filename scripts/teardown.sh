#!/bin/bash
set -euo pipefail

VCLUSTER_NAME="${1:-kf-minimal}"
NAMESPACE="vcluster-${VCLUSTER_NAME}"

echo "=== Teardown ==="

read -p "This will delete vcluster '${VCLUSTER_NAME}' and optionally RKE2. Continue? [y/N] " confirm
if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
  echo "Aborted."
  exit 0
fi

# Disconnect if connected
vcluster disconnect 2>/dev/null || true

# Delete vcluster
echo "Deleting vcluster '${VCLUSTER_NAME}'..."
vcluster delete "${VCLUSTER_NAME}" -n "${NAMESPACE}" 2>/dev/null || true

# Delete namespace
kubectl delete namespace "${NAMESPACE}" --ignore-not-found

echo "vcluster cleaned up."

read -p "Also uninstall RKE2? [y/N] " confirm_rke2
if [[ "$confirm_rke2" == "y" || "$confirm_rke2" == "Y" ]]; then
  echo "Uninstalling RKE2..."
  sudo /usr/local/bin/rke2-uninstall.sh 2>/dev/null || \
  sudo /usr/bin/rke2-uninstall.sh 2>/dev/null || \
  echo "RKE2 uninstall script not found. Manual cleanup may be needed."
fi

echo "=== Teardown complete ==="
