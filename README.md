# Home Platform Lab
Building home platform lab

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
