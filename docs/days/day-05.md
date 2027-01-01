# Day 5: backups, alerts, first restore, ADRs

**Goal:** production is backed up offsite every night, a restore is proven, downtime, errors and a missed backup reach Telegram or email, and the first four decisions are written down.

**Done when:** The restored data matches; stopping `api` sends an email alert.

**Starting point:** days 1 to 4 are done and `main` is clean. There is no backup, uptime check or error tracking yet.

## Tasks

Each task is one branch and one PR, merged before the next starts.

- [x] **1. Backup container** · `day5/backup` · Maksym
  `pg_dump -Fc` into a restic repository on Cloudflare R2, keeping 7 daily, 4 weekly and 3 monthly. CI builds and ships it.
  Done when: a manual run on the server creates a snapshot, and a run with a wrong password exits non-zero.
- [x] **2. Nightly schedule and healthchecks.io** · `day5/backup-schedule` · Maksym
  Needs: task 1 merged. Runs at 03:00 Kyiv time.
  Done when: a scheduled run pings, and a failed or missed run reaches Telegram.
- [x] **3. First restore and runbook** · `day5/restore` · Maksym restores, Claude drafts the runbook
  Needs: task 2 merged. Create a few rows first, because production is nearly empty.
  Done when: row counts and sample rows match in a scratch database, and the steps are in the runbook.
- [x] **4. UptimeRobot** · `day5/uptime` · Maksym
  Checks `/healthz` every 5 minutes. The PR holds the runbook notes.
  Done when: stopping `api` sends an email alert, and starting it sends a recovery.
- [x] **5. Sentry** · `day5/sentry` · Claude (Django and React), Maksym (DSNs, release build argument, Nginx CSP)
  Done when: a test error from each arrives in Sentry, tagged with the commit SHA.
- [x] **6. ADRs 1 to 4** · `day5/adrs` · Claude drafts, Maksym approves
  Modular monolith, service layer, stock ledger, audit log. Also updates the status line in the v0.1 plan.
  Done when: four files are in `docs/adr/`, and both "Done when" checks for the day are recorded.

## Notes

### Traps to test for

- The deploy job copies only `compose.prod.yaml`, `nginx/` and `deploy.sh`, and `deploy.sh` pulls only `api` and `nginx`. A new image or file does not reach the server by itself.
- The current Content Security Policy blocks the browser from sending errors to Sentry.
- Keys and passwords never go into Git or chat.

### Decisions made

- Task 1: the image is the third entry in the `publish-images.yml` matrix, so it gets the same scan and SHA tag. A critical finding in it also stops app releases.
- Task 1: restic starts `pg_dump` itself (`--stdin-from-command`). With a pipe, a dump that died halfway was still saved as a snapshot, even with `pipefail`.
- Task 1: the restic password is in the server's `.env` and in Maksym's password manager. Creating the repository is a manual step, so a wrong address cannot start a new, empty one.
- Task 1: snapshots use a fixed host name, because `forget` groups by host and every run is a new container.
- Task 1: `gosu` from `postgres:17` had a fixable critical and is not used, so the image removes it.
- Task 1 proof, on the laptop: a good run gave a readable dump, a half dump gave code 1 and no snapshot, a wrong password failed, and three runs left one snapshot. A run against R2 passed too.
- Task 1 proof, on the server: the first run saved a readable snapshot in the `prod` folder of the bucket, and a wrong password exited non-zero.
- Task 2: a systemd timer starts the backup at 03:00, like the certificate renewal. The unit files are installed by hand, because the deploy does not copy them. There is no random delay: it would use up the 30-minute grace time and could reach the demo reset at 03:30.
- Task 2: `backup.sh` pings healthchecks.io on success and `/fail` on failure, from an `EXIT` trap that is set before the other checks. If the container cannot start, no ping arrives, and the alert comes after the grace time. A failed ping does not change the exit code.
- Task 2 proof, on the laptop: a good run, a wrong password, an empty password and an unreachable ping address each gave the right ping and exit code.
- Task 2 proof, on the server: the timer ran the backup at 03:00 on 31 December and the ping arrived. A run with a wrong password sent an alert to Telegram.
- Task 3: the restore goes into a second database in the production Postgres, streamed from restic. `compare-db.sh` compares the row count and a checksum of every table.
- Task 3 proof: the 03:00 snapshot was restored in 3 seconds, and all 10 tables matched, including three test users with Ukrainian names. This is the day's first "Done when" check.
- Task 3: the runbook also covers damaged data and a lost server. Claude rehearsed the database steps of both on the laptop; they have not been tried on the server.
- Task 4: the UptimeRobot free plan has no Telegram, so downtime alerts go to email. The plan is changed to match. Backups and failed deploys still go to Telegram.
- Task 4: the monitor checks the HTTP status of `/healthz`, so it alerts only when the site is really down. A dead Postgres or Redis goes unnoticed until the v0.2 monitoring.
- Task 4 proof: with `api` stopped, `/healthz` answered 502 while the start page still answered 200. The "down" email came at 21:20 and the "up" email at 21:25. This is the day's second "Done when" check.
- Task 5: the backend release comes from `IMAGE_TAG` through Compose, so the image and the release cannot disagree. The React app gets its DSN (a repository variable, `VITE_SENTRY_DSN`) and the SHA as build arguments.
- Task 5: a missing `SENTRY_DSN` does not stop a deploy, because the site works without Sentry. The browser may send errors only to our exact Sentry address (`connect-src`).
- Task 5: the Sentry SDKs collect personal data by default, so it is switched off, and a test guards the backend. An error's own text is still sent. Source maps are not uploaded, so browser errors point at minified code.
- Task 5 proof, on the laptop: a test error from Django and one from Firefox arrived in the real Sentry, each with an email.
- Task 5 proof, in production: a test error from the backend and one from the browser both arrived with the SHA of the running release (`e387a1e`).
- Day 5 is done: the restored data matched production (task 3), and stopping `api` sent an email alert (task 4). Nothing moved to another day.
