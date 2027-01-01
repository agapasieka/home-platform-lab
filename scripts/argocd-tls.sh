#!/usr/bin/env bash
# Profile full helper: once cert-manager has issued Certificate argocd/argocd-server-tls, make sure argocd-server is
# serving it. Argo CD only loads its TLS Secret at start-up (a Secret created later is ignored: it keeps its
# self-signed certificate), so on a fresh lab it needs ONE restart. Idempotent: restarts only when the running
# container started before the Secret was first created. Non-fatal (exits 0 with a hint on any problem).
# Never reads or prints Secret data (only its creation timestamp).
set -uo pipefail
CTX="k3d-mgmt"
WAIT_SECS="${ARGOCD_TLS_WAIT:-180}"
k() { kubectl --context "$CTX" --request-timeout=10s -n argocd "$@"; }

if ! k get deploy argocd-server >/dev/null 2>&1; then
  echo "argocd-server not found on mgmt: skipping the certificate check"
  exit 0
fi

waited=0
while :; do
  ready="$(k get certificate argocd-server-tls -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null || true)"
  [ "$ready" = True ] && break
  if [ "$waited" -ge "$WAIT_SECS" ]; then
    echo "Certificate argocd/argocd-server-tls not Ready after ${WAIT_SECS}s (is the gateway stack syncing? make ca done?)." >&2
    echo "Not restarting argocd-server. Run this script again later: scripts/argocd-tls.sh" >&2
    exit 0
  fi
  sleep 5
  waited=$((waited + 5))
done

secret_created="$(k get secret argocd-server-tls -o jsonpath='{.metadata.creationTimestamp}' 2>/dev/null || true)"
started="$(k get pods -l app.kubernetes.io/name=argocd-server \
  -o jsonpath='{.items[0].status.containerStatuses[0].state.running.startedAt}' 2>/dev/null || true)"
if [ -z "$secret_created" ] || [ -z "$started" ]; then
  echo "could not read the Secret or pod start time: not restarting argocd-server (re-run scripts/argocd-tls.sh)" >&2
  exit 0
fi

# Both are UTC RFC 3339 ("...Z"), so a string comparison orders them.
if [[ "$started" > "$secret_created" ]]; then
  echo "argocd-server already started after its lab-ca certificate: nothing to do"
  exit 0
fi

echo "argocd-server started before its lab-ca certificate existed: restarting it once to load it"
if k rollout restart deploy/argocd-server >/dev/null && k rollout status deploy/argocd-server --timeout=120s; then
  echo "argocd-server restarted"
else
  echo "restart did not finish in time: check kubectl --context $CTX -n argocd get pods" >&2
fi
exit 0
