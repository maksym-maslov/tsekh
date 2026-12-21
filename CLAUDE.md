# CLAUDE.md

Guidance for Claude Code in the Tsekh repository. Full plans: [docs/big-picture.md](docs/big-picture.md) and [docs/v0.1-plan.md](docs/v0.1-plan.md). Read the v0.1 plan before starting a feature; it holds the data model, API, screens and day-by-day order.

Items marked **TBD** are not decided in the plans yet. Do not pick one silently: ask, or propose it and say so.

## What this is

Tsekh is a solo portfolio project: a back office for a fictional dumpling and bakery producer ("Цех смаку", Kyiv region). It must convince a reviewer in about 10 minutes that one person can own a real system end to end. Priority order: **DevOps first, then backend, then AI engineering.** Prefer a smaller, deeper product over a wide, shallow one.

Current target is **v0.1**: clients, catalog, orders with lifecycle and FEFO stock reservation, stock ledger, audit log, roles, Ukrainian React back office, hardened VPS, CI/CD, backups, alerts, seeded demo. Not in v0.1: recipes and production, suppliers and POs, staff, Telegram bot, finance, storefront, Prometheus/Grafana/Loki, staging, all AI agents.

## Stack

| Layer | Choice |
|---|---|
| Backend | Python 3.13, Django 5.2 LTS, Django REST Framework, drf-spectacular, django-filter, django-modeltranslation |
| Jobs | Celery with Redis, Celery beat |
| Database | PostgreSQL 17 |
| Front end | React, TypeScript, Vite, TanStack Query, react-i18next, Mantine; typed API client generated from the OpenAPI schema |
| Runtime | Docker Compose (`tsekh-prod`): nginx, api (Gunicorn), worker, scheduler, postgres, redis, certbot, backup |
| Server | Ubuntu 24.04 LTS on Hetzner CPX22 (2 vCPU, 4 GB, Helsinki, server name `tsekh-prod`; the cheaper CX23 was unavailable). Domain: `tsekh.app` (`tsekh.dev` was taken). SSH listens on 22 and 2222 because home networks may block 22. |
| Ops services | GitHub Actions, GHCR, Trivy, Let's Encrypt, restic to Cloudflare R2, Sentry, UptimeRobot, healthchecks.io, Telegram alerts |
| Later | Storefront in Django templates with HTMX (v0.6). LLM calls through a thin `llm` module on the Anthropic API, no LangChain (still a [Guess]) |

Version pins for React, TypeScript, Vite, Mantine, Node, Redis client libraries and Python packages: **TBD** (Redis image is `redis:7`).

## Repository layout

```
backend/     Django project; apps: accounts, audit, catalog, clients, warehouse, orders
frontend/    Vite + React back office (Ukrainian strings in uk.json)
deploy/      Compose files, Nginx, server config
docs/        big-picture.md, v0.1-plan.md
docs/adr/    one short ADR per key decision (8 in v0.1)
docs/runbook/  server setup, deploy, backup and restore steps
```

Exact paths inside `backend/` and `frontend/` (settings module, location of `uk.json`, generated client folder): **TBD**.

## Rules that must not be broken

1. **The service layer is the only place that changes data.** Every write goes through a function in an app's `services.py` (e.g. `orders.services.confirm_order()`). Views, admin actions, Celery tasks, the seed command and, later, agents all call services. Services own validation, transactions and permission checks. Reads go through `selectors.py`.
2. **Apps talk only through `services.py` and `selectors.py`,** never by importing another app's models.
3. **Audit everything.** Each service call writes one `AuditEntry` in the same transaction: actor_type (user, agent_run, system), action (e.g. `orders.confirm`), object, before/after JSON, reason, request_id. The table is insert-only, enforced by a Postgres trigger.
4. **Stock is an immutable ledger.** Never store or edit stock as a number. Every change is an insert-only `StockMovement`; `StockBalance` is a cache updated in the same transaction (on_hand ≥ 0, 0 ≤ reserved ≤ on_hand). Fix mistakes with a `correction` movement that points to the one it fixes.
5. **FEFO:** confirm locks balances with `SELECT … FOR UPDATE`, uses `available` lots expiring at least delivery date + 2 days, ordered by expires_at then lot_code, splitting lines across lots. No partial confirmation: return 409 with a shortage list.
6. **State machines in code.** Order transitions live in a hand-written table in `orders/states.py`, each tied to one service. Status changes are `OrderStatusChange` rows. Business actions are verb endpoints (`POST /orders/{id}/confirm/`), never a PATCH of `status`.
7. **Ukrainian first, i18n everywhere.** Django i18n and react-i18next with Ukrainian as default; no hard-coded UI strings (an ESLint rule enforces it). `uk-UA` dates and numbers. Translatable data uses uk/en columns via modeltranslation. Code, comments, README and ADRs are in English.
8. **Public repo: no secrets, ever.** Never commit `.env` files, API keys, SSH keys, passwords, dumps, backups or Terraform state. Commit only `.env.example` and sops-encrypted secrets. gitleaks runs in pre-commit and CI. All data is fictional.
9. **Small budget.** One VPS, about €19 to €22 a month in total (CPX22 at about €17; the original €8 to €12 target needed the unavailable CX23), free tiers elsewhere. Do not add paid services or extra containers without asking. 4 GB RAM: Gunicorn 3 workers, 1 Celery worker with concurrency 2. (Later: LLM calls run on a schedule with hard budgets, never on visitor clicks; CI evals replay recorded responses.)

## Coding conventions

- UUID primary keys. Quantities `Decimal(12,3)`, money `Decimal(12,2)` in UAH. Time zone Europe/Kyiv. Custom user model (email login).
- Deactivate products and clients; never delete them.
- Orders use optimistic locking: PATCH must send the current `version`.
- API under `/api/v1/`, same origin as the back office: session cookies with CSRF, no CORS, no JWT. Page-number pagination of 50; filters through django-filter; errors as RFC 9457 problem details with a stable `code`. Schema at `/api/schema/`. `/healthz` and `/readyz` sit outside `/api/v1/`.
- Permissions follow the role table in the v0.1 plan (owner, manager, sales, warehouse, demo_viewer). The API enforces them; the UI only hides buttons.
- Migrations must stay backwards compatible for one release (rollback never needs a down migration).
- Containers run as non-root, multi-stage images tagged by commit SHA.

## Commands

Only these are named in the plans. Everything else is **TBD**.

| Task | Command |
|---|---|
| Run locally | `docker compose up` (serves both apps) |
| Seed demo data | `python manage.py seed_demo --reset --seed 42` (must finish in under 2 minutes) |
| Python lint and types | `ruff` and `mypy` (exact invocation and config: TBD) |
| Python tests | `pytest` against a real Postgres (Hypothesis for ledger properties) |
| Migration check | `python manage.py makemigrations --check` |
| Front-end lint and types | `pnpm lint` (ESLint) and `pnpm typecheck` (`tsc -b`), run in `frontend/`; `pnpm build` runs `tsc -b && vite build` |
| Secret scan | gitleaks via pre-commit |
| Regenerate API client | TBD (tool not chosen; CI fails if the committed client is stale) |

Python dependency manager is uv (`uv.lock`) and Node package manager is pnpm 10 (`pnpm-lock.yaml`, pinned in `packageManager`). Still TBD: front-end test runner.

## CI/CD

- Pull request: ruff, mypy, ESLint, `tsc`, pytest with Postgres, `makemigrations --check`, API client freshness check (TODO Day 10), gitleaks, Docker build. Workflows: `pr-backend.yml`, `pr-frontend.yml`, `pr-docker.yml`, `pr-security.yml`. Third-party actions are pinned to a full commit SHA with the version in a comment.
- Merge to `main`: build and push images to GHCR, Trivy scan (stop on critical), deploy via the `production` environment, run migrations, poll `/readyz` for 60 s, roll back to the previous SHA and alert Telegram on failure. One deploy at a time.

## Before you finish a change

- Writes go through a service and produce exactly one audit entry, with a test that shows it.
- New UI strings are in the translation file, not in components.
- Lint, types, tests and the migration check pass.
- No secrets or real personal data in the diff.
