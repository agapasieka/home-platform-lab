#!/usr/bin/env bash
# Shared helpers. Source this file; don't run it.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NETWORK="platform-lab"

# Print cluster names from lab.yaml, one per line (the "clusters:" list only).
clusters() {
  awk '
    /^clusters:/ { in_list = 1; next }
    in_list && /^[[:space:]]*-[[:space:]]/ { sub(/^[[:space:]]*-[[:space:]]*/, ""); print; next }
    in_list && /^[^[:space:]#]/ { in_list = 0 }
  ' "$ROOT/lab.yaml"
}

# Print the clusters a scope selects, one per line.
#   (empty)        dev + staging, i.e. everything except mgmt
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
