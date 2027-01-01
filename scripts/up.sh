#!/usr/bin/env bash
# Bring the lab up for a profile. Idempotent; re-run with a bigger profile to add to a running lab.
# Usage: up.sh [clusters|gitops|full]   (default: gitops)
#   clusters  the k3d clusters only (no Argo CD)
#   gitops    clusters + Argo CD + workloads registered; Argo CD manages only itself (no ApplicationSets)
#   full      gitops + the lab CA (make ca) + the ApplicationSets from infra-argocd/appsets/ (make roots)
set -euo pipefail
dir="$(dirname "${BASH_SOURCE[0]}")"
profile="${1:-}"
profile="${profile:-gitops}"

case "$profile" in
  clusters|gitops|full) ;;
  *) echo "unknown profile '$profile' (choose: clusters, gitops, full)" >&2; exit 1 ;;
esac

echo "profile: $profile"
"$dir/create.sh"
[ "$profile" = clusters ] && exit 0
"$dir/argocd.sh"
"$dir/register.sh"
if [ "$profile" = full ]; then
  "$dir/ca.sh"
  "$dir/roots.sh"
  "$dir/argocd-tls.sh"  # waits (bounded) for argocd-server-tls, restarts argocd-server once if it started before it
fi
exit 0
