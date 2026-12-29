#!/usr/bin/env bash
# Delete the lab's clusters and the shared network (idempotent). Never touches other k3d clusters.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

for name in $(clusters); do
  if k3d cluster list "$name" >/dev/null 2>&1; then
    echo "deleting cluster $name"
    k3d cluster delete "$name"
  else
    echo "cluster $name does not exist, skipping"
  fi
done

if docker network inspect "$NETWORK" >/dev/null 2>&1; then
  echo "removing network $NETWORK"
  docker network rm "$NETWORK"
else
  echo "network $NETWORK does not exist, skipping"
fi
