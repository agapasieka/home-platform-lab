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
