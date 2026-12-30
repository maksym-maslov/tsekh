#!/usr/bin/env bash
set -euo pipefail

: "${HEALTHCHECKS_URL:?set in .env}"

ping() {
  code=$?
  if ((code == 0)); then
    curl -fsS --max-time 10 --retry 5 "$HEALTHCHECKS_URL" || echo "could not send the ping" >&2
  else
    curl -fsS --max-time 10 --retry 5 "$HEALTHCHECKS_URL/fail" || echo "could not send the ping" >&2
  fi
}

trap ping EXIT

: "${RESTIC_REPOSITORY:?set in .env}"
: "${RESTIC_PASSWORD:?set in .env}"
: "${AWS_ACCESS_KEY_ID:?set in .env}"
: "${AWS_SECRET_ACCESS_KEY:?set in .env}"

restic backup --host "$RESTIC_HOST" --tag postgres --stdin-filename "${PGDATABASE}".dump --stdin-from-command -- pg_dump -Fc
restic forget --host "$RESTIC_HOST" --tag postgres --keep-daily 7 --keep-weekly 4 --keep-monthly 3 --prune
