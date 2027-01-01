# home-platform-lab

Makefile, scripts and docs for a local lab built with k3d: `mgmt` (1 node, `k3d-mgmt`) runs
Argo CD (and later Crossplane) and deploys to `workloads` (2 nodes, `k3d-workloads`), which holds the `dev` and `staging` namespaces. It is part of a
set of repos:
- **this repo**: `Makefile`, `scripts/`, `k3d/`, `lab.yaml`, docs. No Helm values, no GitOps manifests.
- [infra-argocd](https://github.com/agapasieka/infra-argocd): the GitOps source of truth: every component as
  `base/<comp>/default.yaml` + `clusters/<cluster>/<comp>/values.yaml`, turned into Applications by the
  ApplicationSets in `appsets/` (applied by `make roots`)
- [infra-helm-charts](https://github.com/agapasieka/infra-helm-charts): charts we write ourselves (`microservice`, lab charts)
- app repos (solar-system): the app's deploy config under `deploy/` (`base/default.yaml` + `clusters/<cluster>/<env>/values.yaml`)

## Where changes go
- Platform values: infra-argocd `base/` + `clusters/`. An app's values: its own repo, `deploy/` (solar-system:
  merging there deploys `dev`/`staging` on `k3d-workloads`). Don't add values or Applications here.
- `make roots` / `make roots-off` apply / delete infra-argocd `appsets/` (kustomization); the target names stay.
  Deleting an ApplicationSet deletes its Applications and, through their finalizer, what they deployed.
- Every change goes through a branch + PR. Never push to master.

## Rules
- Make cluster changes through Git, not `kubectl apply` or `helm install` (a hook asks first).
  `k3d cluster delete` also asks, because it wipes a lab cluster and its Argo CD registration.
- Never commit cluster credentials, kubeconfigs, Tailscale/Cloudflare tokens or real
  hostnames/IPs of the lab box. Docs use placeholders (see `docs/remote-access-and-security.md`).
- Security stance (docs/remote-access-and-security.md): nothing is exposed to the
  internet. Use Tailscale for private access and Cloudflare Tunnel + Access for the rare public
  service. API servers bind to `127.0.0.1`. Don't suggest anything that breaks this
  (port-forwarding on the router, `0.0.0.0` binds, NodePort exposure).
- Free tools only (budget lab).
- Keep the README phases in step with what is actually built.

## Checking changes
- A hook YAML-checks every edited `.yaml` file.
- Scripts: `bash -n scripts/*.sh` (and `shellcheck` if installed). `make status` is read-only.
