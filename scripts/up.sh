#!/usr/bin/env bash
# Bring the whole lab up: clusters, Argo CD, registration. Idempotent.
set -euo pipefail
dir="$(dirname "${BASH_SOURCE[0]}")"
"$dir/create.sh"
"$dir/argocd.sh"
"$dir/register.sh"
