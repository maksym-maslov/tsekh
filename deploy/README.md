# deploy

Everything production needs. Local development uses `compose.yaml` at the repository root.

| Path | What it is |
|---|---|
| `compose.prod.yaml` | The production stack, project `tsekh-prod` |
| `.env.example` | The variables the server's `.env` must have, with fake values |
| [nginx/](nginx/) | Nginx configs and the script that picks HTTP or HTTPS mode at start |
| [backup/](backup/) | The backup image: `pg_dump` into an encrypted restic repository on Cloudflare R2, then a ping to healthchecks.io |
| [server/](server/) | Server config files, and the timers for certificate renewal and backup |
| [scripts/](scripts/) | `deploy.sh <SHA>` deploys one release on the server: pull, migrate, start, check, then save the SHA in `.env`. If the start or the checks fail, it starts the last good SHA again and exits non-zero. It does not undo migrations or restore the Compose and Nginx files. `compare-db.sh` checks that a restored database matches production. `verify-server.sh` is a read-only check of the server |

A merge to `main` deploys by itself: the `Publish images` workflow copies `compose.prod.yaml`, `nginx/` and `deploy.sh` to `/opt/tsekh` and runs the script.

- First start and certificates: [docs/runbook/tls.md](../docs/runbook/tls.md)
- Deploy, rollback and CI keys: [docs/runbook/deploy.md](../docs/runbook/deploy.md)
- Backup and restore: [docs/runbook/backup.md](../docs/runbook/backup.md)
