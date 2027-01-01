.DEFAULT_GOAL := help
.PHONY: help create argocd register roots roots-off ca trust-ca status up stop start down all

# "make stop all" passes "all" as a second goal; treat it as a modifier, not a target.
SCOPE := $(if $(filter all,$(MAKECMDGOALS)),all,$(cluster))

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

create: ## Create the network and all k3d clusters
	@scripts/create.sh

argocd: ## Install Argo CD on mgmt (pinned) and bootstrap it
	@scripts/argocd.sh

register: ## Register workloads with Argo CD (needs make argocd first)
	@scripts/register.sh $(SCOPE)

roots: ## Apply the ApplicationSets from infra-argocd/appsets/ (needs make argocd first)
	@scripts/roots.sh on

roots-off: ## Delete the ApplicationSets; their Applications and what they deployed go too
	@scripts/roots.sh off

ca: ## Create the shared lab CA (once, in ~/.home-lab/ca) and load it into running clusters
	@scripts/ca.sh load

trust-ca: ## Print (never run) the command that trusts the lab CA on this machine
	@scripts/ca.sh trust

status: ## Show clusters, Argo CD, ApplicationSets and memory (read-only)
	@scripts/status.sh

up: ## Bring the lab up: profile=clusters|gitops|full (default gitops; idempotent)
	@scripts/up.sh $(profile)

stop: ## Stop workloads (add: all, or cluster=NAME)
	@scripts/stop.sh $(SCOPE)

start: ## Start workloads (add: all, or cluster=NAME)
	@scripts/start.sh $(SCOPE)

down: ## Delete the lab clusters and the network
	@scripts/down.sh

all: # modifier for stop/start only, does nothing by itself
	@:
