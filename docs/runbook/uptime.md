# Uptime alert

UptimeRobot checks `https://office.tsekh.app/healthz` from outside the server every 5 minutes. It sends an email when the site goes down and another when it is back. Its free plan has no Telegram.

## What it sees

| What is broken | Alert? |
|---|---|
| The server, the network, DNS, Nginx or `api` | Yes |
| Postgres or Redis | **No.** `/healthz` does not touch them; `/readyz` does |
| `worker` or `scheduler` | **No** |

The start page `/` is not a useful check: Nginx serves it by itself, so it answers 200 even when `api` is stopped.

## Set it up

In UptimeRobot, on the free plan:

1. Confirm your email as an alert contact.
2. Create an HTTP(s) monitor: name `tsekh office`, URL `https://office.tsekh.app/healthz`, interval 5 minutes, notify by email.
3. In Gmail, add a filter for `alert@uptimerobot.com` that never sends it to spam.

Undo: pause or delete the monitor.

## When the "down" email comes

On your computer:
```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://office.tsekh.app/healthz
curl -sS https://office.tsekh.app/readyz; echo
```

| What you see | What it means | First step |
|---|---|---|
| `200` | It is back already, for example after a deploy or a reboot | Check that the "up" email arrives |
| `502` | Nginx works, `api` does not | `docker compose ps -a api` and its logs, below |
| A timeout or a refused connection | The server, the network or Nginx is down | Try SSH, then the Hetzner Console |
| `Could not resolve host` | DNS | [domain-dns.md](domain-dns.md) |
| A certificate error | The certificate has expired or is wrong | [tls.md](tls.md#when-something-breaks) |

On the server:
```bash
cd /opt/tsekh
export COMPOSE_FILE=compose.prod.yaml
docker compose ps -a
docker compose logs --tail 50 api nginx
```
If `api` shows `Exited`, someone stopped it: Docker does not restart a container after `docker compose stop`. Start it with `docker compose start api`. If the trouble began with a deploy, see [deploy.md](deploy.md#when-a-deploy-fails).

## Test the alert

This takes the site down for up to about 10 minutes. First check that no deploy is running.

On the server:
```bash
docker compose -f /opt/tsekh/compose.prod.yaml stop api
```
Expected: `/healthz` answers 502, and the "down" email comes at the next check, so within about 5 minutes.

Undo, and the second half of the test:
```bash
docker compose -f /opt/tsekh/compose.prod.yaml start api
```
Expected: `/readyz` says `ok`, and the "up" email comes within about 5 minutes.
