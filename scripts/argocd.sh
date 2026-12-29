#!/usr/bin/env bash
# Install the pinned Argo CD on mgmt, set up repo access, bootstrap the self-managing app (idempotent).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

CTX="k3d-mgmt"

if ! k3d cluster list mgmt >/dev/null 2>&1; then
  echo "cluster mgmt not found: run make create first" >&2
  exit 1
fi

load_env
require_repo_access   # before installing anything

if [ -d "$INFRA_ARGOCD_DIR" ]; then
  branch="$(git -C "$INFRA_ARGOCD_DIR" branch --show-current)"
  if [ "$branch" = master ]; then
    echo "updating infra-argocd"
    git -C "$INFRA_ARGOCD_DIR" pull --ff-only
  else
    echo "infra-argocd is on branch '$branch': using the current checkout as-is"
  fi
else
  echo "cloning infra-argocd"
  git clone "$INFRA_ARGOCD_REPO" "$INFRA_ARGOCD_DIR"
fi

if [ ! -f "$INFRA_ARGOCD_DIR/bootstrap/install/kustomization.yaml" ]; then
  branch="$(git -C "$INFRA_ARGOCD_DIR" branch --show-current 2>/dev/null || true)"
  echo "infra-argocd checkout has no bootstrap/install (on branch '$branch'): switch it to master" >&2
  exit 1
fi

echo "installing Argo CD"
kubectl --context "$CTX" create namespace argocd --dry-run=client -o yaml | kubectl --context "$CTX" apply -f -
kubectl --context "$CTX" apply --server-side --force-conflicts -k "$INFRA_ARGOCD_DIR/bootstrap/install"

echo "waiting for argocd-server"
kubectl --context "$CTX" -n argocd wait --for=condition=available deploy/argocd-server --timeout=300s

if [ -n "${GITHUB_PAT:-}" ]; then
  echo "applying repo-creds"
  # stringData via stdin, so the token never appears in a process argument list.
  # Server-side apply: no last-applied-configuration annotation, so the PAT isn't stored a second time.
  kubectl --context "$CTX" apply --server-side --force-conflicts -f - <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: repo-creds
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: repo-creds
type: Opaque
stringData:
  type: git
  url: https://github.com/agapasieka
  username: git
  password: "$GITHUB_PAT"
YAML
fi

echo "bootstrapping the self-managing app"
kubectl --context "$CTX" apply -k "$INFRA_ARGOCD_DIR/argocd"

echo
echo "Argo CD UI: https://localhost:8080 (self-signed certificate warning is expected)"
echo "user: admin"
if command -v pbcopy >/dev/null 2>&1; then
  echo "password (copies to clipboard): kubectl --context $CTX -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d | pbcopy"
else
  echo "password: kubectl --context $CTX -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo"
fi
