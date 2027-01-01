#!/usr/bin/env bash
# Shared helpers. Source this file; don't run it.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NETWORK="platform-lab"
INFRA_ARGOCD_REPO="https://github.com/agapasieka/infra-argocd.git"
INFRA_ARGOCD_DIR="$ROOT/../infra-argocd"

# Print cluster names from lab.yaml, one per line (the "clusters:" list only).
clusters() {
  awk '
    /^clusters:/ { in_list = 1; next }
    in_list && /^[[:space:]]*-[[:space:]]/ { sub(/^[[:space:]]*-[[:space:]]*/, ""); print; next }
    in_list && /^[^[:space:]#]/ { in_list = 0 }
  ' "$ROOT/lab.yaml"
}

# Print the clusters a scope selects, one per line.
#   (empty)        every cluster except mgmt (workloads)
#   all            every cluster, mgmt first
#   cluster=<n>/<n>  just that one (must be in lab.yaml, else exit 1)
targets() {
  local scope="${1:-}"
  scope="${scope#cluster=}"
  case "$scope" in
    "")  clusters | awk '$0 != "mgmt"' ;;
    all) clusters | awk '$0 == "mgmt"'; clusters | awk '$0 != "mgmt"' ;;
    *)
      if clusters | grep -qx "$scope"; then
        echo "$scope"
      else
        echo "unknown cluster '$scope' (lab.yaml has: $(clusters | tr '\n' ' '))" >&2
        return 1
      fi
      ;;
  esac
}

# Exit 1 with a clear message when Docker is down. Call it from scripts, not from this file.
require_docker() {
  if ! docker info >/dev/null 2>&1; then
    echo "Docker is not running. Start Docker Desktop (open -a Docker) and try again." >&2
    exit 1
  fi
}

# Print "public" or "private" for the infra-argocd repo using an anonymous GitHub API call.
# Not git ls-remote: credential helpers (Keychain, gh) would authenticate and hide private repos.
repo_visibility() {
  local code
  code="$(curl -s -o /dev/null -w '%{http_code}' https://api.github.com/repos/agapasieka/infra-argocd)"
  case "$code" in
    200) echo public ;;
    404) echo private ;;
    *)   echo "GitHub API returned HTTP $code while checking repo visibility" >&2; return 1 ;;
  esac
}

# Source .env (optional; holds GITHUB_PAT) into the environment.
load_env() {
  if [ -f "$ROOT/.env" ]; then
    set -a
    source "$ROOT/.env"
    set +a
  fi
}

# Return 1 with a clear message if the repos are private and no GITHUB_PAT is set.
require_repo_access() {
  local vis
  if [ -n "${GITHUB_PAT:-}" ]; then
    echo "GITHUB_PAT set: repo credentials will be created"
    return 0
  fi
  vis="$(repo_visibility)" || return 1
  if [ "$vis" = private ]; then
    echo "Repos are private: set GITHUB_PAT in .env (copy .env.example)" >&2
    return 1
  fi
  echo "repos are public: no credentials needed"
}

# Print the names of the ApplicationSets in infra-argocd/appsets/ (the kustomization make roots applies), one per line.
# Client-side only (kubectl kustomize renders locally, no cluster call).
appset_names() {
  kubectl kustomize "$INFRA_ARGOCD_DIR/appsets" 2>/dev/null | awk '
    /^---/ { kind = ""; meta = 0; next }
    /^kind:/ { kind = $2; next }
    /^metadata:/ { meta = 1; next }
    /^[^[:space:]]/ { meta = 0 }
    meta && kind == "ApplicationSet" && /^  name:/ { print $2; meta = 0 }
  '
}

# Exit 1 unless mgmt is running with the argocd namespace. Needs require_docker first.
require_mgmt_argocd() {
  if ! kubectl --context k3d-mgmt --request-timeout=5s get --raw /readyz >/dev/null 2>&1; then
    echo "cluster mgmt is not running: make start all (or make up) first" >&2
    exit 1
  fi
  if ! kubectl --context k3d-mgmt --request-timeout=10s get namespace argocd >/dev/null 2>&1; then
    echo "Argo CD not found on k3d-mgmt: run make argocd first" >&2
    exit 1
  fi
}
