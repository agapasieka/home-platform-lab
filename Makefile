.DEFAULT_GOAL := help
.PHONY: help create argocd stop start down all

# "make stop all" passes "all" as a second goal; treat it as a modifier, not a target.
SCOPE := $(if $(filter all,$(MAKECMDGOALS)),all,$(cluster))

help: ## List targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

create: ## Create the network and all k3d clusters
	@scripts/create.sh

argocd: ## Install Argo CD on mgmt (pinned) and bootstrap it
	@scripts/argocd.sh

stop: ## Stop dev+staging (add: all, or cluster=NAME)
	@scripts/stop.sh $(SCOPE)

start: ## Start dev+staging (add: all, or cluster=NAME)
	@scripts/start.sh $(SCOPE)

down: ## Delete the lab clusters and the network
	@scripts/down.sh

all: # modifier for stop/start only, does nothing by itself
	@:
