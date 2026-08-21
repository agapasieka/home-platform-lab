# Home Platform Lab
Building a local multi-cluster platform using kind. A management cluster runs Argo CD and Crossplane, deploying applications into separate development and staging clusters. Everything is managed through GitOps with Kustomize, monitored with Prometheus and Grafana, and validated through GitHub Actions."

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

## Phase 6 – Observability

Install:

 - Prometheus
 - Grafana
 - kube-state-metrics
 - metrics-server


## Phase 7 – External Secrets

Even without a cloud secret manager, you can simulate secret management locally. This teaches the workflow you'll use with cloud providers later.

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
                        clusters/                     templates/
                            mgmt/
                            dev/
                            staging/
                        monitoring/
                        networking/
```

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

