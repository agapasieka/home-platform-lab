#!/usr/bin/env bash
# Read-only summary of the lab: clusters, Argo CD, registered clusters, ApplicationSets, lab CA, memory. Always exits 0.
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
  if [ "$total" -eq 1 ]; then nodes="1 node"; else nodes="$total nodes"; fi
  echo "  $name: $state ($nodes)"
done

CTX="k3d-mgmt"
argo=no; mgmt_up=no; appsets_present=""; legacy_present=""
if kubectl --context "$CTX" --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then
  mgmt_up=yes
  img="$(kubectl --context "$CTX" --request-timeout=10s -n argocd get deploy argocd-server \
    -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || true)"
  if [ -n "$img" ]; then
    argo=yes
    echo "argo cd: installed (${img##*:}), UI https://localhost:8443"
    if kubectl --context "$CTX" --request-timeout=10s -n argocd get httproute argocd >/dev/null 2>&1; then
      echo "Argo via gateway: https://argocd.localhost:8080 (CLI: grpc.argocd.localhost:8080)"
      ready="$(kubectl --context "$CTX" --request-timeout=10s -n argocd get certificate argocd-server-tls \
        -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
      echo "  argocd-server certificate (lab-ca): ${ready:-not found}"
    fi
    reg="$(kubectl --context "$CTX" --request-timeout=10s -n argocd get secret \
      -l argocd.argoproj.io/secret-type=cluster -o jsonpath='{.items[*].metadata.name}' 2>/dev/null || true)"
    echo "registered clusters: ${reg:-none}"
    for r in $(appset_names 2>/dev/null); do
      if kubectl --context "$CTX" --request-timeout=10s -n argocd get applicationset "$r" >/dev/null 2>&1; then
        appsets_present="$appsets_present $r"
      fi
    done
    echo "ApplicationSets (make roots): ${appsets_present:-none}"
    for r in apps-root platform-root; do  # root Applications of the layout before ApplicationSets
      if kubectl --context "$CTX" --request-timeout=10s -n argocd get application "$r" >/dev/null 2>&1; then
        legacy_present="$legacy_present $r"
      fi
    done
    [ -n "$legacy_present" ] && echo "old root Applications (layout before ApplicationSets, rebuild to switch):$legacy_present"
    if [ -n "$appsets_present" ]; then
      apps="$(kubectl --context "$CTX" --request-timeout=10s -n argocd get applications --no-headers 2>/dev/null \
        | awk '$1 != "argocd" { n++; if ($2 == "Synced" && $3 == "Healthy") ok++ } END { printf "%d, %d Synced/Healthy", n, ok }')"
      echo "  generated applications: ${apps:-unknown}"
    fi
  else
    echo "argo cd: not installed"
  fi
else
  echo "argo cd: unknown (mgmt is not running)"
fi

if [ "$mgmt_up" = no ]; then profile=unknown
elif [ "$argo" = yes ] && [ -n "$appsets_present$legacy_present" ]; then profile=full
elif [ "$argo" = yes ]; then profile=gitops
else profile=clusters; fi
if [ "$profile" = unknown ]; then echo "profile: unknown (mgmt is not running)"; else echo "profile: $profile (inferred)"; fi

CA_DIR="${LAB_CA_DIR:-$HOME/.home-lab/ca}"
if [ -f "$CA_DIR/ca.crt" ] && [ -f "$CA_DIR/ca.key" ]; then
  echo "lab CA: present locally ($CA_DIR)"
else
  echo "lab CA: not created yet (make ca)"
fi
for name in $(clusters); do
  c="k3d-$name"
  kubectl --context "$c" --request-timeout=5s get --raw /readyz >/dev/null 2>&1 || continue
  if kubectl --context "$c" --request-timeout=10s get crd clusterissuers.cert-manager.io >/dev/null 2>&1; then
    ready="$(kubectl --context "$c" --request-timeout=10s get clusterissuer lab-ca \
      -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
    case "$ready" in
      True)  echo "  $name: ClusterIssuer lab-ca ready" ;;
      "")    echo "  $name: ClusterIssuer lab-ca not found" ;;
      *)     echo "  $name: ClusterIssuer lab-ca not ready (does Secret cert-manager/lab-ca exist? make ca)" ;;
    esac
  else
    echo "  $name: cert-manager not installed"
  fi
  if kubectl --context "$c" --request-timeout=10s get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1; then
    prog="$(kubectl --context "$c" --request-timeout=10s -n gateway get gateway lab \
      -o jsonpath='{.status.conditions[?(@.type=="Programmed")].status}' 2>/dev/null || true)"
    case "$prog" in
      True) echo "  $name: Gateway lab programmed" ;;
      "")   echo "  $name: Gateway lab not found" ;;
      *)    echo "  $name: Gateway lab not programmed yet" ;;
    esac
  fi
done

mem="$(docker stats --no-stream --format '{{.Name}} {{.MemUsage}}' 2>/dev/null | awk '
  $1 ~ /^k3d-/ {
    v = $2; u = v; gsub(/[0-9.]/, "", u); gsub(/[A-Za-z]/, "", v)
    if (u == "GiB") v *= 1024; else if (u == "KiB") v /= 1024; else if (u == "B") v /= 1048576
    t += v; n++
  }
  END { if (n) printf "%.2f GiB across %d containers", t / 1024, n }')"
echo "memory: ${mem:-no lab containers running}"
exit 0
