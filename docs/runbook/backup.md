# Backup and restore

How the nightly backup works, how to prove that it can be restored, and how to get the data back after a failure.

Placeholders: `<SERVER_IP>`, `<ACCOUNT_ID>` (Cloudflare), `<SNAPSHOT>` (the short ID from the snapshot list). Never commit real secrets or the server address.

## Never do this

- **Use `--clean` or `--create` with `pg_restore`.** `--clean` drops existing tables. `--create` restores into the database named in the dump, which is `tsekh`, whatever `-d` says.
- **Leave out `-d` or the database name.** In the backup container, `PGDATABASE` is `tsekh`, so `psql` goes to production.
- **Run `restic init` again to fix an error.** It is done once per repository. An error usually means a wrong address or password.
- **Add a rule to the bucket that deletes old objects.** Snapshots share data, so newer backups would break too.
- **Keep the restic password only on the server.** Without it, nobody can read the backups.

## How it fits together

| Piece | Job |
|---|---|
| `tsekh-backup.timer` | Starts the service at 03:00 Kyiv time. After a missed run, it starts at the next boot |
| `tsekh-backup.service` | Runs the `backup` container once, as `deploy` |
| `deploy/backup/backup.sh` | Runs `pg_dump` through restic, applies the retention, then pings healthchecks.io |
| Cloudflare R2, `tsekh-backups/prod` | The restic repository, encrypted with `RESTIC_PASSWORD` |
| healthchecks.io, `tsekh-backup` | Alerts Telegram after a failed run, or if no ping arrives by 03:30 |

Retention: 7 daily, 4 weekly and 3 monthly snapshots. A failure can lose up to 24 hours of changes.

The commands below use this shortcut. Define it on the server first:
```bash
cd /opt/tsekh
bk() { docker compose -f compose.prod.yaml run --rm -T "$@"; }
```

## Back up now

When: before a risky change.
```bash
sudo systemctl start tsekh-backup.service; echo "code: $?"
bk backup restic snapshots
```
Expected: `code: 0` and a new snapshot. The times are in UTC, so the nightly run shows 00:00 or 01:00.

## Restore test

Restores a snapshot next to production and compares the two. Production is only read. Nobody should log in between the backup and the comparison, because a login changes `accounts_user` and `django_session`.

### 1. Prepare

On your computer, from the repository root:
```bash
scp -P 2222 deploy/scripts/compare-db.sh deploy@<SERVER_IP>:/tmp/
```
On the server, make a fresh backup and check the names:
```bash
sudo systemctl start tsekh-backup.service; echo "code: $?"
bk backup restic snapshots
bk backup psql -Atc 'SELECT datname FROM pg_database'
```
Expected: `code: 0`, a snapshot from this minute, and no `tsekh_restore` in the list.

### 2. Restore

```bash
bk backup createdb tsekh_restore
time bk backup bash -c 'set -o pipefail; restic dump latest /tsekh.dump | pg_restore --exit-on-error -d tsekh_restore'; echo "code: $?"
```
Expected: `code: 0`. On 31 December 2026 it took 3 seconds for a 29 KiB dump.

If it fails, do not run it again on top. Drop `tsekh_restore`, create it again and retry.

### 3. Compare

```bash
bk backup bash -s < /tmp/compare-db.sh; echo "code: $?"
```
Expected: `The databases are the same` and `code: 0`. The script compares the row count and a checksum of every table. If they differ, it prints the tables and exits 1. On a `psql` error it stops with another code, and nothing was compared.

### 4. Clean up

The copy holds password hashes, so do not leave it. Read the name twice:
```bash
bk backup dropdb tsekh_restore
rm /tmp/compare-db.sh
```

## Get lost data back

When: the server works, but the data in `tsekh` is damaged or deleted. Everything written after the snapshot is lost. The old database is kept until you are sure.

### 1. Choose the snapshot

```bash
bk backup restic snapshots
```
Take the last one **before** the damage. `latest` may already contain it.

### 2. Restore it next to production

```bash
bk backup createdb tsekh_restore
bk backup bash -c 'set -o pipefail; restic dump <SNAPSHOT> /tsekh.dump | pg_restore --exit-on-error -d tsekh_restore'; echo "code: $?"
docker compose -f compose.prod.yaml exec postgres psql -U tsekh -d tsekh_restore
```
Expected: `code: 0`. In `psql`, check that the lost data is there, then leave with `\q`.

### 3. Swap the databases

The site is down from here until step 4. A database cannot be renamed while something is connected to it.
```bash
docker compose -f compose.prod.yaml stop api worker scheduler
bk backup psql -d postgres -c 'ALTER DATABASE tsekh RENAME TO tsekh_broken' -c 'ALTER DATABASE tsekh_restore RENAME TO tsekh'
```
Expected: `ALTER DATABASE` twice.

### 4. Start and check

An old snapshot may lack the newest migrations, so apply them before the start:
```bash
bk api python manage.py migrate --noinput
docker compose -f compose.prod.yaml start api worker scheduler
curl -s https://office.tsekh.app/readyz; echo
```
Expected: `/readyz` says `ok`, and the data is back in the site.

Undo: stop the three services, rename `tsekh` to `tsekh_restore` and `tsekh_broken` to `tsekh`, then start them.

When you are sure, run `bk backup dropdb tsekh_broken` and make a new backup.

## The server is gone

Rebuild it with [server-setup.md](server-setup.md) and [domain-dns.md](domain-dns.md), then follow [tls.md](tls.md) up to and including `.env`. Use the restic password and R2 keys from the password manager. The Django and Postgres secrets can be new.

Restore **before** the first migration, while `tsekh` is still empty:
```bash
docker compose -f compose.prod.yaml up -d postgres
bk backup bash -c 'set -o pipefail; restic dump latest /tsekh.dump | pg_restore --exit-on-error -d tsekh'; echo "code: $?"
```
Expected: `code: 0`. Then go on with [tls.md](tls.md). The migrations apply only what is missing.

At the end, install the timer (below). Do **not** run `restic init`: the repository already exists.

## Install the timer

On your computer, from the repository root:
```bash
scp -P 2222 deploy/server/tsekh-backup.service deploy/server/tsekh-backup.timer deploy@<SERVER_IP>:/tmp/
```
On the server:
```bash
sudo install -m 644 /tmp/tsekh-backup.service /tmp/tsekh-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now tsekh-backup.timer
sudo systemctl start tsekh-backup.service; echo "code: $?"
systemctl list-timers tsekh-backup.timer --no-pager
```
Expected: `code: 0`, a ping on healthchecks.io and `NEXT` at 03:00.

A deploy does not copy these two files. After a change to them, repeat this section.

Undo:
```bash
sudo systemctl disable --now tsekh-backup.timer
sudo rm /etc/systemd/system/tsekh-backup.service /etc/systemd/system/tsekh-backup.timer
sudo systemctl daemon-reload
```

## First setup of the storage

Done once, on day 5. Needed again only for a new bucket.

1. In Cloudflare R2, create a private bucket `tsekh-backups` (Standard class) and an API token with Object Read & Write on this bucket only, with no expiry date.
2. Create the restic password with `openssl rand -hex 32` and save it in the password manager **before** you use it.
3. In healthchecks.io, create the check `tsekh-backup`: cron `0 3 * * *`, time zone Europe/Kyiv, grace time 30 minutes, Telegram on.
4. Fill in the last five variables of [`.env.example`](../../deploy/.env.example) in the server's `.env`. The repository is `s3:https://<ACCOUNT_ID>.r2.cloudflarestorage.com/tsekh-backups/prod`.
5. Create the repository: `bk backup restic init`.

## When the alert comes

Start with the log (on the server):
```bash
systemctl list-timers tsekh-backup.timer --no-pager
sudo journalctl -u tsekh-backup -n 50 --no-pager
```

| What you see | What it means | First step |
|---|---|---|
| "Down", then "up" soon after | The backup was late, for example because the server was off | Find out why |
| No log lines from last night | The timer did not run | Check that the timer is enabled and the server was on |
| `could not send the ping` | The backup may be fine | Read the lines above it, then check healthchecks.io and `HEALTHCHECKS_URL` |
| `wrong password or no key found` | `RESTIC_PASSWORD` does not belong to this repository | Compare it with the password manager |
| `Access Denied` or `SignatureDoesNotMatch` | R2 refuses the token | Check the token in Cloudflare and the two `AWS_` values |
| `failed to save` with `command failed` | `pg_dump` failed, and no snapshot was saved | Read the `pg_dump` error above it and check Postgres |
| `repository is already locked` | Another run is active, or one was killed | Check `docker ps`. If no backup runs, use `bk backup restic unlock` |
| `denied` or `manifest unknown` | The server cannot pull the image | Check that `tsekh-backup` is public in GHCR and has this SHA |

After the fix, run [Back up now](#back-up-now), so that the check turns green.
