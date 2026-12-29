#!/usr/bin/env bash
# Start clusters (idempotent). Usage: start.sh [all|cluster=<name>]; no arg = every cluster except mgmt (workloads).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

list="$(targets "${1:-}")"

for name in $list; do
  if k3d cluster list "$name" >/dev/null 2>&1; then
    echo "starting cluster $name"
    k3d cluster start "$name"
  else
    echo "cluster $name does not exist, skipping"
  fi
done

# Task 3 hooks reconcile in here, for the clusters just started.
