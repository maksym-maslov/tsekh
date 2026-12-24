# deploy

Everything production needs. Local development uses `compose.yaml` at the repository root.

| Path | What it is |
|---|---|
| `compose.prod.yaml` | The production stack, project `tsekh-prod` |
| `.env.example` | The variables the server's `.env` must have, with fake values |
| [nginx/](nginx/) | Nginx configs and the script that picks HTTP or HTTPS mode at start |
| [server/](server/) | Server config files and the certificate renewal timer |
| [scripts/](scripts/) | `deploy.sh <SHA>` deploys one release on the server: pull, migrate, start, check, then save the SHA in `.env`. `verify-server.sh` is a read-only check of the server |

First start and certificates: [docs/runbook/tls.md](../docs/runbook/tls.md).
