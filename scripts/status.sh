#!/usr/bin/env bash
# Read-only summary of the lab: clusters, Argo CD, registered clusters, roots, memory. Always exits 0.
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if ! docker info >/dev/null 2>&1; then
  echo "Docker is not running: nothing to report (open -a Docker)"
  exit 0
fi

count() { docker ps "$@" -q --filter "label=k3d.cluster=$name" 2>/dev/null | wc -l | tr -d ' '; }

echo "clusters:"
for name in $(clusters); do
  total=$(( $(count -a --filter label=k3d.role=server) + $(count -a --filter label=k3d.role=agent) ))
  up=$(( $(count --filter label=k3d.role=server) + $(count --filter label=k3d.role=agent) ))
  if [ "$total" -eq 0 ]; then state=absent
  elif [ "$up" -eq "$total" ]; then state=running
  elif [ "$up" -eq 0 ]; then state=stopped
  else state="partly running"; fi
  echo "  $name: $state ($total nodes)"
done

CTX="k3d-mgmt"
argo=no; roots_present=""
if kubectl --context "$CTX" --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then
  img="$(kubectl --context "$CTX" --request-timeout=10s -n argocd get deploy argocd-server \
    -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || true)"
  if [ -n "$img" ]; then
    argo=yes
    echo "argo cd: installed (${img##*:})"
    reg="$(kubectl --context "$CTX" --request-timeout=10s -n argocd get secret \
      -l argocd.argoproj.io/secret-type=cluster -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true)"
    echo "registered clusters: ${reg:-none}"
    for r in $(root_names 2>/dev/null); do
      if kubectl --context "$CTX" --request-timeout=10s -n argocd get application "$r" >/dev/null 2>&1; then
        roots_present="$roots_present $r"
      fi
    done
    echo "roots: ${roots_present:-none}"
  else
    echo "argo cd: not installed"
  fi
else
  echo "argo cd: unknown (mgmt is not running)"
fi

if [ "$argo" = yes ] && [ -n "$roots_present" ]; then profile=full
elif [ "$argo" = yes ]; then profile=gitops
else profile=clusters; fi
echo "profile: $profile (as far as can be seen)"

mem="$(docker stats --no-stream --format '{{.Name}} {{.MemUsage}}' 2>/dev/null | awk '
  $1 ~ /^k3d-/ {
    v = $2; u = v; gsub(/[0-9.]/, "", u); gsub(/[A-Za-z]/, "", v)
    if (u == "GiB") v *= 1024; else if (u == "KiB") v /= 1024; else if (u == "B") v /= 1048576
    t += v; n++
  }
  END { if (n) printf "%.2f GiB across %d containers", t / 1024, n }')"
echo "memory: ${mem:-no lab containers running}"
exit 0
