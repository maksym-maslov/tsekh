# Domain and DNS

Points `office.<DOMAIN>` (the back office, `office.tsekh.app`) at the server and checks that it worked. Run it by hand, top to bottom.

Placeholders: `<DOMAIN>` (`tsekh.app`), `<SERVER_IP>` (IPv4 of `tsekh-prod`), `<SERVER_IPV6>` (only if you use IPv6). Never commit real values.

## 1. Find the server addresses

Hetzner Cloud console, server `tsekh-prod`, Networking tab. Every server has an IPv4. It also gets an IPv6 /64 network; the server address is the `::1` of that network. Check on the server:
```bash
ip -6 addr show scope global
```
Expected: one `inet6` line when IPv6 is on. No line means no AAAA record.

## 2. Create the records

At the registrar's (or DNS host's) panel for `<DOMAIN>`:

| Type | Name | Value | TTL |
|---|---|---|---|
| A | `office` | `<SERVER_IP>` | 300 |
| AAAA | `office` | `<SERVER_IPV6>` (only if the server answers on IPv6) | 300 |

Why 300 seconds: a wrong value then disappears from caches within five minutes. Once `dig` shows the right answer and HTTPS works, raise the TTL to 3600.

Do not add an AAAA record unless the server really answers on IPv6 (ufw already allows 80 and 443 for IPv6). A dead AAAA breaks the site for visitors and certificate checks that prefer IPv6. Nginx listens only on IPv4 inside its container; Docker accepts the IPv6 connections and passes them on.

Test the AAAA record from a network with working IPv6, for example a phone hotspot:
```bash
curl -6 -s -m 10 -o /dev/null -w '%{http_code}\n' https://www.google.com
curl -6 -s -m 10 -o /dev/null -w '%{http_code}\n' https://office.<DOMAIN>/readyz
```
Expected: `200` twice, once the stack runs. If Google fails, your own network has no working IPv6, and the test says nothing about the server.

If the DNS host is Cloudflare, set the record to "DNS only" (grey cloud). No proxy is planned, and certbot must reach the server directly.

## 3. Check propagation

```bash
dig +short A office.<DOMAIN>
dig +short AAAA office.<DOMAIN>
dig +short A office.<DOMAIN> @1.1.1.1
dig +short A office.<DOMAIN> @8.8.8.8
dig +noall +answer office.<DOMAIN>
```
Expected: the first and the two `@` lines print `<SERVER_IP>`; the AAAA line prints `<SERVER_IPV6>` or nothing if you made none. The last line also shows the remaining TTL (at most 300).

If your own resolver still shows an old or empty answer, the other two resolvers decide whether the record is live. Wait one TTL and ask again. Do not start certbot until all three agree.

## 4. Verify the server

`deploy/scripts/verify-server.sh` is read-only and runs from your laptop (needs `ssh` and `nc`; `nmap` is used if installed):
```bash
./deploy/scripts/verify-server.sh <SERVER_IP>              # hardening checks only
./deploy/scripts/verify-server.sh <SERVER_IP> <DOMAIN>     # plus the DNS check
```
It prints PASS, FAIL or SKIP per check and exits 1 on any FAIL. Without arguments it prints usage and exits 2. It uses your default SSH key as `deploy`; it never prints keys or config.

### What passes when

Once the whole of [server-setup.md](server-setup.md) is done, these pass with no DNS at all:

- root SSH login refused
- password login refused
- `deploy` key login on 2222
- `deploy` key login on 22 (from a network that allows outbound 22, for example a hotspot; from home it FAILs)
- ports 22 and 2222 reachable, and nothing else open
- ufw active (SKIP if `deploy` has no passwordless sudo)
- fail2ban running
- unattended-upgrades enabled
- swap present
- Docker log options set
- time zone Europe/Kyiv

Two results are not final at that point:

- Ports 80 and 443 show SKIP until the production Compose stack (Nginx) runs, because ufw allows them but nothing listens.
- The `office.<DOMAIN> resolves to <SERVER_IP>` check needs the DNS record from step 2 (and the `DOMAIN` argument). It is SKIP without the argument and FAIL until the record has propagated.

The script does not check the GitHub settings (branch protection, secret scanning and push protection). Those are set in the GitHub web UI.
