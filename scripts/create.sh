#!/usr/bin/env bash
# Create the shared Docker network and every cluster in lab.yaml (idempotent).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_docker

if docker network inspect "$NETWORK" >/dev/null 2>&1; then
  echo "network $NETWORK exists"
else
  echo "creating network $NETWORK"
  docker network create "$NETWORK"
fi

for name in $(clusters); do
  if k3d cluster list "$name" >/dev/null 2>&1; then
    echo "cluster $name exists, skipping"
  else
    echo "creating cluster $name"
    k3d cluster create --config "$ROOT/k3d/$name.yaml"
  fi
done
