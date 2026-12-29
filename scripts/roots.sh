#!/usr/bin/env bash
# Apply or remove the root Applications (infra-argocd/roots/*.yaml) on mgmt. Idempotent.
# Usage: roots.sh [on|off]   (default: on)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

CTX="k3d-mgmt"
mode="${1:-on}"
dir="$INFRA_ARGOCD_DIR/roots"

case "$mode" in on|off) ;; *) echo "usage: roots.sh [on|off]" >&2; exit 1 ;; esac

if [ ! -d "$dir" ] || ! ls "$dir"/*.yaml >/dev/null 2>&1; then
  echo "no root Applications in $dir (is infra-argocd on a branch with roots/?)" >&2
  exit 1
fi

if [ "$mode" = on ]; then
  require_mgmt_argocd
  echo "applying roots: $(root_names | tr '\n' ' ')"
  for f in "$dir"/*.yaml; do
    kubectl --context "$CTX" apply -f "$f"
  done
  exit 0
fi

# off: nothing to do when mgmt or Argo CD is absent
if ! k3d cluster list mgmt >/dev/null 2>&1; then
  echo "cluster mgmt does not exist: no roots to remove"
  exit 0
fi
require_mgmt_argocd
if ! kubectl --context "$CTX" get crd applications.argoproj.io >/dev/null 2>&1; then
  echo "Argo CD Application CRD not found: no roots to remove"
  exit 0
fi
echo "removing roots: $(root_names | tr '\n' ' ')- Argo CD will prune everything they deployed"
for f in "$dir"/*.yaml; do
  kubectl --context "$CTX" delete -f "$f" --ignore-not-found --timeout=120s
done
echo "roots removed"
