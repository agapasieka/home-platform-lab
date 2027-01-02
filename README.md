# Home Platform Lab
Building a local multi-cluster platform using k3d (k3s in Docker). A management cluster runs Argo CD and Crossplane, deploying applications into a workloads cluster (with `dev` and `staging` namespaces). Everything is managed through GitOps (Argo CD ApplicationSets over Helm charts, with layered values files), monitored with Prometheus and Grafana, and validated through GitHub Actions.

## Lab lifecycle (k3d)

Prerequisites: Docker, [k3d](https://k3d.io), kubectl.

```
make        # list targets
make create # create the shared "platform-lab" Docker network and the clusters in lab.yaml
make argocd # install Argo CD on mgmt (pinned version), set up repo access, bootstrap GitOps
make register # register workloads with Argo CD as a deploy target (needs make argocd first)
make up     # bring the lab up for a profile: `make up profile=clusters|gitops|full` (default gitops; idempotent; `make down` then `make up` rebuilds from scratch)
make roots  # apply the ApplicationSets from ../infra-argocd/appsets/ (needs make argocd first); they generate every Application
make ca     # create the shared lab CA once (~/.home-lab/ca, outside the repo) and load it into running clusters as Secret `cert-manager/lab-ca`
make trust-ca # print (never run) the command that trusts the lab CA in your login keychain / Linux store
make roots-off # delete the ApplicationSets: their Applications go too and Argo CD prunes what they deployed (idempotent)
make status # read-only summary: clusters, Argo CD, registered clusters, ApplicationSets, lab CA, ClusterIssuer readiness, memory
make stop   # stop workloads (mgmt/Argo stay up); `make stop all` includes mgmt, `make stop cluster=<name>` just one
make start  # start them again; same scope rule (`make start all` brings mgmt up first)
make down   # delete the lab's clusters and the network (other k3d clusters are left alone)
```

## Profiles

Choose how much lab you get with `make up profile=<name>`. Re-run with a bigger profile to add to a running lab.

| Profile | What it includes | RAM |
|---|---|---|
| `clusters` | `mgmt` + `workloads` k3d clusters, no Argo CD | 1.1 GiB (measured 2026-12-29) |
| `gitops` (default) | `clusters` + Argo CD + `workloads` registered; Argo CD manages only itself | 2.1 GiB (measured 2026-12-29) |
| `full` | `gitops` + the lab CA (`make ca`) + the ApplicationSets in `infra-argocd/appsets/` (`make roots`), which deploy everything in Git (the platform on both clusters, solar-system on workloads) | 2.1 GiB on 2026-12-29 (no components yet; grows with each part) |

The ApplicationSets live in `infra-argocd/appsets/` (a kustomization), not `argocd/`, because the self-managing app
would otherwise re-create them. `appsets/platform.yaml` turns every `base/<comp>/default.yaml` + `clusters/<cluster>/<comp>/`
pair into an Application `<comp>-<cluster>`; `appsets/apps/<app>.yaml` reads the app's own repo (`deploy/`).
`make roots-off` takes you back from `full` to `gitops`: deleting an ApplicationSet deletes its Applications, whose
finalizer prunes what they deployed (it waits for the whole cascade, up to 300 s).
`make status` shows which profile you are on. Unknown profile names stop with `unknown profile 'X' (choose: clusters, gitops, full)`.

**Switching a lab built with the old `roots/` layout:** rebuild it (`make down`, then `make up profile=full`). The old
root Applications' children have the same names as the generated ones, so `make roots` refuses to run while
`apps-root` or `platform-root` still exists (`make status` lists them).

### Lab CA and cert-manager (profile `full`)

cert-manager runs on both clusters (component `cert-manager` in infra-argocd, `base/` + `clusters/`) with **one shared CA**, so your browser
trusts one certificate for the whole lab. `make ca` generates it once with `openssl` (ECDSA P-256, `CN=home-lab local CA`, 10 years)
into `~/.home-lab/ca/` (outside every repo; dir `0700`, files `0600`; set `LAB_CA_DIR` to move it) and loads it as Secret
`cert-manager/lab-ca` (type `kubernetes.io/tls`) on every running cluster. Git only holds `ClusterIssuer lab-ca`, which points at that Secret.
- The CA is **name-constrained**: it can only sign `localhost` and `*.localhost` names (no IP addresses) and can't create sub-CAs (`pathlen:0`). A CA you trust in your browser is otherwise able to vouch for any site; this way a leaked key can't be used against real sites. `make trust-ca` trusts it for TLS only (`-p ssl`).
- Idempotent: existing CA files are reused and the Secret is re-applied server-side; the private key is never printed.
  Clusters that aren't running are skipped with one line (run `make ca` again after `make start`). `make up profile=full` runs it before `make roots`.
- `make trust-ca` only **prints** the command to trust the CA (macOS login keychain; Linux equivalent). Run it yourself if you want browsers to trust lab certificates.
- `make status` shows whether the CA exists locally and whether `ClusterIssuer lab-ca` is ready on each cluster.
- Losing `~/.home-lab/ca/` means a new CA: run `make ca` again and re-trust it.

`make create` is idempotent. It creates two clusters, all on the `platform-lab` network (Traefik disabled), with kube contexts `k3d-mgmt` and `k3d-workloads`:

| Cluster | Nodes | Purpose |
|---|---|---|
| `mgmt` | 1 (server) | Argo CD and platform tooling |
| `workloads` | 2 (server + agent) | Application workloads, split into `dev` and `staging` namespaces |

Scope rules for `make stop` / `make start`: no argument = every cluster except mgmt (i.e. `workloads`); `all` = every cluster (mgmt first); `cluster=<name>` = just that one.

> **Migration:** if you created the earlier 3-cluster lab (`dev`, `staging`), delete those first: `k3d cluster delete dev staging` — `make down` only removes clusters listed in `lab.yaml`.

Cluster definitions live in `k3d/<name>.yaml`; the cluster list is in `lab.yaml`.
The clusters run k3s v1.36.8, pinned in `k3d/*.yaml`.
Each API server and every published host port bind to 127.0.0.1 only: Argo CD UI `mgmt` 127.0.0.1:8443; lab gateway HTTPS `mgmt` 127.0.0.1:8080 and `workloads` 127.0.0.1:8081, gateway HTTP `workloads` 127.0.0.1:8088. Port maps only take effect when a cluster is created, so after pulling this change run `make down all` and bring the lab up again.

`make argocd` needs `make create` first and is idempotent. It checks out `../infra-argocd` (clones it, or
`git pull --ff-only` when it is on `master`), installs the pinned Argo CD from `infra-argocd/bootstrap/install`,
waits for `argocd-server`, then applies `infra-argocd/argocd` so Argo CD manages itself.
- UI: https://localhost:8443 (direct to argocd-server, in every profile; self-signed certificate warning is expected), user `admin`.
- In profile `full` Argo CD is also behind the lab gateway: UI https://argocd.localhost:8080 (the gateway terminates TLS with a `lab-ca` certificate and re-encrypts to argocd-server, `BackendTLSPolicy`), CLI `argocd login grpc.argocd.localhost:8080` (its own host, a `GRPCRoute`; no `--grpc-web`). `make ca` writes the public CA certificate as ConfigMap `lab-ca` in `argocd` (mgmt) and `gateway` (both clusters; it creates namespace `gateway` itself) for that re-encryption; the key stays in the Secret.
  - Trust: run `make trust-ca` (prints the command) so browsers and the CLI trust the lab CA, or pass `--server-crt ~/.home-lab/ca/ca.crt` to `argocd login`.
  - Name resolution: curl and browsers resolve `*.localhost` themselves, the Go-based `argocd` CLI may not. Check with `dscacheutil -q host -a name grpc.argocd.localhost` (macOS) or `getent hosts grpc.argocd.localhost`; if it prints nothing, add `127.0.0.1 argocd.localhost grpc.argocd.localhost` to `/etc/hosts` yourself.
  - Existing labs: after pulling, run `make argocd` once to drop the old `appProtocol: http2` from `argocd-server` (gRPC now uses its own Service `argocd-server-grpc`; HTTP/2 on the UI Service made Argo CD drop requests).
  - `make up profile=full` ends with `scripts/argocd-tls.sh`: Argo CD loads its TLS Secret at start-up only, so if `argocd-server` started before cert-manager issued `argocd-server-tls` it is restarted once (idempotent, waits up to 180 s). Argo's docs say it watches the Secret and reloads on change (unverified here), so renewals are expected to need no restart. On an already-running lab run `scripts/argocd-tls.sh` yourself.
- Initial password (macOS, copies to clipboard): `kubectl --context k3d-mgmt -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d | pbcopy`
  (Linux: replace `| pbcopy` with `; echo` to print it, or pipe to `xclip -selection clipboard` / `wl-copy`)
- Private repos: copy `.env.example` to `.env` and set `GITHUB_PAT` (fine-grained, read-only Contents). Without it,
  `make argocd` checks anonymously whether the repos are public and stops before installing if they are private.

`make register` registers every cluster except mgmt (i.e. `workloads`) with Argo CD, and is idempotent. In `k3d-workloads` it
creates ServiceAccount `argocd-manager` (`kube-system`), a `cluster-admin` binding and a long-lived token Secret; then it applies
Secret `k3d-workloads-cluster` to `argocd` on mgmt. Argo CD reaches the API server by its Docker-network DNS name
(`https://k3d-workloads-server-0:6443`, stable across stop/start) with TLS verified against the cluster CA. Nothing is committed:
the token only ever lives in the two clusters. `make start` re-applies the Secret for restarted clusters when mgmt is running.
Check it with `kubectl --context k3d-mgmt -n argocd get secret -l argocd.argoproj.io/secret-type=cluster`.

## Apps on `workloads`: solar-system (profile `full`)

The first real app, in namespaces `dev` and `staging` on `k3d-workloads`, one Argo CD Application per env
(generated by `infra-argocd/appsets/apps/solar-system.yaml`, AppProject `apps`). Its deploy config lives in the
[solar-system](https://github.com/agapasieka/solar-system) repo, `deploy/`: `base/default.yaml` (chart `microservice`
0.3.0+ and the shared values) + `clusters/workloads/<env>/values.yaml` (image tag, `ConfigMap` settings, host).
The chart's `httpRoute` renders the `HTTPRoute`; the host's certificate belongs to the Gateway (`lab-gateway`
listener `certificate: true`). **Merging a change under `deploy/` there deploys it** (the Applications track `HEAD`).

| Env | URL | Image | `PLANET_COLOR` |
|---|---|---|---|
| dev | https://solar-dev.localhost:8081 | `agi83/solar-system:v2.0.0` | `#ff8c42` |
| staging | https://solar-staging.localhost:8081 | `agi83/solar-system:v1.0.0` (one behind; promote by changing the tag) | `#4da3ff` |

- TLS ends at `Gateway lab` (listeners `solar-dev` / `solar-staging`, each only for HTTPRoutes from its namespace);
  gateway → pod is plain HTTP on 8080 inside the cluster. `http://…:8088` answers 301 to https.
- Security baseline: Argo creates both namespaces with the Pod Security `restricted` labels (enforce, audit, warn),
  the pod runs as uid 101 with a read-only root filesystem (`/tmp` is an `emptyDir`), and a default-deny
  `NetworkPolicy` lets in only the gateway namespace on 8080, with no egress.
- Config changes roll the pod through [Reloader](https://github.com/stakater/Reloader) (component `reloader` in infra-argocd,
  `workloads` only, `reloadStrategy: annotations` so Argo's selfHeal doesn't undo it).
- Check: `curl --cacert ~/.home-lab/ca/ca.crt https://solar-dev.localhost:8081/config.js`.

## Remote access & security

The lab box is never exposed to the internet: private access over **Tailscale**, the rare public
service via **Cloudflare Tunnel + Access** (login required), router closed, box hardened. All free.
See [docs/remote-access-and-security.md](docs/remote-access-and-security.md) — covers k3d
(whose API server listens on `0.0.0.0` by default, and Docker port mappings bypass ufw) and
why there's no WAF on the box.

## Phase 1 – Kubernetes Foundation

Two local k3d clusters on one Docker network:

Docker -> k3d -> 2 Kubernetes clusters

   - mgmt (Argo CD, later Crossplane)
   - workloads (2 nodes; `dev` and `staging` namespaces)

Build them with `make create` (see "Lab lifecycle" above). Verify:

```
kubectl config get-contexts   # k3d-mgmt, k3d-workloads
k3d cluster list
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
targeting the `k3d-mgmt` context (see that repo's README for install steps).

ArgoCD only manages the cluster it runs in by default, so `workloads` needs to be
registered as a target cluster before anything can be deployed into it: `make register` does it
(bootstrap credentials, applied locally, never committed to git; see infra-argocd's README for what it creates).

## Phase 3 – GitOps

GitOps manifests live in [infra-argocd](https://github.com/agapasieka/infra-argocd), not this repo,
so ArgoCD has a single source of truth to watch and this repo stays focused on lab docs and
cluster bootstrap. Chart sources those manifests reference live in a third repo,
[infra-helm-charts](https://github.com/agapasieka/infra-helm-charts):

```
infra-argocd
  argocd/                                # Argo CD manages itself (+ AppProjects)
  appsets/                               # ApplicationSets (make roots)
  base/<comp>/default.yaml               # chart reference (argocd: block) + default values
  clusters/<cluster>/<comp>/values.yaml  # per-cluster overrides; the folder means "install here"
<app repo>
  deploy/base/default.yaml               # chart version + the app's default values
  deploy/clusters/<cluster>/<env>/values.yaml
```

Built (Task 4F): Helm values layering only, no Kustomize overlays for charts. Kustomize is used just for the Argo CD
install (`bootstrap/install`) and for applying `appsets/`. A third-party chart that needs changing is wrapped in
infra-helm-charts (cert-manager is).

## Phase 4 – App of Apps → ApplicationSets

Instead of writing Applications by hand, generate them:

```
make roots (kubectl apply -k appsets/)
↓
ApplicationSet platform      → <comp>-<cluster>  (base/ x clusters/)
ApplicationSet <app>         → <app>-<env>       (the app repo's deploy/)
```
Built as ApplicationSets (Task 4F), which replaced the earlier root Applications (app of apps).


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

Split across repos: this repo (Makefile, scripts, docs), [infra-argocd](https://github.com/agapasieka/infra-argocd)
(everything Argo CD watches: ApplicationSets, AppProjects, `base/` + `clusters/` values),
[infra-helm-charts](https://github.com/agapasieka/infra-helm-charts) (our charts, including wrappers of third-party
charts) and each app's repo (`deploy/`).

```
home-platform-lab/    infra-argocd/                          infra-helm-charts/     <app repo>/

Makefile              argocd/   (self-managed Argo, projects) microservice/          deploy/base/default.yaml
scripts/              appsets/  (ApplicationSets)              lab-gateway/           deploy/clusters/<cluster>/<env>/values.yaml
k3d/                  base/<comp>/default.yaml                 lab-issuers/
docs/                 clusters/<cluster>/<comp>/values.yaml    gateway-route/
                                                               cert-manager/ (wrapper)
```

Built so far (Task 4F): this repo holds only the Makefile, scripts, docs and k3d configs. infra-argocd holds every
platform component as `base/<comp>/default.yaml` (chart reference + defaults) + `clusters/<cluster>/<comp>/values.yaml`
(overrides; the folder means "install here"), turned into Applications by ApplicationSets (`appsets/`). Apps keep the
same shape in their own repo under `deploy/` (solar-system: `deploy/base/default.yaml` +
`deploy/clusters/workloads/<env>/values.yaml`), with one ApplicationSet each in infra-argocd `appsets/apps/`.
Helm values layering only; Kustomize is used just for the Argo CD install and for applying `appsets/`.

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

