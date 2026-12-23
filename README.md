# Tsekh

Back office for a fictional dumpling and bakery producer, «Цех смаку». Solo portfolio project: Django, React, PostgreSQL, Docker, CI/CD on one VPS. All data is fictional.

Live: https://office.tsekh.app (an empty app for now; v0.1 is in progress).

- Plans: [big picture](docs/big-picture.md), [v0.1](docs/v0.1-plan.md) and [day by day](docs/days/README.md)
- Operations: [runbook](docs/runbook/README.md) and [deploy/](deploy/README.md)

## Run locally

Requires Docker with Compose.

```sh
docker compose up --build
```

- Back office: http://localhost:5173
- API health: http://localhost:8000/healthz, schema at `/api/schema/`, docs at `/api/docs/`

For tooling outside containers: [uv](https://docs.astral.sh/uv/) for Python 3.13 and pnpm 10 on Node 22. `make help` lists shortcuts.
