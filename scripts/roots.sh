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
  # Migration guard: a root still owned by the self-managing "argocd" app (old layout) will be pruned by it.
  # Argo CD 3.x tracks resources with the annotation argocd.argoproj.io/tracking-id ("<app>:<group>/<kind>:<ns>/<name>");
  # older installs use the label app.kubernetes.io/instance. Check both. Applying now would race the prune.
  owned_by_self_app() {
    local ann lbl
    ann="$(kubectl --context "$CTX" -n argocd get application "$1" \
      -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/tracking-id}' 2>/dev/null || true)"
    lbl="$(kubectl --context "$CTX" -n argocd get application "$1" \
      -o jsonpath='{.metadata.labels.app\.kubernetes\.io/instance}' 2>/dev/null || true)"
    case "$ann" in argocd:*) return 0 ;; esac
    [ "$lbl" = argocd ]
  }
  for r in $(root_names); do
    waited=0
    while owned_by_self_app "$r"; do
      if [ "$waited" -ge 120 ]; then
        echo "root $r is still owned by the self-managing argocd app (old layout)." >&2
        echo "Wait for Argo CD to sync the merged infra-argocd change (or hard-refresh the argocd app), until" >&2
        echo "  kubectl --context $CTX -n argocd get application $r   says NotFound, then run make roots again." >&2
        exit 1
      fi
      [ "$waited" -eq 0 ] && echo "root $r still owned by the argocd app: waiting up to 120s for it to be pruned"
      sleep 5; waited=$((waited + 5))
    done
  done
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
  if ! kubectl --context "$CTX" delete -f "$f" --ignore-not-found --timeout=300s; then
    echo "root removal did not finish in 300s: the cascade may still be running, or the Argo CD application-controller isn't running." >&2
    echo "Check: kubectl --context $CTX -n argocd get applications   (rerunning make roots-off is safe)" >&2
    exit 1
  fi
done
echo "roots removed"
