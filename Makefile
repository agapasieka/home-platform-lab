.DEFAULT_GOAL := help
.PHONY: help create

help: ## List targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

create: ## Create the network and all k3d clusters
	@scripts/create.sh
