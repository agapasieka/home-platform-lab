#!/usr/bin/env bash
# Apply or remove the ApplicationSets (infra-argocd/appsets/, a kustomization) on mgmt. Idempotent.
# They generate every platform and app Application; deleting them deletes those Applications (owner references),
# whose resources-finalizer prunes what they deployed. The make targets keep their old names: roots / roots-off.
# Usage: roots.sh [on|off]   (default: on)
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

CTX="k3d-mgmt"
mode="${1:-on}"
dir="$INFRA_ARGOCD_DIR/appsets"
# Root Applications of the layout before ApplicationSets (infra-argocd roots/): their children have the same names.
LEGACY_ROOTS="apps-root platform-root"

case "$mode" in on|off) ;; *) echo "usage: roots.sh [on|off]" >&2; exit 1 ;; esac

if [ ! -f "$dir/kustomization.yaml" ]; then
  echo "no $dir/kustomization.yaml (is infra-argocd on a branch with appsets/?)" >&2
  exit 1
fi

legacy_roots_present() {
  local r found=""
  for r in $LEGACY_ROOTS; do
    if kubectl --context "$CTX" --request-timeout=10s -n argocd get application "$r" >/dev/null 2>&1; then
      found="$found $r"
    fi
  done
  echo "${found# }"
}

if [ "$mode" = on ]; then
  require_mgmt_argocd
  # A lab built with the old roots/ layout: its Applications have the names the ApplicationSets generate, and two
  # owners would fight over them. Switch by rebuilding; never adopt them here.
  legacy="$(legacy_roots_present)"
  if [ -n "$legacy" ]; then
    echo "old root Applications still on k3d-mgmt: $legacy (layout before ApplicationSets)." >&2
    echo "Rebuild the lab (make down, then make up profile=full), or delete them first (this prunes what they deployed):" >&2
    echo "  kubectl --context $CTX -n argocd delete application $legacy --cascade=foreground" >&2
    exit 1
  fi
  echo "applying ApplicationSets: $(appset_names | tr '\n' ' ')"
  kubectl --context "$CTX" apply -k "$dir"
  exit 0
fi

# off: nothing to do when mgmt or Argo CD is absent
if ! k3d cluster list mgmt >/dev/null 2>&1; then
  echo "cluster mgmt does not exist: no ApplicationSets to remove"
  exit 0
fi
require_mgmt_argocd
if ! kubectl --context "$CTX" get crd applicationsets.argoproj.io >/dev/null 2>&1; then
  echo "Argo CD ApplicationSet CRD not found: no ApplicationSets to remove"
  exit 0
fi
echo "removing ApplicationSets: $(appset_names | tr '\n' ' ')- their Applications go too, and Argo CD prunes what they deployed"
# Foreground: each ApplicationSet stays until the Applications it owns are gone (their ownerReference has
# blockOwnerDeletion), and each of those waits for its resources-finalizer, so this returns when the cascade is done.
if ! kubectl --context "$CTX" delete -k "$dir" --ignore-not-found --cascade=foreground --timeout=300s; then
  echo "ApplicationSet removal did not finish in 300s: the cascade may still be running, or the Argo CD controllers aren't running." >&2
  echo "Check: kubectl --context $CTX -n argocd get applicationsets,applications   (rerunning make roots-off is safe)" >&2
  exit 1
fi
legacy="$(legacy_roots_present)"
if [ -n "$legacy" ]; then
  echo "note: old root Applications still present ($legacy), from the layout before ApplicationSets"
fi
echo "ApplicationSets removed"
