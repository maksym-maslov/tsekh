# First start and TLS

Starts the production stack on a prepared server, gets the Let's Encrypt certificate for `office.tsekh.app` and sets up automatic renewal. Run it by hand, top to bottom.

Before you start:
- [server-setup.md](server-setup.md) is done: Docker works, `deploy` logs in on port 2222, UFW allows 80 and 443.
- [domain-dns.md](domain-dns.md) is done: `office.tsekh.app` points at the server.
- Both images for the commit you want are in GHCR (the `Publish images` workflow passed on `main`).

Placeholders: `<SERVER_IP>` and `<IMAGE_TAG>` (full commit SHA; `git rev-parse origin/main` after a `git fetch`). Never commit real secrets or the server address.

## Never do this

- **`docker compose down -v`**: `-v` deletes the volumes, so the database and the certificate are gone. Plain `down` keeps them.
- **Repeat a failed certificate request.** Let's Encrypt allows 5 failed checks per hour and 5 identical certificates per 7 days ([limits](https://letsencrypt.org/docs/rate-limits/)). Go back to the dry run (step 7).
- **`docker compose config` without `-q`** on a shared screen: it prints the passwords.
- **Add `ports:` to any service except nginx.** Docker bypasses UFW, so a published port is open to the internet.

## How it fits together

| Piece | Job |
|---|---|
| `deploy/nginx/http.conf` | Port 80: the Let's Encrypt challenge, and a redirect to HTTPS |
| `deploy/nginx/https.conf` | Port 443: TLS, the React app, the proxy to `api` |
| `deploy/nginx/40-tsekh-config.sh` | Runs when the nginx container starts. Adds `https.conf` only if Nginx can read the certificate, so the first start works without one |
| Volume `letsencrypt` | Certificates. certbot writes, Nginx reads |
| Volume `certbot-webroot` | Challenge files. certbot writes, Nginx reads |
| `certbot` service | Has the `tools` profile: it never starts with `up`, only with `run` |

certbot runs as UID 101, the same user as Nginx, because the private key is readable only by its owner.

## 1. Check DNS

Why: Let's Encrypt looks the name up in DNS. A wrong address wastes a limited attempt and looks like an Nginx problem.

On your computer:
```bash
dig +short A office.tsekh.app @1.1.1.1
dig +short A office.tsekh.app @8.8.8.8
dig +short AAAA office.tsekh.app @1.1.1.1
```
Expected: `<SERVER_IP>` twice, then nothing (or the server's own IPv6 address).

## 2. Copy the files

On the server:
```bash
sudo install -d -o deploy -g deploy -m 750 /opt/tsekh
```
On your computer, from the repository root, on an up-to-date `main`:
```bash
scp -P 2222 -r deploy/compose.prod.yaml deploy/nginx deploy@<SERVER_IP>:/opt/tsekh/
```
Check (on the server): `ls -l /opt/tsekh /opt/tsekh/nginx`.
Expected: `compose.prod.yaml`, `http.conf`, `https.conf` and an executable `40-tsekh-config.sh` (`-rwx...`). Without the `x`, the script is skipped.

Undo: delete the copies; the originals are in Git.

## 3. Create `.env`

Why: Compose reads the secrets and the image tag from `/opt/tsekh/.env`. It exists only on the server.

On the server:
```bash
cd /opt/tsekh
( umask 077; set -C; cat > .env <<EOF
IMAGE_TAG=<IMAGE_TAG>
DJANGO_SECRET_KEY=$(openssl rand -hex 32)
POSTGRES_PASSWORD=$(openssl rand -hex 32)
EOF
)
nano .env
```
`umask 077` makes the file private. `set -C` refuses to overwrite an existing `.env`: a new password would not match an existing database. Hex values are safe inside `DATABASE_URL`.

In `nano`, add the five backup variables from the password manager: `RESTIC_REPOSITORY`, `RESTIC_PASSWORD`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `HEALTHCHECKS_URL`. Compose stops without them, even for other services. They are explained in [backup.md](backup.md#first-setup-of-the-storage). Also add `SENTRY_DSN`, the DSN of the Sentry project `tsekh-backend`. Without it everything works, but backend errors are not reported.

Check:
```bash
ls -l .env
grep -c '=.' .env
docker compose -f compose.prod.yaml config -q && echo CONFIG_OK
```
Expected: `-rw------- ... deploy deploy`, `9`, `CONFIG_OK`. Save the two new secrets in the password manager.

## 4. Migrate and start

On the server. The `export` lasts until you log out:
```bash
cd /opt/tsekh
export COMPOSE_FILE=compose.prod.yaml
docker compose pull
docker compose run --rm api python manage.py migrate --noinput
docker compose up -d
```
Check, after about 15 seconds:
```bash
docker compose ps
docker compose logs nginx | grep 'mode is' | tail -1
```
Expected: six services `Up`; `api`, `postgres` and `redis` are `(healthy)`; only `nginx` publishes ports (80 and 443). The log says `Unable to read certificates, so HTTP mode is chosen`, which is right at this point.

Undo: `docker compose down` (no `-v`).

## 5. Give the volumes to UID 101

Why: new volumes belong to root, and certbot runs as UID 101. Needed once per new volume.

On the server:
```bash
docker compose run --rm --user root --entrypoint chown certbot 101:101 /etc/letsencrypt /var/www/certbot
docker compose run --rm --entrypoint sh certbot -c 'ls -ld /etc/letsencrypt /var/www/certbot'
```
Expected: both lines show `101 101`.

## 6. Test the challenge path

Why: proves DNS, the firewall, port 80, Nginx and the shared volume in one request, before Let's Encrypt is involved.

On the server:
```bash
docker compose run --rm --entrypoint sh certbot -c 'mkdir -p /var/www/certbot/.well-known/acme-challenge && echo it-works > /var/www/certbot/.well-known/acme-challenge/test'
```
On your computer (use curl: browsers force HTTPS on `.app` domains):
```bash
curl -i http://office.tsekh.app/.well-known/acme-challenge/test
curl -sI http://office.tsekh.app/healthz | grep -iE '^HTTP|^location'
```
Expected: `200` and `it-works`; then `301` to `https://office.tsekh.app/healthz`.

Clean up (on the server):
```bash
docker compose run --rm --entrypoint rm certbot /var/www/certbot/.well-known/acme-challenge/test
```

## 7. Dry run

Why: does the whole check against the Let's Encrypt test service. It saves nothing and has much higher limits, so repeat it until it passes.

On the server:
```bash
docker compose run --rm certbot certonly --webroot -w /var/www/certbot \
  -d office.tsekh.app \
  --work-dir /tmp/work --logs-dir /tmp/logs \
  --non-interactive --agree-tos --register-unsafely-without-email \
  --dry-run
```
Expected: `The dry run was successful.`

## 8. Get the certificate

Only after a successful dry run, and **once**. On the server, the same command without `--dry-run`:
```bash
docker compose run --rm certbot certonly --webroot -w /var/www/certbot \
  -d office.tsekh.app \
  --work-dir /tmp/work --logs-dir /tmp/logs \
  --non-interactive --agree-tos --register-unsafely-without-email
```
Expected: `Successfully received certificate.`

Check from a new container that the certificate really is in the volume:
```bash
docker compose run --rm certbot certificates --work-dir /tmp/work --logs-dir /tmp/logs
```
Expected: `Certificate Name: office.tsekh.app` and about 89 days left.

Restart Nginx. The first certificate needs a restart, because only a start runs the script that adds `https.conf`:
```bash
docker compose restart nginx
sleep 3
docker compose logs nginx | grep 'mode is' | tail -1
```
Expected: `Certificate files are readable, so HTTPS mode is chosen`.

Check from your computer:
```bash
curl -i https://office.tsekh.app/healthz
curl -s https://office.tsekh.app/readyz; echo
```
Expected: `200` with `{"status": "ok"}`; then `database` and `redis` are `ok`. Check the body and not only the status: a wrong route would return the React page, also with 200.

Then run the [SSL Labs test](https://www.ssllabs.com/ssltest/) with "Do not show the results on the boards" ticked. Expected: A or better (A+ on 23 Dec 2026).

## 9. Automatic renewal

Why: the certificate lasts about 90 days. After that, browsers block the site with no way to continue (HSTS and `.app`), while every container still looks healthy.

A systemd timer runs twice a day. `certbot renew` does nothing until the certificate is close to expiring. Nginx is reloaded every time, because it keeps the old certificate in memory until told otherwise; a reload without changes is harmless.

Test the renewal (on the server; saves nothing):
```bash
cd /opt/tsekh
docker compose -f compose.prod.yaml run --rm certbot renew --work-dir /tmp/work --logs-dir /tmp/logs --dry-run
```
Expected: `Congratulations, all simulated renewals succeeded`.

Copy the units (on your computer):
```bash
scp -P 2222 deploy/server/tsekh-cert-renew.service deploy/server/tsekh-cert-renew.timer deploy@<SERVER_IP>:/tmp/
```
Install them and run the job once by hand (on the server):
```bash
sudo install -m 644 /tmp/tsekh-cert-renew.service /tmp/tsekh-cert-renew.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now tsekh-cert-renew.timer
sudo systemctl start tsekh-cert-renew.service
```
Check:
```bash
systemctl status tsekh-cert-renew.service --no-pager | head -8
systemctl list-timers tsekh-cert-renew.timer --no-pager
```
Expected: `inactive (dead)` with `status=0/SUCCESS` (the job has finished), and a `NEXT` time.

Undo:
```bash
sudo systemctl disable --now tsekh-cert-renew.timer
sudo rm /etc/systemd/system/tsekh-cert-renew.service /etc/systemd/system/tsekh-cert-renew.timer
sudo systemctl daemon-reload
```

## 10. Final checks

Reboot (`sudo reboot`), wait a minute and start nothing by hand. From your computer:
```bash
curl -s -w ' %{http_code}\n' https://office.tsekh.app/readyz
./deploy/scripts/verify-server.sh <SERVER_IP> tsekh.app
```
Expected: `200` with everything `ok` (a 502 in the first seconds is normal); ports 80 and 443 `PASS` and no other open ports. Port 22 may `FAIL` from a network that blocks it.

## When something breaks

Start with what the visitor gets, then read the log of the component that sent it:
```bash
cd /opt/tsekh && export COMPOSE_FILE=compose.prod.yaml
docker compose ps
docker compose logs --tail 50 nginx
docker compose logs --tail 50 api
```

| Symptom | Who answers | Likely cause and first step |
|---|---|---|
| No answer on 80 and 443 | nobody | nginx is down. Look for `[emerg]` in its log: one bad path or typo rejects the whole config |
| 80 works, 443 does not | Nginx | HTTP mode. See the next section |
| 400 | Django | Host not accepted: `DJANGO_ALLOWED_HOSTS`, or the `Host` header is missing in `https.conf` |
| 502 | Nginx | `api` is not reachable. `could not be resolved`: the container is not running. `Connection refused`: Gunicorn is not listening yet |
| 503 on `/readyz` | Django | The body names what is down: `database` or `redis` |
| 504 | Nginx | `api` accepted the request but answered too slowly |
| `/admin/` has no design | Nginx or Django | The CSS under `/static/` does not arrive. Check its type: `text/html` means a wrong route |

### HTTP mode although a certificate exists

The script says `Unable to read certificates`. Check the owner; it must be `101`:
```bash
docker compose run --rm --user root --entrypoint ls certbot -lnR /etc/letsencrypt/live /etc/letsencrypt/archive
```
- Another owner: run `docker compose run --rm --user root --entrypoint chown certbot -R 101:101 /etc/letsencrypt`, then restart nginx.
- The owner is right: nginx has not restarted since the files appeared. Run `docker compose restart nginx`.

### The renewal job failed

```bash
systemctl list-timers tsekh-cert-renew.timer --no-pager
sudo journalctl -u tsekh-cert-renew -n 50 --no-pager
```
The old certificate keeps working until it expires, so there is usually time. Repeat the dry run from step 9 and test the challenge path (step 6). To see the dates of the certificate visitors get:
```bash
echo | openssl s_client -connect office.tsekh.app:443 -servername office.tsekh.app 2>/dev/null | openssl x509 -noout -dates
```

### The database is down after `.env` changed

Postgres uses `POSTGRES_PASSWORD` only when it creates an empty database. Put the old password back, or set the new one in the database as well (it asks for the password twice):
```bash
docker compose exec postgres psql -U tsekh -d tsekh -c '\password tsekh'
```
Then run `docker compose up -d`, so the services get the same value.
