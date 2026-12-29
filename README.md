# Home Platform Lab
Building a local multi-cluster platform using kind. A management cluster runs Argo CD and Crossplane, deploying applications into a workloads cluster (with `dev` and `staging` namespaces). Everything is managed through GitOps with Kustomize, monitored with Prometheus and Grafana, and validated through GitHub Actions."

## Lab lifecycle (k3d)

The lab is moving from kind to k3d (k3s in Docker); the kind steps in the phases below are being replaced.

Prerequisites: Docker, [k3d](https://k3d.io), kubectl.

```
make        # list targets
make create # create the shared "platform-lab" Docker network and the clusters in lab.yaml
make argocd # install Argo CD on mgmt (pinned version), set up repo access, bootstrap GitOps
make stop   # stop workloads (mgmt/Argo stay up); `make stop all` includes mgmt, `make stop cluster=<name>` just one
make start  # start them again; same scope rule (`make start all` brings mgmt up first)
make down   # delete the lab's clusters and the network (other k3d clusters are left alone)
```

`make create` is idempotent. It creates two clusters, all on the `platform-lab` network (Traefik disabled), with kube contexts `k3d-mgmt` and `k3d-workloads`:

| Cluster | Nodes | Purpose |
|---|---|---|
| `mgmt` | 1 (server) | Argo CD and platform tooling |
| `workloads` | 2 (server + agent) | Application workloads, split into `dev` and `staging` namespaces |

Scope rules for `make stop` / `make start`: no argument = every cluster except mgmt (i.e. `workloads`); `all` = every cluster (mgmt first); `cluster=<name>` = just that one.

> **Migration:** if you created the earlier 3-cluster lab (`dev`, `staging`), delete those first: `k3d cluster delete dev staging` — `make down` only removes clusters listed in `lab.yaml`.

Cluster definitions live in `k3d/<name>.yaml`; the cluster list is in `lab.yaml`.
The clusters run k3s v1.36.8, pinned in `k3d/*.yaml`.
Each API server and the Argo CD UI port (`mgmt`, 127.0.0.1:8080) bind to 127.0.0.1 only.

`make argocd` needs `make create` first and is idempotent. It checks out `../infra-argocd` (clones it, or
`git pull --ff-only` when it is on `master`), installs the pinned Argo CD from `infra-argocd/bootstrap/install`,
waits for `argocd-server`, then applies `infra-argocd/argocd` so Argo CD manages itself.
- UI: https://localhost:8080 (self-signed certificate warning is expected), user `admin`.
- Initial password (macOS, copies to clipboard): `kubectl --context k3d-mgmt -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d | pbcopy`
  (Linux: replace `| pbcopy` with `; echo` to print it, or pipe to `xclip -selection clipboard` / `wl-copy`)
- Private repos: copy `.env.example` to `.env` and set `GITHUB_PAT` (fine-grained, read-only Contents). Without it,
  `make argocd` checks anonymously whether the repos are public and stops before installing if they are private.

## Remote access & security

The lab box is never exposed to the internet: private access over **Tailscale**, the rare public
service via **Cloudflare Tunnel + Access** (login required), router closed, box hardened. All free.
See [docs/remote-access-and-security.md](docs/remote-access-and-security.md) — covers both kind
and k3d (k3d's API server listens on `0.0.0.0` by default; Docker port mappings bypass ufw) and
why there's no WAF on the box.

## Phase 1 – Kubernetes Foundation

Build 3 local cluster

Docker -> Kind -> 3 Kubernetes clusters

   - mgmt
   - dev
   - staging

Commands:
```
touch multi-node.yaml
```
```
vi multi-node.yaml
```
```
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
  - role: worker
```
```
kind create cluster --name mgmt --config multi-node.yaml
```

```
kind create cluster --name dev --config multi-node.yaml
```

```
kind create cluster --name staging --config multi-node.yaml
```

Verify: 

```
kubectl config get-clusters
```


## Phase 2 – Install ArgoCD

Only install ArgoCD into the mgmt cluster.

```
mgmt
│
├── ArgoCD
│
└── infra-argocd (GitHub Repo)
```

This mimics many real-world setups where one management cluster controls application deployments.

ArgoCD is installed from a separate repo, [infra-argocd](https://github.com/agapasieka/infra-argocd),
targeting the `kind-mgmt` context (see that repo's README for install steps).

ArgoCD only manages the cluster it runs in by default, so `dev` and `staging` each need to be
registered as target clusters before anything can be deployed into them — see infra-argocd's
README for the registration steps (bootstrap credentials, applied locally, never committed to git).

## Phase 3 – GitOps

GitOps manifests live in [infra-argocd](https://github.com/agapasieka/infra-argocd), not this repo,
so ArgoCD has a single source of truth to watch and this repo stays focused on lab docs and
cluster bootstrap. Chart sources those manifests reference live in a third repo,
[infra-helm-charts](https://github.com/agapasieka/infra-helm-charts):

```
infra-argocd

argocd/          # bootstraps ArgoCD itself (app-of-apps root)

clusters/
    mgmt/
    dev/
    staging/

apps/

base/

overlays/
```

Use Kustomize instead of copying YAML.

You'll also get comfortable with overlays, which come up frequently in GitOps environments.

## Phase 4 – App of Apps

Instead of manually creating applications:

```
Root App

↓

Platform Apps

↓

Application Apps
```
This introduces the "App of Apps" pattern, which is commonly used with Argo CD.


## Phase 5 – Crossplane

Install Crossplane in the management cluster.

Practice:

 - XRDs
 - Compositions
 - Claims

Example:

```
DatabaseClaim

↓

Composition

↓

Namespace
Deployment
PVC
Secret
```
We'll learn the patterns without needing cloud resources.

The `Secret` this composition generates is a plain k8s `Secret` for now — Phase 7 moves it into Vault.

## Phase 6 – Observability

Install:

 - Prometheus
 - Grafana
 - kube-state-metrics
 - metrics-server


## Phase 7 – Vault + Secrets Store CSI Driver

Install HashiCorp Vault (standalone mode, Raft storage backend, persisted via PVC — not dev mode,
so you go through real `vault operator init`/`unseal`) plus the Kubernetes
[Secrets Store CSI Driver](https://secrets-store-csi-driver.sigs.k8s.io/) and its Vault provider.

Rather than syncing secrets into native `Secret` objects (what an External Secrets Operator would do),
the CSI driver mounts secrets directly into the pod as a volume — nothing is ever materialized in etcd.
Workloads reference a `SecretProviderClass` instead of a `Secret` name.

Practice:

 - `vault operator init` / `unseal` — Vault's Shamir secret-sharing unseal flow
 - Enable a KV v2 secrets engine
 - Enable Vault's Kubernetes auth method so pods authenticate via their ServiceAccount token, no static credentials
 - Take the `Secret` generated by Phase 5's `DatabaseClaim` composition, move that value into Vault instead,
   and repoint the consuming pod at a `SecretProviderClass` volume mount

This mirrors a real migration path: swapping an ExternalSecrets + cloud-secret-manager setup for
Secrets Store CSI Driver is the same driver and CRD either way — only the provider plugin changes
(here, `vault-csi-provider`; at work, e.g. `secrets-store-csi-driver-provider-gcp`), so the pattern
transfers directly.

## Phase 8 – Ingress

Install an Ingress controller such as NGINX and expose multiple applications using different hostnames.

You'll learn routing, TLS concepts, and ingress resources.

## Phase 9 – Progressive Delivery

Install:

 - Argo Rollouts

Experiment with:
 - Blue/Green deployments
 - Canary deployments


## Phase 10 – Service Mesh

Explore:

 - Istio
 - Consul
- gateway API

# Directory Structure

Split across three repos: this repo (bootstrap, docs), [infra-argocd](https://github.com/agapasieka/infra-argocd)
(everything ArgoCD watches — Applications, Projects, per-cluster overlays), and
[infra-helm-charts](https://github.com/agapasieka/infra-helm-charts) (the chart sources those
Applications point to as `source.repoURL`).

```
home-platform-lab/    infra-argocd/            infra-helm-charts/

bootstrap/             argocd/                  <chart-name>/
docs/                   crossplane/                  Chart.yaml
terraform/              applications/                values.yaml
clusters/               clusters/                     templates/
    dev/                    mgmt/
        values.yaml         dev/
                            staging/
                        monitoring/
                        networking/
```

Note: `clusters/` shows up in both this repo and infra-argocd, for different reasons — here it
holds per-environment Helm values overrides (referenced by ArgoCD's multi-source Applications);
in infra-argocd it holds per-cluster GitOps config. Same-looking path, different job.

The docs/ folder is important. Add:

 - Architecture diagrams
 - Design decisions
 - "Lessons learned"

# GitHub Actions

Automate everything. Every push should:

```
Validate YAML

↓

Run kubeconform

↓

Run Helm lint

↓

Run Kustomize build

↓

Deploy via ArgoCD
```

AI Infrastructure Phase (Later)

```
KServe

Ray

MLflow

vLLM

Ollama

NVIDIA GPU Operator (if you have suitable hardware)
```

