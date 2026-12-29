.DEFAULT_GOAL := help
.PHONY: help create argocd register up stop start down all

# "make stop all" passes "all" as a second goal; treat it as a modifier, not a target.
SCOPE := $(if $(filter all,$(MAKECMDGOALS)),all,$(cluster))

help: ## List targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

create: ## Create the network and all k3d clusters
	@scripts/create.sh

argocd: ## Install Argo CD on mgmt (pinned) and bootstrap it
	@scripts/argocd.sh

register: ## Register workloads with Argo CD (needs make argocd first)
	@scripts/register.sh $(SCOPE)

up: ## create + argocd + register in one go (idempotent)
	@scripts/up.sh

stop: ## Stop workloads (add: all, or cluster=NAME)
	@scripts/stop.sh $(SCOPE)

start: ## Start workloads (add: all, or cluster=NAME)
	@scripts/start.sh $(SCOPE)

down: ## Delete the lab clusters and the network
	@scripts/down.sh

all: # modifier for stop/start only, does nothing by itself
	@:
