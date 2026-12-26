# Deploy and rollback

How a release reaches production, how to go back by hand, what to do when a deploy fails, and how to replace the keys.

Placeholders: `<SERVER_IP>`, `<SHA>` (full 40-character commit SHA), `<RUN_ID>` (the number in the link of a GitHub Actions run), `<YOUR_KEY>` (your own SSH key file). Never commit real secrets or the server address.

## Never do this

- **Deploy by hand while a workflow run is active.** GitHub allows one deploy at a time, but it does not know about yours.
- **Cancel a run during the `deploy` job.** The server can be left between two releases.
- **Change `IMAGE_TAG` and run `docker compose up -d` yourself.** It skips the migration, the checks and the rollback. Use `deploy.sh`.
- **Remove an SSH key before another one is proven to work.** The only exception is a leaked CI key.

## Normal deploy

Merge a pull request to `main`. The `Publish images` workflow does the rest:

1. `publish` builds both images, scans them with Trivy and pushes them to GHCR.
2. `deploy` copies `compose.prod.yaml`, `nginx/` and `deploy.sh` to `/opt/tsekh`, then runs `deploy.sh <SHA>`: pull, check the Nginx config, migrate, start, check.
3. `notify` sends a Telegram message if either job did not succeed. After a good release it is skipped.

Watch it (on your computer):
```bash
gh run list --workflow publish-images.yml --branch main --limit 3
gh run watch <RUN_ID>
```
Check (on the server):
```bash
grep IMAGE_TAG /opt/tsekh/.env
```
Expected: `IMAGE_TAG` is the merged SHA, and `PREVIOUS_IMAGE_TAG` is the release before it.

## Automatic rollback

If the start or the checks fail, `deploy.sh` starts the last good SHA again, checks it, and still exits 1.

| What failed | What happens |
|---|---|
| Pull, Nginx config check or migration | No rollback needed: the running app containers were not touched |
| Start, `/readyz`, or a crashing service | Rollback to `IMAGE_TAG` from `.env` |
| Any check, when the SHA is already the one in `.env` | No rollback: there is no other release to go back to |

It does **not** restore:

- **Database migrations.** They stay, so the previous release must work with the new schema.
- **`compose.prod.yaml` and `nginx/`.** The old images start with the new files. The check before `migrate` stops a config that Nginx rejects, but not a valid config with a wrong rule.

## Manual rollback

When: the deploy passed, but the release has a bug that the checks cannot see. Expect a few seconds of errors while the containers restart.

### 1. Make sure no run is active

On your computer:
```bash
gh run list --workflow publish-images.yml --branch main --limit 3
```
Expected: every line starts with `completed`.

### 2. Find the target

On the server:
```bash
grep IMAGE_TAG /opt/tsekh/.env
```
Write both values down. The target is `PREVIOUS_IMAGE_TAG`. Do not go further back: migrations are only promised to work with one release back.

### 3. Go back

On the server, with the target SHA:
```bash
bash /opt/tsekh/scripts/deploy.sh <SHA>
echo "code: $?"
```
Expected: `code: 0`.

Undo: run it again with the other SHA.

### 4. Check

On the server:
```bash
grep IMAGE_TAG /opt/tsekh/.env
docker ps --format '{{.Names}} {{.Image}} {{.Status}}'
curl -s https://office.tsekh.app/readyz; echo
```
Expected: the two tags have swapped; `api`, `nginx`, `worker` and `scheduler` run the target SHA; `/readyz` says `ok`.

**`PREVIOUS_IMAGE_TAG` is now the bad release.** Using it again takes you forward, not further back.

### 5. Revert the bad commit

Press **Revert** on its pull request and merge the new one. Until then, the next merge brings the bug back.

### If the Compose file or `nginx/` is the bad part

Copy the old files before step 3. On your computer, from the repository root:
```bash
git fetch
git worktree add --detach /tmp/tsekh-old <SHA>
scp -P 2222 -r /tmp/tsekh-old/deploy/compose.prod.yaml /tmp/tsekh-old/deploy/nginx deploy@<SERVER_IP>:/opt/tsekh/
git worktree remove /tmp/tsekh-old
```
Nginx reads its config only when the container starts. If the server already runs the target SHA, also restart it:
```bash
cd /opt/tsekh && docker compose -f compose.prod.yaml restart nginx
```

## When a deploy fails

Start with the log of the failed step (on your computer):
```bash
gh run view <RUN_ID> --log-failed
```

| What you see | What it means | First step |
|---|---|---|
| `publish` failed, `deploy` skipped | The build, the scan or the push failed. Production was not touched | Read the log. For Trivy, update the package or base image it names |
| `Host key verification failed` | The server's key is not the pinned one | Do not switch the check off. After a rebuild, see [New server](#new-server). Otherwise, find out why the key changed |
| `Permission denied (publickey)` | The server does not accept the CI key | Check `authorized_keys` and the `DEPLOY_SSH_KEY` secret |
| `not found` during the pull | GHCR has no image with this SHA | Check that both `publish` jobs passed |
| `Nginx config test failed` | Usually a bad file in `nginx/`; the lines above it name the file and line. The old release still runs, but the bad files are on the server, and an Nginx restart would take the site down | Put the old files back now: follow [If the Compose file or `nginx/` is the bad part](#if-the-compose-file-or-nginx-is-the-bad-part) with the `IMAGE_TAG` SHA from `.env`, but skip the restart. Then fix the config in a new pull request |
| An error during `migrate` | The migration failed; the old release still runs | Fix the migration in a new pull request |
| `/readyz did not answer 200 in 60 s` | `api`, `nginx`, Postgres or Redis is not healthy | Read the container logs, below |
| `worker is restarting`, or another service | It crashes after it starts | Read its log, below |
| `the old SHA is running again` | The rollback worked | Production is fine. Revert or fix the commit |
| `The rollback ... is starting`, but not the line above | **The rollback failed too** | Go to the server now |
| `deploy` was cancelled after 10 minutes | Unknown: the server may be between two releases | Go to the server now |

On the server:
```bash
cd /opt/tsekh
export COMPOSE_FILE=compose.prod.yaml
docker compose ps -a
docker compose logs --tail 50 api worker scheduler nginx
grep IMAGE_TAG .env
```

`IMAGE_TAG` in `.env` is always the last release that passed every check. To return to it, run `deploy.sh` with that SHA. If that fails as well, the image is probably not the cause: check Postgres, Redis, the disk (`df -h`) and the files in `nginx/`. For HTTP errors, see [the TLS runbook](tls.md#when-something-breaks).

A rollback replaces the containers of the failed release, and their logs go with them. The workflow log is then all that is left, so reproduce the fault on your computer with the same image.

## Replace the CI SSH key

When: the key may have leaked, or you lost track of who has it. It is effectively root on the server, because `deploy` is in the `docker` group.

**If it leaked, do step 4 first.** Deploys stop until the new key is in place, and that is fine. Then look for keys you do not know in `authorized_keys`, and treat the secrets in `.env` as leaked too.

### 1. Create the new key

On your computer. The date in the comment tells the keys apart:
```bash
ssh-keygen -t ed25519 -f ~/.ssh/tsekh_ci -N "" -C "tsekh-ci-<YYYY-MM>"
```

### 2. Add it to the server

Keep another SSH session open until the test passes. On your computer:
```bash
printf '\nrestrict %s\n' "$(cat ~/.ssh/tsekh_ci.pub)" |
  ssh -p 2222 deploy@<SERVER_IP> 'cp -p ~/.ssh/authorized_keys ~/.ssh/authorized_keys.bak && cat >> ~/.ssh/authorized_keys'
```
The first `\n` keeps the new key off the end of your own key's line, which would break your login.

Test both keys by name. Without `-i` and `IdentitiesOnly`, your key agent may offer the wrong key and hide a problem:
```bash
ssh -F /dev/null -i ~/.ssh/<YOUR_KEY> -o IdentitiesOnly=yes -p 2222 deploy@<SERVER_IP> 'echo my key works'
ssh -F /dev/null -i ~/.ssh/tsekh_ci -o IdentitiesOnly=yes -p 2222 deploy@<SERVER_IP> 'echo ci key works'
```
Undo (on the server): `cp -p ~/.ssh/authorized_keys.bak ~/.ssh/authorized_keys`

### 3. Give it to GitHub

On your computer, in the repository. The second command runs the latest release again, as a test:
```bash
gh secret set DEPLOY_SSH_KEY --env production < ~/.ssh/tsekh_ci
gh run rerun <RUN_ID>
```
Use the `<RUN_ID>` of the **latest** run on `main`: an older one would deploy an older release.
Expected: `deploy` succeeds. The SHA is the same, so `.env` does not change.

### 4. Remove the old key

On the server. The first CI key has the comment `tsekh-ci-deploy`:
```bash
ssh-keygen -lf ~/.ssh/authorized_keys
cp -p ~/.ssh/authorized_keys ~/.ssh/authorized_keys.bak
sed -i '/ <OLD_COMMENT>$/d' ~/.ssh/authorized_keys
ssh-keygen -lf ~/.ssh/authorized_keys
```
Expected: the second list is the same as the first, without the old CI key. Test your own login again before you close the session.

### 5. Delete your copy

On your computer:
```bash
rm ~/.ssh/tsekh_ci ~/.ssh/tsekh_ci.pub
```
If it stays in `~/.ssh`, your key agent may use it for your own logins. They then fail with `PTY allocation request failed`, because `restrict` allows no terminal.

## Replace the Telegram token

Send `/revoke` to `@BotFather` in Telegram and choose the bot. Then, on your computer, in the repository:
```bash
read -rs TG_TOKEN
printf '%s' "$TG_TOKEN" | gh secret set TELEGRAM_BOT_TOKEN --env alerts
unset TG_TOKEN
```
`read -rs` keeps the token off the screen and out of the shell history.

## New server

Do [server-setup.md](server-setup.md), [domain-dns.md](domain-dns.md) and [tls.md](tls.md) first. The workflow then needs three more things:

1. **The scripts folder.** On the server: `install -d /opt/tsekh/scripts`. Without it, `scp` creates a file with that name.
2. **The new host key.** On your computer, in the repository. Read it through a login you already trust, not with `ssh-keyscan`, which accepts whoever answers:
   ```bash
   ssh -p 2222 deploy@<SERVER_IP> 'cat /etc/ssh/ssh_host_ed25519_key.pub' |
     awk '{print "[office.tsekh.app]:2222", $1, $2}' |
     gh variable set DEPLOY_KNOWN_HOSTS --env production
   ```
3. **A CI key.** Steps 1, 2, 3 and 5 of [Replace the CI SSH key](#replace-the-ci-ssh-key).
