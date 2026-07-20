# Home Platform Lab
Building a local multi-cluster platform using kind. A management cluster runs Argo CD and Crossplane, deploying applications into separate development and staging clusters. Everything is managed through GitOps with Kustomize, monitored with Prometheus and Grafana, and validated through GitHub Actions."

## Phase 1 – Kubernetes Foundation

Build 3 local cluster

Docker -> Kind -> 3 Kubernetes clusters

   - management
   - development
   - staging

Commands:

```
kind create cluster --name management
```

```
kind create cluster --name development
```

```
kind create cluster --name staging
```

Verify: 

```
kubectl config get-contexts
```

You should see three contexts.


## Phase 2 – Install ArgoCD

Only install ArgoCD into the management cluster.

```
management
│
├── ArgoCD
│
└── GitHub Repo
```

This mimics many real-world setups where one management cluster controls application deployments.

## Phase 3 – GitOps

Create a Git repository like:

```
platform-lab

clusters/
    management/
    development/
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

```
platform-lab/

clusters/
    management/
    development/
    staging/

bootstrap/

argocd/

crossplane/

helm/

applications/

monitoring/

networking/

docs/

terraform/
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

