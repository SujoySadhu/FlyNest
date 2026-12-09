#!/usr/bin/env bash
# Prepare a FlyNest cluster: k3s, then Argo CD Core. The same script runs in DEV and PROD.
# Usage (as root):  bootstrap.sh <dev|prod>
# Safe to run again: each step checks what is already there and only changes what is missing.
set -euo pipefail

ENVIRONMENT="${1:?usage: bootstrap.sh <dev|prod>}"
K3S_VERSION="v1.34.13+k3s1"   # pinned: DEV and PROD always run the same Kubernetes (ADR-0002)
ARGOCD_VERSION="v3.4.16"      # pinned Argo CD Core release (ADR-0006)
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

log() { echo "=== $*"; }

case "$ENVIRONMENT" in
  dev | prod) ;;
  *) echo "Environment must be dev or prod" >&2; exit 1 ;;
esac
[ "$(id -u)" -eq 0 ] || { echo "Run as root (sudo)" >&2; exit 1; }

# 1. k3s at the pinned version. Skipped when that exact version is already installed.
installed=$(k3s --version 2>/dev/null | awk 'NR==1 {print $3}' || true)
if [ "$installed" = "$K3S_VERSION" ]; then
  log "k3s $K3S_VERSION already installed"
else
  log "Installing k3s $K3S_VERSION"
  curl -sfL https://get.k3s.io |
    INSTALL_K3S_VERSION="$K3S_VERSION" sh -s - server \
      --write-kubeconfig-mode 0600 \
      --node-label "flynest/environment=$ENVIRONMENT"
fi

# 2. Wait until Kubernetes answers and the node is Ready.
log "Waiting for the node to be Ready"
until kubectl get nodes >/dev/null 2>&1; do sleep 2; done
kubectl wait --for=condition=Ready node --all --timeout=180s

# 3. Argo CD Core (no UI or API server). "apply" only changes what differs, so a second run is safe.
log "Installing Argo CD Core $ARGOCD_VERSION"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/${ARGOCD_VERSION}/manifests/core-install.yaml"

log "Waiting for Argo CD to be ready"
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s
kubectl -n argocd rollout status deployment/argocd-repo-server --timeout=300s

# The root app-of-apps (Argo CD watching deploy/<environment> in Git) is added in T2.3.3,
# together with the repository credentials it needs.

log "Cluster ready ($ENVIRONMENT)"
kubectl get nodes -o wide
