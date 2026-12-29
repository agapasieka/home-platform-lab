#!/usr/bin/env bash
# Re-apply the Argo CD cluster Secret on mgmt for one registered cluster (idempotent; no-op when unchanged).
# Usage: reconcile.sh <cluster>   (run register.sh first; it creates the credentials this reads)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

name="${1:-}"
if [ -z "$name" ] || [ "$name" = mgmt ]; then
  echo "usage: reconcile.sh <cluster> (a cluster from lab.yaml other than mgmt)" >&2
  exit 1
fi
targets "$name" >/dev/null   # exits 1 for an unknown cluster

TARGET="k3d-$name"
MGMT="k3d-mgmt"

# The API server may still be coming up right after a start.
ready=""
for _ in $(seq 1 30); do
  if kubectl --context "$TARGET" --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then ready=1; break; fi
  sleep 2
done
if [ -z "$ready" ]; then
  echo "$TARGET API server is not ready" >&2
  exit 1
fi

# Wait for the token controller to fill the Secret (it does so asynchronously).
token_b64=""
for _ in $(seq 1 30); do
  token_b64="$(kubectl --context "$TARGET" -n kube-system get secret argocd-manager-token -o jsonpath='{.data.token}' 2>/dev/null || true)"
  [ -n "$token_b64" ] && break
  sleep 1
done
if [ -z "$token_b64" ]; then
  echo "no token for argocd-manager in $TARGET: run make register first" >&2
  exit 1
fi
token="$(printf '%s' "$token_b64" | base64 -d)"
ca_data="$(kubectl config view --raw --minify --flatten --context "$TARGET" -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')"
if [ -z "$ca_data" ]; then
  echo "could not read the CA for $TARGET from kubeconfig" >&2
  exit 1
fi

# stringData via stdin so the token never appears in a process argument list or the output.
# Server-side apply: no last-applied-configuration annotation, so the token isn't stored a second time.
echo "applying cluster Secret $TARGET-cluster on $MGMT"
kubectl --context "$MGMT" apply --server-side --force-conflicts -f - <<YAML
apiVersion: v1
kind: Secret
metadata:
  name: $TARGET-cluster
  namespace: argocd
  labels:
    argocd.argoproj.io/secret-type: cluster
type: Opaque
stringData:
  name: $TARGET
  server: https://$TARGET-server-0:6443
  config: |
    {
      "bearerToken": "$token",
      "tlsClientConfig": {
        "insecure": false,
        "caData": "$ca_data"
      }
    }
YAML
