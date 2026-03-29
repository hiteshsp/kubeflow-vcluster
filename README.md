# Kubeflow on vCluster (RKE2)

A proven deployment of Kubeflow v1.9.1 inside a vCluster running on an RKE2 single-node cluster. This project demonstrates how to use vCluster for isolated, multi-version Kubeflow environments on bare-metal Kubernetes.

**Status:** Successfully deployed and verified on a local machine. Cluster has been torn down after validation.

---

## Table of Contents

- [Architecture](#architecture)
- [Components](#components)
- [Work Completed](#work-completed)
- [Issues Encountered and Fixes](#issues-encountered-and-fixes)
- [Access Instructions](#access-instructions)
- [Scripts Reference](#scripts-reference)
- [Quick Start](#quick-start)
- [Teardown](#teardown)
- [Multi-Version Management](#multi-version-management)
- [Server Deployment Architectures](#server-deployment-architectures)

---

## Architecture

### What Was Deployed (Local Machine PoC)

```
Local Machine (Ubuntu 22.04)
│
├── Kernel Tuning
│   └── fs.inotify.max_user_instances=1024
│   └── fs.inotify.max_user_watches=524288
│
└── RKE2 Host Cluster (v1.34.5+rke2r1, single-node)
    │
    ├── local-path-provisioner (default StorageClass)
    │
    └── Namespace: vcluster-kf-minimal (PSA: privileged)
        │
        └── vCluster "kf-minimal" (v0.33.1)
            │   Own API Server + etcd + Syncer
            │
            ├── cert-manager
            ├── Istio 1.22 (minimal profile)
            │   └── istio-ingressgateway (port-forward → localhost:8080)
            │
            ├── Auth Stack
            │   ├── Dex (OIDC Identity Provider)
            │   ├── oauth2-proxy (External Auth for Istio)
            │   ├── Istio AuthorizationPolicy (external auth delegation)
            │   └── Istio RequestAuthentication (JWT validation)
            │
            └── Kubeflow v1.9.1 (minimal)
                ├── Central Dashboard
                ├── Profiles + KFAM
                ├── Pipelines (Argo Workflows + ML Metadata)
                │   ├── ml-pipeline-api-server
                │   ├── ml-pipeline-scheduledworkflow
                │   ├── ml-pipeline-persistenceagent
                │   ├── MySQL (pipeline metadata)
                │   └── MinIO (artifact storage)
                ├── Jupyter Notebook Controller + Web App
                ├── Volumes Web App
                └── User Namespace: kubeflow-user-example-com
```

### Authentication Flow

```
Browser → localhost:8080
   │
   ▼
Istio Ingress Gateway
   │
   ▼
Istio AuthorizationPolicy (CUSTOM action)
   │ Delegates auth check to oauth2-proxy
   ▼
oauth2-proxy ──── Not authenticated? ────→ Redirect to Dex login
   │                                             │
   │ Authenticated (JWT cookie)                  │ User enters credentials
   │                                             │ user@example.com / 12341234
   ▼                                             │
AuthorizationPolicy (ALLOW)              Dex issues JWT token
   │ Requires header: kubeflow-userid            │
   ▼                                             ▼
Kubeflow Central Dashboard  ◄────────── Redirect back with cookie
```

---

## Components

| Component | Version | Role |
|---|---|---|
| RKE2 | v1.34.5+rke2r1 | CIS-hardened Kubernetes distribution |
| vCluster | v0.33.1 (OSS) | Virtual Kubernetes cluster for isolation |
| Kubeflow | v1.9.1 (v1.9-branch) | ML platform (minimal install) |
| Istio | 1.22 (minimal) | Service mesh, ingress gateway |
| Dex | (bundled with KF) | OIDC identity provider |
| oauth2-proxy | (bundled with KF) | External authentication proxy |
| cert-manager | (bundled with KF) | TLS certificate management |
| MinIO | RELEASE.2021-07-08T01-15-01Z | Pipeline artifact storage |
| local-path-provisioner | latest | StorageClass for bare-metal PVCs |

---

## Work Completed

### Phase 1: Infrastructure Setup

1. **Installed RKE2** single-node cluster with CIS hardening
   - Disabled default `rke2-ingress-nginx` (conflicts with Istio)
   - Set `max-pods=200` for Kubeflow's many components
   - Configured `write-kubeconfig-mode: 0644` for tooling access

2. **Installed CLI tools**: kubectl, Helm, vCluster CLI, kustomize

3. **Created vCluster** `kf-minimal` in namespace `vcluster-kf-minimal`
   - PSA labels set to `privileged` (required for Istio sidecars)
   - Configured storage sync (PVs, CSI drivers, StorageClasses from host)
   - Security context: non-root (UID 1000), drop all capabilities

4. **Installed local-path-provisioner** on host for PVC support on bare-metal

### Phase 2: Kubeflow Installation

5. **Cloned Kubeflow manifests** (v1.9-branch) and installed components in order:
   - cert-manager + kubeflow-issuer
   - Istio 1.22 CRDs, namespace, minimal install
   - OIDC auth service (Dex) + overlays
   - Kubeflow namespace, roles, Istio resources
   - Central Dashboard, Profiles, Pipelines, Notebooks, Volumes

6. **Applied component-by-component** with retry logic (CRD ordering issues)

### Phase 3: Issue Resolution

7. **Fixed MinIO ImagePullBackOff** — patched deployment image
8. **Fixed Pipeline UI ImagePullBackOff** — scaled to 0 (upstream image removed)
9. **Fixed inotify ulimit errors** — tuned kernel parameters
10. **Fixed 401 Unauthorized on dashboard** — wired oauth2-proxy as Istio external auth
11. **Fixed 403 Forbidden after auth** — corrected AuthorizationPolicy rules

### Phase 4: Auth Integration (Most Complex)

12. **Patched Istio mesh ConfigMap** to register oauth2-proxy as external auth provider:
    ```yaml
    extensionProviders:
    - name: oauth2-proxy
      envoyExtAuthz:
        service: oauth2-proxy.oauth2-proxy.svc.cluster.local
        port: 4180
        includeRequestHeadersInCheck: ["cookie", "authorization"]
        headersToUpstreamOnAllow: ["authorization", "cookie", "kubeflow-userid"]
        headersToDownstreamOnDeny: ["set-cookie"]
    ```

13. **Applied Istio CRDs** for external auth:
    - `AuthorizationPolicy` with `CUSTOM` action → delegates to oauth2-proxy
    - `RequestAuthentication` for JWT validation from Dex
    - `AuthorizationPolicy` ALLOW for `/oauth2/*` and `/dex/*` paths (login assets)
    - `AuthorizationPolicy` ALLOW for requests with `kubeflow-userid` header

14. **Deleted conflicting** `global-deny-all` AuthorizationPolicy that blocked all traffic

### Phase 5: Verification

15. **Verified all pods running** across cert-manager, istio-system, auth, kubeflow namespaces
16. **Verified full login flow**: browser → oauth2-proxy sign-in → Dex login → redirect to dashboard
17. **Verified Kubeflow dashboard** accessible and functional

### Phase 6: Teardown

18. **Disconnected and deleted vCluster** `kf-minimal`
19. **Uninstalled RKE2** completely (services, binaries, data, networking, iptables)
20. **Cleaned up** kubeconfig and temp manifests

---

## Issues Encountered and Fixes

### Issue 1: StorageClass Missing (PVCs Pending)

**Symptom:** MySQL, MinIO, and other PVCs stuck in `Pending` state.

**Root Cause:** RKE2 bare-metal has no default StorageClass. vCluster syncs StorageClasses from host, but host had none.

**Fix:** Installed `local-path-provisioner` on the host cluster:
```bash
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.30/deploy/local-path-storage.yaml
kubectl patch storageclass local-path -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'
```

---

### Issue 2: MinIO ImagePullBackOff

**Symptom:** `minio` pod in `ImagePullBackOff` — image `gcr.io/ml-pipeline/minio` not found.

**Root Cause:** Google deprecated the `gcr.io/ml-pipeline` container registry. The image was removed.

**Fix:** Patched MinIO deployment to use the official MinIO image:
```bash
kubectl set image deployment/minio minio=minio/minio:RELEASE.2021-07-08T01-15-01Z -n kubeflow
```

---

### Issue 3: Pipeline UI ImagePullBackOff

**Symptom:** `ml-pipeline-ui` pod in `ImagePullBackOff` — image `gcr.io/ml-pipeline/frontend:2.3.0` not found.

**Root Cause:** Same GCR deprecation. Upstream issue: [kubeflow/pipelines#11600](https://github.com/kubeflow/pipelines/issues/11600).

**Fix:** Scaled to 0 replicas (non-critical for PoC, UI features still available via Central Dashboard):
```bash
kubectl scale deployment ml-pipeline-ui -n kubeflow --replicas=0
```

---

### Issue 4: ml-pipeline-api-server CrashLoopBackOff (inotify)

**Symptom:** `ml-pipeline-api-server` crashing with `too many open files` error.

**Root Cause:** Default Linux inotify limits too low for vCluster + Kubeflow's combined watch count.

**Fix:** Increased kernel parameters:
```bash
sudo tee /etc/sysctl.d/99-kubeflow.conf << 'EOF'
fs.inotify.max_user_instances=1024
fs.inotify.max_user_watches=524288
EOF
sudo sysctl --system
```

---

### Issue 5: 401 Unauthorized on Kubeflow Dashboard

**Symptom:** Accessing `http://localhost:8080` returned `{"log":"No user detected.","status":401}`.

**Root Cause:** Kubeflow expected authentication headers (`kubeflow-userid`) but Istio was not configured to delegate auth to oauth2-proxy. The default oidc-authservice was installed but oauth2-proxy was not wired as Istio's external auth provider.

**Fix (multi-step):**

**Step 5a:** Patched Istio mesh ConfigMap to register oauth2-proxy:
```bash
kubectl apply -f common/oauth2-proxy/components/istio-external-auth-patches/patches/cm.enable-oauth2-proxy.yaml
kubectl rollout restart deployment istiod -n istio-system
```

**Step 5b:** Applied AuthorizationPolicy with CUSTOM action:
```bash
kubectl apply -f common/oauth2-proxy/components/istio-external-auth/
```

This created:
- `AuthorizationPolicy` (CUSTOM) in `istio-system` — delegates to oauth2-proxy
- `RequestAuthentication` in `istio-system` — validates Dex JWTs

---

### Issue 6: 403 Forbidden After Auth Wiring

**Symptom:** After applying oauth2-proxy auth, all requests got 403 Forbidden including the login page.

**Root Cause:** A `global-deny-all` AuthorizationPolicy existed that denied all requests by default. The ALLOW policies for auth paths were missing.

**Fix (multi-step):**

**Step 6a:** Deleted the overly restrictive deny-all policy:
```bash
kubectl delete authorizationpolicy global-deny-all -n istio-system
```

**Step 6b:** Added ALLOW policies for auth paths:
```yaml
# Allow oauth2-proxy and Dex endpoints without auth
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: allow-oauth2-and-dex
  namespace: istio-system
spec:
  selector:
    matchLabels:
      istio: ingressgateway
  action: ALLOW
  rules:
    - to:
        - operation:
            paths: ["/oauth2/*", "/dex/*"]
```

**Step 6c:** Added ALLOW policy for authenticated requests:
```yaml
# Allow requests that have been authenticated (have kubeflow-userid header)
apiVersion: security.istio.io/v1
kind: AuthorizationPolicy
metadata:
  name: allow-authenticated
  namespace: istio-system
spec:
  selector:
    matchLabels:
      istio: ingressgateway
  action: ALLOW
  rules:
    - when:
        - key: request.headers[kubeflow-userid]
          notValues: [""]
```

---

### Issue 7: PSA (Pod Security Admission) Blocking Pods

**Symptom:** Pods failing to schedule in vCluster namespace on RKE2.

**Root Cause:** RKE2 enforces Pod Security Admission by default. Istio sidecars require privileged access.

**Fix:** Labeled the vCluster namespace with privileged PSA:
```bash
kubectl label namespace vcluster-kf-minimal \
  pod-security.kubernetes.io/enforce=privileged \
  pod-security.kubernetes.io/audit=privileged \
  pod-security.kubernetes.io/warn=privileged
```

---

### Issue 8: CRD Ordering During Kustomize Apply

**Symptom:** First `kustomize build | kubectl apply` fails for several components due to missing CRDs.

**Root Cause:** CRDs and resources referencing them are applied simultaneously. The CRD may not be registered by the time the CR is applied.

**Fix:** Retry loop (up to 5 attempts with 10s delay) in `install-kubeflow.sh`. Components succeed on 2nd or 3rd attempt after CRDs propagate.

---

## Access Instructions

```bash
# 1. Connect to vCluster
vcluster connect kf-minimal -n vcluster-kf-minimal

# 2. Port-forward Istio gateway (in separate terminal)
kubectl port-forward svc/istio-ingressgateway -n istio-system 8080:80

# 3. Open browser
#    URL:         http://localhost:8080
#    Credentials: user@example.com / 12341234

# 4. When done, disconnect
vcluster disconnect
```

---

## Scripts Reference

| Script | Purpose |
|---|---|
| `scripts/install-rke2.sh` | Install RKE2, configure kubeconfig, wait for node Ready |
| `scripts/install-tools.sh` | Install kubectl, Helm, vCluster CLI, kustomize |
| `scripts/create-vcluster.sh` | Create vCluster with PSA labels and RKE2-tuned values |
| `scripts/install-kubeflow.sh` | Clone manifests, install 17 Kubeflow components with retries |
| `scripts/teardown.sh` | Delete vCluster, namespace, optionally uninstall RKE2 |

| Config | Purpose |
|---|---|
| `config/rke2-config.yaml` | RKE2 server config (disable ingress, max-pods, TLS SAN) |
| `config/vcluster-values.yaml` | vCluster Helm values (storage sync, security context, resources) |

---

## Quick Start

```bash
# 1. Install RKE2
sudo bash scripts/install-rke2.sh

# 2. Install CLI tools
bash scripts/install-tools.sh

# 3. Set kernel parameters (required for Kubeflow)
sudo tee /etc/sysctl.d/99-kubeflow.conf << 'EOF'
fs.inotify.max_user_instances=1024
fs.inotify.max_user_watches=524288
EOF
sudo sysctl --system

# 4. Install local-path-provisioner (bare-metal StorageClass)
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.30/deploy/local-path-storage.yaml
kubectl patch storageclass local-path -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'

# 5. Create vCluster
bash scripts/create-vcluster.sh

# 6. Install Kubeflow
bash scripts/install-kubeflow.sh

# 7. Post-install fixes (run while connected to vCluster)
kubectl set image deployment/minio minio=minio/minio:RELEASE.2021-07-08T01-15-01Z -n kubeflow
kubectl scale deployment ml-pipeline-ui -n kubeflow --replicas=0

# 8. Wire oauth2-proxy auth (from kubeflow-manifests dir)
cd /tmp/kubeflow-manifests
kubectl apply -f common/oauth2-proxy/components/istio-external-auth-patches/patches/cm.enable-oauth2-proxy.yaml
kubectl rollout restart deployment istiod -n istio-system
kubectl apply -f common/oauth2-proxy/components/istio-external-auth/

# 9. Access
kubectl port-forward svc/istio-ingressgateway -n istio-system 8080:80
# Open http://localhost:8080 → user@example.com / 12341234
```

---

## Teardown

```bash
# Option 1: Use the teardown script
bash scripts/teardown.sh

# Option 2: Manual
vcluster disconnect
vcluster delete kf-minimal --namespace vcluster-kf-minimal
kubectl delete namespace vcluster-kf-minimal --ignore-not-found
sudo /usr/local/bin/rke2-uninstall.sh
rm -f ~/.kube/config
```

---

## Multi-Version Management

vCluster enables running completely isolated Kubeflow versions side-by-side:

```bash
# Create a second vCluster for Kubeflow 1.11
bash scripts/create-vcluster.sh kf-v1-11
bash scripts/install-kubeflow.sh kf-v1-11   # modify script for v1.11 branch

# Switch between environments
vcluster connect kf-minimal -n vcluster-kf-minimal     # v1.9.1
vcluster disconnect
vcluster connect kf-v1-11 -n vcluster-kf-v1-11         # v1.11

# Pause idle environments to save resources
vcluster pause kf-minimal -n vcluster-kf-minimal
vcluster resume kf-minimal -n vcluster-kf-minimal
```

Each vCluster has:
- Own Kubernetes API server and etcd
- Own CRDs (no version conflicts)
- Own RBAC and auth stack
- Own Istio mesh
- Shared host storage and node resources

---

## Server Deployment Architectures

Two architecture patterns for production server deployment with GPUs:

### Pattern A: Full Isolation (One Kubeflow per vCluster)

Best when teams need **different Kubeflow versions**.

```
Host Cluster (RKE2, multi-node, Longhorn storage)
├── Shared: Ingress Controller, cert-manager, Monitoring, NVIDIA Device Plugin
│
├── vCluster "kf-v1-9" (namespace: vcluster-kf-v1-9)
│   └── Full Kubeflow v1.9.1 + Istio + Auth
│       Resource: ~8-10 GB RAM per instance
│
├── vCluster "kf-v1-11" (namespace: vcluster-kf-v1-11)
│   └── Full Kubeflow v1.11 + Istio + Auth
│       Resource: ~8-10 GB RAM per instance
│
└── Shared GPU Node Pool
    └── vCluster pods synced to host → scheduled on any GPU node
```

**Pros:** Complete version independence, zero interference between environments
**Cons:** Higher resource overhead (~8-10GB per Kubeflow instance)

### Pattern B: Shared Kubeflow + Tenant vClusters (Hybrid)

Best when all teams use the **same Kubeflow version** and you want **maximum GPU efficiency**.

```
Host Cluster (RKE2, multi-node, Longhorn storage)
├── Kubeflow (single install on host cluster)
│   ├── Central Dashboard, Pipelines Controller, Profiles
│   └── GPU scheduler sees ALL nodes across ALL tenants
│
├── Profile: team-alice → vCluster "team-alice-vc"
│   └── Tenant workloads: notebooks, training jobs, custom CRDs
│       Pods synced to host → land on shared GPU pool
│
├── Profile: team-bob → vCluster "team-bob-vc"
│   └── Tenant workloads: notebooks, training jobs, custom CRDs
│       Pods synced to host → land on shared GPU pool
│
└── Shared GPU Node Pool (optimal scheduling across all tenants)
```

**Pros:** One Kubeflow control plane (~8GB total), optimal GPU utilization, lower overhead per tenant (~500MB)
**Cons:** All tenants share same Kubeflow version

Both patterns work with **vCluster OSS (free)**.

See `architecture.html` for an interactive visual diagram of Pattern A.

---

## Resource Requirements

| Setup | RAM | CPU | Notes |
|---|---|---|---|
| Local PoC (single vCluster) | 16 GB min | 8 cores min | What we deployed |
| Server: Pattern A (2 vClusters) | 32 GB min | 16 cores min | ~10GB per Kubeflow instance |
| Server: Pattern B (shared KF + 2 tenants) | 16 GB min | 8 cores min | ~500MB per tenant vCluster |
| Server: Pattern A with GPUs | 64 GB rec | 32 cores rec | + NVIDIA device plugin |

---

## Key Learnings

1. **vCluster OSS is production-viable** for Kubeflow isolation — no Pro license needed for core functionality
2. **Istio auth wiring is the hardest part** — oauth2-proxy must be registered as an Istio extension provider, and AuthorizationPolicies must be carefully ordered
3. **Kubeflow v1.9.1 has deprecated image references** — MinIO and Pipeline UI images need manual patches
4. **RKE2 CIS hardening requires PSA labels** — vCluster namespaces must be labeled `privileged`
5. **inotify limits must be tuned** — vCluster + Kubeflow together exceed default Linux watch limits
6. **CRD ordering matters** — retry loops are essential when applying Kubeflow manifests
