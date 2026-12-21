# Thin wrappers over the real commands. Run `make help`.
.DEFAULT_GOAL := help
COMPOSE := docker compose
BACKEND := cd backend && uv run
FRONTEND := cd frontend && pnpm

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

up: ## Start the local stack
	$(COMPOSE) up --build

down: ## Stop the local stack
	$(COMPOSE) down

manage: ## Run a manage.py command in the api container: make manage cmd="createsuperuser"
	$(COMPOSE) exec api python manage.py $(cmd)

test: ## Run backend tests in the api container (real Postgres)
	$(COMPOSE) exec api pytest

lint: ## Lint and type-check backend and frontend
	$(BACKEND) ruff check . && $(BACKEND) ruff format --check . && $(BACKEND) mypy .
	$(FRONTEND) lint && $(FRONTEND) typecheck

fmt: ## Format backend code
	$(BACKEND) ruff format . && $(BACKEND) ruff check --fix .

migrations-check: ## Fail if models and migrations differ
	$(COMPOSE) exec api python manage.py makemigrations --check --dry-run

.PHONY: help up down manage test lint fmt migrations-check
