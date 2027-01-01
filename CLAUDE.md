# home-platform-lab

Docs and per-environment values for a local lab built with k3d: `mgmt` (1 node, `k3d-mgmt`) runs
Argo CD (and later Crossplane) and deploys to `workloads` (2 nodes, `k3d-workloads`), which holds the `dev` and `staging` namespaces. It's part of a set of
three repos:
- **this repo**: lab docs, cluster bootstrap notes, `clusters/<env>/values.yaml`
- [infra-argocd](https://github.com/agapasieka/infra-argocd): Argo CD Applications (the GitOps source of truth)
- [infra-helm-charts](https://github.com/agapasieka/infra-helm-charts): charts we write ourselves (`microservice`)

## Merging to master = deploying
- `apps/solar-system/` is the `$values` source for `infra-argocd/apps/solar-system/application-{dev,staging}.yaml`
  (`targetRevision: HEAD`, automatic sync): `values.yaml` + `values-<env>.yaml` for chart `microservice`,
  `route-<env>.yaml` for chart `gateway-route`. **A merged change goes straight to `dev`/`staging` on `k3d-workloads`**
  (a `values.yaml` change hits both envs). Every change goes through a branch + PR. Never push to master.
- `clusters/dev/values.yaml` is podinfo's values (`infra-argocd/later/podinfo`, parked); it retires in Task 6.
- Values keys must match `infra-helm-charts/microservice/values.yaml` (`route-*.yaml`: `gateway-route/values.yaml`). A hook renders the
  chart with the edited values when that repo is checked out next to this one. That catches
  YAML and template errors, **not** wrong types or unknown keys (the chart has no
  `values.schema.json` yet), so check key names against the chart by hand.
- Don't put GitOps manifests here. Applications belong in infra-argocd.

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
- A hook YAML-checks every edited `.yaml` file and runs `helm template` for `clusters/*/values.yaml` and
  `apps/*/` (every env as Argo renders it: `values.yaml` + `values-<env>.yaml` with `microservice`; `route-*.yaml`
  with `gateway-route`).
- solar-system pods must pass PSA `restricted` (the namespaces enforce it): keep the security contexts in
  `apps/solar-system/values.yaml`. Only `/tmp` is writable.
