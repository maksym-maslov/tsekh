# Day 4: scan, deploy, roll back

**Goal:** a merge to `main` reaches production by itself, and a bad release puts the previous one back and says so in Telegram.

**Done when:** a merge is live in under 10 minutes; a broken build rolls itself back.

**Starting point:** day 3 is merged, `main` is clean and green, and `/readyz` in production answers 200. Images are pushed to GHCR without a scan. There is no GitHub Environment yet, and deploys are manual.

## Tasks

Each task is one branch and one PR, merged before the next starts. The scripts come before the workflow, so each piece is proven by hand first.

- [x] **1. Trivy scan** · `day4/trivy-scan` · Maksym
  Done when: the current images pass, an image with a known critical finding stops the workflow, and a failed scan cannot lead to a deploy.
- [x] **2. Deploy script** · `day4/deploy-script` · Maksym
  On the server, takes a commit SHA: pull, migrate in a one-off container, start, poll `/readyz` for 60 s.
  Done when: run by hand, it deploys a chosen SHA, and exits non-zero if the pull, migration or readiness check fails.
- [x] **3. Automatic rollback** · `day4/rollback` · Maksym
  Needs: task 2 merged
  Done when: in a separate Compose project on the laptop, a release that never becomes ready ends with the previous SHA running and a non-zero exit.
- [x] **4. Deploy job** · `day4/deploy-job` · Maksym
  Needs: tasks 1 and 3 merged. Uses the `production` environment, a new SSH key only for CI, a pinned host key, and one deploy at a time.
  Done when: a merge is live in under 10 minutes with no manual step.
- [x] **5. Telegram notice** · `day4/telegram-notice` · Maksym
  Needs: task 4 merged
  Done when: a failed deploy sends a message with the SHA and a link to the run, and no token appears in the logs.
- [x] **6. Deploy runbook** · `day4/deploy-runbook` · Claude drafts, Maksym approves
  Covers normal deploy, manual rollback, key rotation and failure symptoms. Also updates `CLAUDE.md`, the deploy README and the plan's status line.
  Done when: Maksym has done a manual rollback from the runbook alone, and both "Done when" checks for the day are recorded.

## Notes

### Open decisions

- Task 1: scan before the push or after it, and what to do with criticals that have no fix yet.
- Task 2: where the current and previous SHA are kept, given that `.env` holds `IMAGE_TAG` next to the secrets.
- Task 4: how the job connects to the publish workflow, and how files reach `/opt/tsekh`.
- Task 4: how to prove rollback in production: merge a deliberately broken commit and revert it, or start a manual run with a broken image.

### Traps to test for

- `/readyz` does not say which version answered, so an old container can make a failed deploy look good. It also says nothing about `worker` and `scheduler`.
- Nginx files are bind-mounted: changing them does not recreate the container, and rolling back only the image tag does not restore them or the Compose file.
- Rollback leaves the new migrations in place, so the previous release must work with the new schema.
- `deploy` is in the `docker` group, so the CI key is effectively root on the server.

Break-it drills come after task 6. Backups, Sentry and UptimeRobot stay on day 5.

### Decisions made

- Task 1: build, scan, then push; ignore criticals that have no fix yet.
- The first scan found that `nginx-unprivileged:1.30` was last built on 19 Oct with a fixable critical and Nginx 1.30.6, which has known holes that Trivy does not report on Debian. `fix/frontend-base-cve` moves to the official `nginx:1.30` and sets up UID 101 in our Dockerfile. It must be merged before the scan.
- Task 1 proof: with the old base image, the frontend scan failed and its push was skipped, while the backend was published ([red run](https://github.com/maksym-maslov/tsekh/actions/runs/51559957197)). So GHCR can hold half a release, and the deploy must need both jobs and pull both images first (tasks 2 and 4).
- Task 2: the current and previous SHA live in `.env` as `IMAGE_TAG` and `PREVIOUS_IMAGE_TAG`. The script writes them last, so `.env` always names the last release that passed every check, and a repeated deploy keeps the previous SHA.
- Task 2: the script polls `/readyz` through Nginx, then checks the image, state and restart count of `api`, `nginx`, `worker` and `scheduler`.
- Task 2 proof: on the laptop, a missing image, a failed migration, a stopped Redis, a crashing `worker` and an old image each gave a non-zero exit. On the server, the script moved production from `a5474ca` to `dc4231d`, which also brought in the official Nginx image. After a failure past `up`, the new containers keep running until task 3 adds the rollback.
- Task 3: an `EXIT` trap in `deploy.sh` starts the rollback, because `ERR` does not fire on the script's own `exit 1`. It is on only between `up` and the end of the checks, so a failed pull or migration leaves the running app containers alone.
- Task 3: the rollback target is `IMAGE_TAG` from `.env`, the last release that passed every check. `PREVIOUS_IMAGE_TAG` is for a manual rollback. A failed deploy of the SHA already in `.env` does not roll back, because there is no other release to go back to.
- Task 3: the rollback runs the same full checks as a deploy, and every failed deploy exits non-zero, rolled back or not.
- Task 3 proof, on the laptop: with Redis stopped, and with a `worker` that crashed only in the new release, the old SHA came back, `.env` did not change and the exit was 1. With `/readyz` unreachable, the rollback failed too and the script stopped with 1, without a loop. A missing image exited 1 with no rollback.
- Task 4: `deploy` is a second job in `publish-images.yml` with `needs: publish`, so it runs only when both images are pushed. The workflow's `concurrency` group already covers it: one deploy at a time, and a running one is never cancelled.
- Task 4: the job copies the Compose file, `nginx/` and `deploy.sh` with `scp` before each deploy. A rollback does not restore them, so a bad Nginx config could break the old release too; a config check before `up` is still to do.
- Task 4: the CI key has `restrict` in `authorized_keys` and is stored in the `production` environment, which accepts only `main`. The host key was read through a trusted login, not with `ssh-keyscan`, which trusts whoever answers.
- Task 4: rollback in production will be proven by merging a deliberately broken commit and reverting it, after task 5, so the same failure also tests the Telegram message.
- Task 4 rehearsal: the job's `scp` and `ssh` commands, run from the laptop with the CI key, moved production from `dc4231d` to `646b19c`.
- Task 4 proof: the merge of #24 went live by itself in 1 min 50 s, from the push to the end of the deploy job, and moved production from `646b19c` to `0fa8e3d` ([run](https://github.com/maksym-maslov/tsekh/actions/runs/51943662708)).
- Task 5: `notify` is a separate job, so it also reports a failed build or scan, when `deploy` never starts. It runs whenever `publish` or `deploy` ends in anything but `success`, because GitHub cancels a job that times out and `failure()` may not cover that.
- Task 5: the message is sent with `curl` to a private chat. The bot token and chat ID are in their own environment, `alerts`, which accepts only `main`, so notices do not show up as production deploys. Telegram's answer is thrown away, because it holds personal details and the logs are public.
- Task 5: a test message from the laptop arrived, and a wrong token gave exit code 22.
- Tasks 3 and 5, proof in production: #26 replaced the image's `celery` command with `false`. The container check found `worker` restarting 10 seconds after its start, `ae82153` was running and checked again 12 seconds later, and `.env` did not change. Telegram got the SHA and the link ([run](https://github.com/maksym-maslov/tsekh/actions/runs/51959236883)). The revert, #27, deployed by itself.
- Task 6 proof: Maksym followed "Manual rollback" in the runbook on the server and then returned to the current release. Both runs exited 0, and production ended on `0d48fbc` with `ae82153` as the previous release.
- Day 4 is done: a merge was live in 1 min 50 s (#24), and a broken build rolled itself back (#26).
- Fixed before day 5: `deploy.sh` runs `nginx -t` in a one-off container after the pull and before the migration. On the laptop, a typo in `http.conf` or `https.conf` gave exit 1, and a good config gave 0. The bad files stay on the server after a failed check, so the runbook says to put the old ones back.
