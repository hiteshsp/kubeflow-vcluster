#!/bin/bash
set -euo pipefail

VCLUSTER_NAME="${1:-kf-minimal}"
NAMESPACE="vcluster-${VCLUSTER_NAME}"
VALUES_FILE="$(dirname "$0")/../config/vcluster-values.yaml"

echo "=== Creating vcluster '${VCLUSTER_NAME}' in namespace '${NAMESPACE}' ==="

# Create namespace with PSA labels (RKE2 CIS hardening)
kubectl create namespace "${NAMESPACE}" --dry-run=client -o yaml | kubectl apply -f -

kubectl label namespace "${NAMESPACE}" \
  pod-security.kubernetes.io/enforce=privileged \
  pod-security.kubernetes.io/audit=privileged \
  pod-security.kubernetes.io/warn=privileged \
  --overwrite

echo "Namespace ${NAMESPACE} created with PSA: privileged"

# Create vcluster
vcluster create "${VCLUSTER_NAME}" \
  --namespace "${NAMESPACE}" \
  --connect=false \
  -f "${VALUES_FILE}"

echo "Waiting for vcluster to be ready..."
sleep 20

# Verify
vcluster list

echo ""
echo "=== vcluster '${VCLUSTER_NAME}' created ==="
echo "Connect with: vcluster connect ${VCLUSTER_NAME} -n ${NAMESPACE}"
