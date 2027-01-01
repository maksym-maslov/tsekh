# CLAUDE.md

Guidance for Claude Code in the Tsekh repository. Full plans: [docs/big-picture.md](docs/big-picture.md) and [docs/v0.1-plan.md](docs/v0.1-plan.md). Read the v0.1 plan before starting a feature; it holds the data model, API, screens and day-by-day order. Current progress: the status line above its day table, and the latest file in [docs/days/](docs/days/).

Items marked **TBD** are not decided yet. Do not pick one silently: ask, or propose it and say so. Everything else in this file is decided; do not second-guess it. If it no longer matches the repository, say so and update it.

## What this is

Tsekh is a solo portfolio project: a back office for a fictional dumpling and bakery producer ("Цех смаку", Kyiv region). It must convince a reviewer in about 10 minutes that one person can own a real system end to end. Priority order: **DevOps first, then backend, then AI engineering.** Prefer a smaller, deeper product over a wide, shallow one.

Current target is **v0.1**: clients, catalog, orders with lifecycle and FEFO stock reservation, stock ledger, audit log, roles, Ukrainian React back office, hardened VPS, CI/CD, backups, alerts, seeded demo. Not in v0.1: recipes and production, suppliers and POs, staff, Telegram bot, finance, storefront, Prometheus/Grafana/Loki, staging, all AI agents.

## Workflow

Work goes day by day through the table in [docs/v0.1-plan.md](docs/v0.1-plan.md). Each day is split into small tasks, and each task is one branch, one commit and one PR.

**Starting a day**

1. Read the day's row in the v0.1 plan and the previous file in `docs/days/`. Check `git status`, the current branch and whether earlier PRs are merged.
2. Propose a plan that splits the day into logical tasks, using the template in [docs/days/README.md](docs/days/README.md). Do not start work before Maksym approves it.
3. Save the approved plan as `docs/days/day-NN.md` on the branch `dayN/plan`, then commit and push it.

**Task size:** one purpose, reviewable in one sitting, leaves `main` working, and has its own "done when" check. Usually 3 to 6 a day. If the title needs an "and", split it.

**Branches:** `dayN/<short-name>`, created from an up-to-date `main`. Work outside a day uses `docs/<name>`, `ci/<name>` or `fix/<name>`. Do not stack branches: PRs are squash-merged, so a stacked branch conflicts. If a task needs one that is not merged yet, ask Maksym to merge it first.

**Finishing a task**

1. Run the checks in "Before you finish a change". If one fails, do not commit; fix it or report it.
2. Tick the task in the day file, in the same commit.
3. Commit and push the task branch without asking. Stage only the files of this task.
4. Report the branch, the commit title, the link `https://github.com/maksym-maslov/tsekh/compare/main...<branch>?expand=1` and the next task.

Maksym opens and merges the PRs. Never push to `main`, open a PR or merge one.

**Prose docs wait for approval:** show drafts of runbooks, READMEs, ADRs and plans to Maksym before committing them. Ticking a task or adding a note to a day file needs no approval.

**Commit messages:** Claude writes them. Title: `Day N: <what changed>`, or `Docs:`, `CI:` or `Fix:` outside a day. Add 1 to 3 lines on why when the title does not say it. Aim for one commit per branch: GitHub then suggests its title for the PR, and the PR title becomes the commit on `main`.

**Ending a day:** check the day's "Done when" in the v0.1 plan, write what moved to another day in the day file, and update the status line above the day table. These edits go into the last task's commit.

## Stack

| Layer | Choice |
|---|---|
| Backend | Python 3.13, Django 5.2 LTS, Django REST Framework, drf-spectacular, django-filter, django-modeltranslation |
| Jobs | Celery with Redis, Celery beat |
| Database | PostgreSQL 17 |
| Front end | React, TypeScript, Vite, TanStack Query, react-i18next, Mantine; typed API client generated from the OpenAPI schema with Hey API (`@hey-api/openapi-ts`, exact version pin; set up on Day 10); Vitest with Testing Library (set up on Day 11). Routing library: **TBD**, decide in the Day 11 plan |
| Runtime | Docker Compose (`tsekh-prod`): nginx (image `tsekh-frontend`, with the built React app inside), api (Gunicorn), worker, scheduler, postgres, redis. certbot and backup (image `tsekh-backup`) have the `tools` profile: they run only on demand, and systemd timers on the server start the renewal and the 03:00 backup |
| Server | Ubuntu 24.04 LTS on Hetzner CX23 (2 vCPU, 4 GB, 40 GB, Helsinki, server name `tsekh-prod`). Domain: `tsekh.app`. SSH listens on 22 and 2222 because home networks may block 22. |
| Ops services | GitHub Actions, GHCR, Trivy, Let's Encrypt, restic to Cloudflare R2, Sentry, UptimeRobot, healthchecks.io, Telegram alerts |
| Later | Storefront in Django templates with HTMX (v0.6). LLM calls through a thin `llm` module on the Anthropic API, no LangChain |

Version pins (Day 1, exact ranges live in `backend/pyproject.toml` and `frontend/package.json`; lockfiles are `backend/uv.lock` and `frontend/pnpm-lock.yaml`): Python 3.13, Node 22, pnpm 10 (pinned in `packageManager`), React 19, TypeScript 6.0, Vite 8, Mantine 9, Django `>=5.2,<5.3`, Postgres `postgres:17`, Redis `redis:7`. Python dependency manager is uv; Node package manager is pnpm.

## Repository layout

```
backend/     Django project; apps: accounts, audit, catalog, clients, warehouse, orders
frontend/    Vite + React back office (Ukrainian strings in uk.json)
deploy/      compose.prod.yaml, nginx/, backup/ (backup image), server/ (server config), scripts/
docs/        big-picture.md, v0.1-plan.md
docs/days/   one plan per development day (a block of work, not a date), with a task checklist
docs/adr/    one short ADR per key decision (8 in v0.1)
docs/runbook/  server setup, DNS, TLS, deploy and rollback, backup and restore
```

Paths inside `backend/` and `frontend/`:

- Django project package `backend/config/` with settings split into `config/settings/base.py`, `local.py` (default for dev, tests and mypy: `config.settings.local`) and `prod.py`. Celery app in `config/celery.py`, health views in `config/health.py`.
- Apps live in `backend/apps/<app>/` and each has `models.py`, `services.py`, `selectors.py`, `admin.py`, `migrations/`. Backend translations: `backend/locale/`.
- Front end: `frontend/src/` with `main.tsx`, `App.tsx`, `api/` (hand-written API code so far), and translations in `frontend/src/i18n/uk.json` (default) and `en.json`, wired in `i18n/index.ts`.
- Local stack: `compose.yaml` at the repo root (project `tsekh-dev`). Production stack: `deploy/compose.prod.yaml`, which lives in `/opt/tsekh` on the server.
- Generated API client: `frontend/src/api/generated/` (created on Day 10; ESLint already ignores it). Never edit it by hand.

## Rules that must not be broken

1. **The service layer is the only place that changes data.** Every write goes through a function in an app's `services.py` (e.g. `orders.services.confirm_order()`). Views, admin actions, Celery tasks, the seed command and, later, agents all call services. Services own validation, transactions and permission checks. Reads go through `selectors.py`.
2. **Apps talk only through `services.py` and `selectors.py`,** never by importing another app's models.
3. **Audit everything.** Each service call writes one `AuditEntry` in the same transaction: actor_type (user, agent_run, system), action (e.g. `orders.confirm`), object, before/after JSON, reason, request_id. The table is insert-only, enforced by a Postgres trigger.
4. **Stock is an immutable ledger.** Never store or edit stock as a number. Every change is an insert-only `StockMovement`; `StockBalance` is a cache updated in the same transaction (on_hand ≥ 0, 0 ≤ reserved ≤ on_hand). Fix mistakes with a `correction` movement that points to the one it fixes.
5. **FEFO:** confirm locks balances with `SELECT … FOR UPDATE`, uses `available` lots expiring at least delivery date + 2 days, ordered by expires_at then lot_code, splitting lines across lots. No partial confirmation: return 409 with a shortage list.
6. **State machines in code.** Order transitions live in a hand-written table in `orders/states.py`, each tied to one service. Status changes are `OrderStatusChange` rows. Business actions are verb endpoints (`POST /orders/{id}/confirm/`), never a PATCH of `status`.
7. **Ukrainian first, i18n everywhere.** Django i18n and react-i18next with Ukrainian as default; no hard-coded UI strings (an ESLint rule enforces it). `uk-UA` dates and numbers. Translatable data uses uk/en columns via modeltranslation. Code, comments, README and ADRs are in English.
8. **Public repo: no secrets, ever.** Never commit `.env` files, API keys, SSH keys, passwords, dumps, backups or Terraform state. Commit only `.env.example` and sops-encrypted secrets. gitleaks runs in pre-commit and CI. All data is fictional.
9. **Small budget.** One VPS, about €8 to €12 a month in total (CX23 at about €6 with IPv4), free tiers elsewhere. Do not add paid services or extra containers without asking. 4 GB RAM: Gunicorn 3 workers, 1 Celery worker with concurrency 2. (Later: LLM calls run on a schedule with hard budgets, never on visitor clicks; CI evals replay recorded responses.)

## Coding conventions

- UUID primary keys. Quantities `Decimal(12,3)`, money `Decimal(12,2)` in UAH. Time zone Europe/Kyiv. Custom user model (email login).
- Deactivate products and clients; never delete them.
- Orders use optimistic locking: PATCH must send the current `version`.
- API under `/api/v1/`, same origin as the back office: session cookies with CSRF, no CORS, no JWT. Page-number pagination of 50; filters through django-filter; errors as RFC 9457 problem details with a stable `code`. Schema at `/api/schema/`. `/healthz` and `/readyz` sit outside `/api/v1/`.
- Permissions follow the role table in the v0.1 plan (owner, manager, sales, warehouse, demo_viewer). The API enforces them; the UI only hides buttons.
- Migrations must stay backwards compatible for one release (rollback never needs a down migration).
- Containers run as non-root, multi-stage images tagged by commit SHA.

## Commands

Run everything from the repository root unless a row says otherwise. `make help` lists the targets; they wrap the commands below.

| Task | Command |
|---|---|
| Run locally | `docker compose up` or `make up` (back office http://localhost:5173, API http://localhost:8000) |
| Manage command in the stack | `make manage cmd="createsuperuser"` (runs `python manage.py` in the `api` container) |
| Seed demo data | `python manage.py seed_demo --reset --seed 42` (must finish in under 2 minutes; command not written yet) |
| Python install | `uv sync --frozen --group dev` in `backend/` |
| Python lint, format, types | `uv run ruff check .`, `uv run ruff format --check .`, `uv run mypy .` in `backend/` (config in `pyproject.toml`; ruff line length 100, mypy strict) |
| Python tests | `uv run pytest` in `backend/`, or `make test` in the stack; needs a real Postgres (`DATABASE_URL`); Hypothesis for ledger properties |
| Migration check | `uv run python manage.py makemigrations --check --dry-run` in `backend/`, or `make migrations-check` |
| Lint everything | `make lint` (ruff, mypy, `pnpm lint`, `pnpm typecheck`); `make fmt` formats the backend |
| Front-end install | `pnpm install --frozen-lockfile` in `frontend/` |
| Front-end lint and types | `pnpm lint` (ESLint, zero warnings) and `pnpm typecheck` (`tsc -b`) in `frontend/`; `pnpm build` runs `tsc -b && vite build` |
| Secret scan | gitleaks via pre-commit |
| Regenerate API client | Hey API; the command is added on Day 10. CI will fail if the committed client is stale |
| Front-end tests | Vitest; the command is added on Day 11 |

## CI/CD

- Pull request: ruff, mypy, ESLint, `tsc`, pytest with Postgres, `makemigrations --check`, API client freshness check (Day 10), Vitest (Day 11), gitleaks, Docker build. Workflows: `pr-backend.yml`, `pr-frontend.yml`, `pr-docker.yml`, `pr-security.yml`; they run on every PR and on pushes to `main`. Status check names: `ruff`, `mypy`, `pytest`, `migrations`, `eslint`, `tsc`, `vite-build`, `docker-build (backend)`, `docker-build (frontend)`, `docker-build (backup)`, `gitleaks`. Third-party actions are pinned to a full commit SHA with the version in a comment.
- Merge to `main`: `publish-images.yml` builds the three images, scans them with Trivy (stops on criticals that have a fix) and pushes `tsekh-backend`, `tsekh-frontend` and `tsekh-backup` to GHCR, tagged with the full commit SHA. Its `deploy` job then copies `compose.prod.yaml`, `nginx/` and `deploy.sh` to `/opt/tsekh` and runs `deploy.sh <SHA>`: pull, check the Nginx config, migrate, start, poll `/readyz` for 60 s, check the four app services. If the start or the checks fail, the script starts the last good SHA again. If any job fails, `notify` sends a Telegram message. One deploy at a time.
- A rollback restores images only, not migrations, the Compose file or `nginx/`. Secrets are in two GitHub environments that accept only `main`: `production` (CI SSH key, pinned host key) and `alerts` (Telegram). The front-end Sentry DSN is public, so it is a repository variable, `VITE_SENTRY_DSN`; the backend one is `SENTRY_DSN` in the server's `.env`. Steps: [docs/runbook/deploy.md](docs/runbook/deploy.md).

## Before you finish a change

- Writes go through a service and produce exactly one audit entry, with a test that shows it.
- New UI strings are in the translation file, not in components.
- Lint, types, tests and the migration check pass.
- No secrets or real personal data in the diff.
