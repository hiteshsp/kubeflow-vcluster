#!/bin/bash
set -euo pipefail

VCLUSTER_NAME="${1:-kf-minimal}"
NAMESPACE="vcluster-${VCLUSTER_NAME}"
KF_DIR="/tmp/kubeflow-manifests"

echo "=== Installing Minimal Kubeflow in vcluster '${VCLUSTER_NAME}' ==="

# Connect to vcluster
echo "Connecting to vcluster..."
vcluster connect "${VCLUSTER_NAME}" -n "${NAMESPACE}"

echo "Verifying vcluster connection..."
kubectl cluster-info

# Clone Kubeflow manifests
if [ ! -d "${KF_DIR}" ]; then
  echo "Cloning Kubeflow manifests..."
  git clone https://github.com/kubeflow/manifests.git "${KF_DIR}"
fi

cd "${KF_DIR}"
git fetch --all --tags
# Use latest stable release
git checkout v1.9-branch 2>/dev/null || git checkout v1.9.0 2>/dev/null || echo "Using default branch"

echo ""
echo "=== Installing Kubeflow components (minimal) ==="
echo "This will install: cert-manager, Istio, auth (Dex), Central Dashboard,"
echo "Notebooks, Pipelines, Profiles + KFAM"
echo ""

# Install in order — minimal set only
COMPONENTS=(
  "common/cert-manager/cert-manager/base"
  "common/cert-manager/kubeflow-issuer/base"
  "common/istio-1-22/istio-crds/base"
  "common/istio-1-22/istio-namespace/base"
  "common/istio-1-22/istio-install/overlays/minimal"
  "common/oidc-client/oidc-authservice/base"
  "common/dex/overlays/istio"
  "common/kubeflow-namespace/base"
  "common/kubeflow-roles/base"
  "common/istio-1-22/kubeflow-istio-resources/base"
  "apps/centraldashboard/overlays/istio"
  "apps/profiles/upstream/overlays/kubeflow"
  "apps/pipeline/upstream/env/cert-manager/platform-agnostic-multi-user"
  "apps/jupyter/notebook-controller/upstream/overlays/kubeflow"
  "apps/jupyter/jupyter-web-app/upstream/overlays/istio"
  "apps/volumes-web-app/upstream/overlays/istio"
  "common/user-namespace/base"
)

# Try each component with a few retries
for component in "${COMPONENTS[@]}"; do
  COMPONENT_PATH="${KF_DIR}/${component}"
  if [ ! -d "${COMPONENT_PATH}" ]; then
    echo "SKIP (not found): ${component}"
    continue
  fi

  echo ""
  echo "--- Installing: ${component} ---"
  for attempt in 1 2 3 4 5; do
    if kustomize build "${COMPONENT_PATH}" | kubectl apply -f - 2>&1; then
      echo "  ✓ ${component} applied"
      break
    else
      echo "  Retry ${attempt}/5 for ${component}..."
      sleep 10
    fi
  done
done

echo ""
echo "Waiting for pods to stabilize (this may take several minutes)..."
sleep 60

echo ""
echo "=== Kubeflow Pod Status ==="
kubectl get pods -n cert-manager 2>/dev/null || true
kubectl get pods -n istio-system 2>/dev/null || true
kubectl get pods -n auth 2>/dev/null || true
kubectl get pods -n kubeflow 2>/dev/null || true

echo ""
echo "=== Minimal Kubeflow installation complete ==="
echo ""
echo "To access the dashboard:"
echo "  kubectl port-forward svc/istio-ingressgateway -n istio-system 8080:80"
echo "  Then open: http://localhost:8080"
echo "  Default credentials: user@example.com / 12341234"
echo ""
echo "To disconnect from vcluster: vcluster disconnect"
