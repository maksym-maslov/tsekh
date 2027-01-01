# Tsekh

Back office for a fictional dumpling and bakery producer, «Цех смаку». Solo portfolio project: Django, React, PostgreSQL, Docker, CI/CD on one VPS. All data is fictional.

Live: https://office.tsekh.app

- Plans: [big picture](docs/big-picture.md), [v0.1](docs/v0.1-plan.md) and [day by day](docs/days/README.md)
- Operations: [runbook](docs/runbook/README.md) and [deploy/](deploy/README.md)

**Status:** the infrastructure is live and tested. Business features are in development, so the app is still mostly empty. The seeded demo company and read-only login come later in v0.1.

## From merge to production

```mermaid
flowchart LR
  PR["Pull request<br/>lint, types, tests, gitleaks"] --> M["Merge to main"]
  M --> B["Build 3 images"] --> T["Trivy scan"] --> G["Push to GHCR"]
  G --> D["Deploy over SSH<br/>check Nginx, migrate, start"] --> C{"Healthy?"}
  C -- yes --> L["Live"]
  C -- no --> R["Roll back"] --> N["Telegram alert"]
```

## Tested in production

| What | Result |
|---|---|
| Deploy | 1 min 50 s from merge to live ([run](https://github.com/maksym-maslov/tsekh/actions/runs/51943662708)) |
| Rollback | A broken worker was released on purpose; the previous version came back by itself ([run](https://github.com/maksym-maslov/tsekh/actions/runs/51959236883)) |
| Restore | A nightly backup was restored to a scratch database; all 10 tables matched |
| Downtime alert | `api` was stopped; the alert email arrived |

## Where to look

| Topic | Files |
|---|---|
| CI/CD | [workflows](.github/workflows/), [deploy.sh](deploy/scripts/deploy.sh) |
| Docker and Nginx | [production Compose](deploy/compose.prod.yaml), [Nginx](deploy/nginx/) |
| Backups | [backup.sh](deploy/backup/backup.sh), [restore runbook](docs/runbook/backup.md) |
| Linux and security | [server config](deploy/server/), [setup runbook](docs/runbook/server-setup.md) |

**Not there yet:** server metrics (Prometheus, Grafana) and staging in v0.2, Ansible in v1.0.

## Run locally

Requires Docker with Compose.

```sh
docker compose up --build
```

- Back office: http://localhost:5173
- API health: http://localhost:8000/healthz, schema at `/api/schema/`, docs at `/api/docs/`

For tooling outside containers: [uv](https://docs.astral.sh/uv/) for Python 3.13 and pnpm 10 on Node 22. `make help` lists shortcuts.
