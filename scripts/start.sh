#!/usr/bin/env bash
# Start clusters (idempotent). Usage: start.sh [all|cluster=<name>]; no arg = every cluster except mgmt (workloads).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

list="$(targets "${1:-}")"

for name in $list; do
  if k3d cluster list "$name" >/dev/null 2>&1; then
    echo "starting cluster $name"
    k3d cluster start "$name"
  else
    echo "cluster $name does not exist, skipping"
  fi
done

# Re-apply the Argo CD cluster Secret for each restarted non-mgmt cluster, when Argo CD is reachable on mgmt.
for name in $list; do
  [ "$name" = mgmt ] && continue
  k3d cluster list "$name" >/dev/null 2>&1 || continue
  if kubectl --context k3d-mgmt --request-timeout=5s -n argocd get secret "k3d-$name-cluster" >/dev/null 2>&1; then
    "$(dirname "${BASH_SOURCE[0]}")/reconcile.sh" "$name" \
      || echo "warning: could not reconcile the Argo CD registration of $name (run make register)" >&2
  else
    echo "skipping Argo CD registration of $name (mgmt not running or $name not registered yet: make register)"
  fi
done
