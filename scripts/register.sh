#!/usr/bin/env bash
# Register clusters with Argo CD on mgmt (idempotent).
# Usage: register.sh [all|cluster=<name>|<name>]; no arg = every cluster except mgmt (workloads). mgmt is never registered.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

list="$(targets "${1:-}")"
MGMT="k3d-mgmt"

if ! kubectl --context "$MGMT" --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then
  echo "cluster mgmt is not running: make start all (or make up) first" >&2
  exit 1
fi
if ! kubectl --context "$MGMT" --request-timeout=10s get namespace argocd >/dev/null 2>&1; then
  echo "Argo CD not found on $MGMT (is mgmt running?): run make argocd first" >&2
  exit 1
fi

for name in $list; do
  if [ "$name" = mgmt ]; then
    echo "mgmt is never registered (Argo CD manages it in-cluster), skipping"
    continue
  fi
  target="k3d-$name"
  if ! k3d cluster list "$name" >/dev/null 2>&1; then
    echo "cluster $name does not exist: run make create first" >&2
    exit 1
  fi
  if ! kubectl --context "$target" --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then
    echo "cluster $name is not running: make start cluster=$name first" >&2
    exit 1
  fi
  echo "registering $name"

  # ServiceAccount, cluster-admin binding and a long-lived token Secret (no secret data is sent here;
  # the token controller fills it in).
  kubectl --context "$target" -n kube-system create serviceaccount argocd-manager --dry-run=client -o yaml \
    | kubectl --context "$target" apply -f -
  kubectl --context "$target" create clusterrolebinding argocd-manager-role --clusterrole=cluster-admin \
    --serviceaccount=kube-system:argocd-manager --dry-run=client -o yaml \
    | kubectl --context "$target" apply -f -
  kubectl --context "$target" apply -f - <<'YAML'
apiVersion: v1
kind: Secret
metadata:
  name: argocd-manager-token
  namespace: kube-system
  annotations:
    kubernetes.io/service-account.name: argocd-manager
type: kubernetes.io/service-account-token
YAML

  "$(dirname "${BASH_SOURCE[0]}")/reconcile.sh" "$name"
done
