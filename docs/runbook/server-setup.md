# Server setup runbook

Takes a fresh Ubuntu 24.04 LTS VPS (Hetzner CX23, 4 GB RAM, server name `tsekh-prod`) to a hardened base. Run it by hand, top to bottom. Config files live in [`deploy/server/`](../../deploy/server/).

Placeholders: `<SERVER_IP>` (server address), `<MY_PUBLIC_KEY>` (one line from your `~/.ssh/id_ed25519.pub`), `<YOUR_IP>` (your own public IP, only to lift a fail2ban ban), `<DOMAIN>` (`tsekh.app`; once DNS points at the server you can use it instead of `<SERVER_IP>`). Never commit real values.

Rules for the whole runbook:
- **Network:** your home network blocks outbound port 22, and port 2222 only exists from step 3 on. Run steps 1 to 4 from a network where port 22 works (a phone hotspot). Step 5 and everything after it use port 2222 and work from home. The port 22 check in step 13 needs the hotspot again.
- Steps 1 to 4 run as `root` (session A). From step 5 on, log in as `deploy` on port 2222 and run `sudo -i`.
- Keep session A open until step 4 is fully checked.
- Commands that say "on your computer" run on your laptop, from the repository root.

## If you lock yourself out

Open the Hetzner Cloud Console, select `tsekh-prod`, click the console icon (web terminal), and log in as `root` with the rescue password: use "Reset root password" in the server's Rescue tab, or boot the rescue system. Then fix `/etc/ssh/sshd_config.d/*.conf` (or delete `20-hardening.conf`), run `sshd -t && systemctl restart ssh`, and try again. A last resort is a rebuild: this runbook starts from a fresh server.

## 1. First login as root

Why: confirm the key works and bring the base system up to date.

On your computer (on the hotspot):
```bash
ssh -p 22 root@<SERVER_IP>
```
On the server:
```bash
apt update && apt full-upgrade -y
```
Check:
```bash
lsb_release -ds && uname -r
```
Expected: `Ubuntu 24.04.x LTS` and a kernel version. If `/var/run/reboot-required` exists (`ls /var/run/reboot-required`), run `reboot` and log in again.

Upload the config files (on your computer, in a second terminal):
```bash
scp -P 22 -r deploy/server root@<SERVER_IP>:/root/server-config
```
Check (on the server): `ls /root/server-config` lists `sshd-10-ports.conf`, `sshd-20-hardening.conf`, `fail2ban-jail.local`, `docker-daemon.json`, `20auto-upgrades`, `52unattended-upgrades-local` and `README.md`.

## 2. Create the `deploy` user

Why: a normal user who logs in by key; root login is turned off in step 4.

```bash
adduser --disabled-password --gecos "" deploy
usermod -aG sudo deploy
passwd deploy
install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
echo "<MY_PUBLIC_KEY>" > /home/deploy/.ssh/authorized_keys
chown deploy:deploy /home/deploy/.ssh/authorized_keys
chmod 600 /home/deploy/.ssh/authorized_keys
```
The password is only for `sudo`; password login over SSH is switched off in step 4. Store it in your password manager. `deploy` joins the `docker` group only after Docker is installed (step 10).

Check (on your computer, new terminal, on the hotspot):
```bash
ssh -t -p 22 deploy@<SERVER_IP> 'id && sudo -v && echo SUDO_OK'
```
(`-t` gives sudo a terminal to read the password from; without it sudo fails with "a terminal is required".)
Expected: `uid=1000(deploy) ... groups=...,27(sudo),...` (no `docker`), then the sudo password prompt, then `SUDO_OK`. If this fails, do not continue.

## 3. sshd: port 2222 next to 22

Why: your home network blocks outbound 22 and GitHub Actions deploys over 22, so sshd must listen on both.

How: Ubuntu 24.04 starts sshd through `ssh.socket`, which listens on 22 only and ignores `Port` lines while it is active. So disable the socket, add a drop-in with both `Port` lines, and **restart** `ssh` (`enable --now` alone did not apply the new port when tested on the real server).

```bash
install -m 644 /root/server-config/sshd-10-ports.conf /etc/ssh/sshd_config.d/10-ports.conf
sshd -t && echo CONFIG_OK
```
Go on only if `CONFIG_OK` printed. Then switch from the socket to the service. The `rm` lines remove drop-ins that tie `ssh.service` to the socket on some images (they may not exist; that is fine):
```bash
systemctl disable --now ssh.socket
rm -f /etc/systemd/system/ssh.service.d/00-socket.conf /etc/systemd/system/ssh.socket.d/addresses.conf
systemctl daemon-reload
systemctl enable ssh
sshd -t && systemctl restart ssh && echo RESTART_OK
```
Expected: `RESTART_OK`. If `sshd -t` fails, nothing is restarted; fix the config in this session first.

Check:
```bash
ss -tlnp | grep sshd
```
Expected: `LISTEN` lines for `0.0.0.0:22`, `0.0.0.0:2222`, `[::]:22` and `[::]:2222`, all owned by `sshd`. Also `systemctl is-enabled ssh` prints `enabled` and `systemctl is-enabled ssh.socket` prints `disabled`.

Test a new login on each port (on your computer, on the hotspot, keep session A open):
```bash
ssh -p 22 deploy@<SERVER_IP> true && echo PORT22_OK
ssh -p 2222 deploy@<SERVER_IP> true && echo PORT2222_OK
```
Expected: both print OK. UFW is still off on a fresh server, so a timeout on 2222 means the config did not apply: recheck `ss -tlnp | grep sshd`.

## 4. sshd: no root, no passwords

Why: only `deploy` can log in, and only by key.

```bash
install -m 644 /root/server-config/sshd-20-hardening.conf /etc/ssh/sshd_config.d/20-hardening.conf
sshd -t && systemctl restart ssh && echo RESTART_OK
```
Expected: `RESTART_OK`. If `sshd -t` reports an error, sshd is not restarted and the old config keeps running; fix the file and run the line again.

Check (on the server):
```bash
sshd -T | grep -iE '^(permitrootlogin|passwordauthentication|allowusers|port) '
```
Expected: `permitrootlogin no`, `passwordauthentication no`, `allowusers deploy`, `port 22`, `port 2222` (case may differ).

Check from a **second** session while session A stays open (on your computer):
```bash
ssh -p 2222 deploy@<SERVER_IP> 'echo DEPLOY_OK'
ssh -p 2222 root@<SERVER_IP> true
ssh -p 2222 -o PubkeyAuthentication=no deploy@<SERVER_IP> true
```
Expected: `DEPLOY_OK`; then `Permission denied (publickey)` for the other two. Only after `DEPLOY_OK` close session A. If `DEPLOY_OK` does not appear, fix it in session A.

## 5. Test port 2222 from the home network

Why: proves the second port works from the network that blocks 22.

Switch your computer back to the home network (not the hotspot), then:
```bash
ssh -p 2222 deploy@<SERVER_IP> 'echo HOME_2222_OK'
```
Expected: `HOME_2222_OK`. If it hangs, your router or ISP may block 2222 too; use the hotspot to continue and sort it out later. Keep port 22 open: GitHub Actions needs it.

From here on, log in with `ssh -p 2222 deploy@<SERVER_IP>` and run `sudo -i`.

## 6. Firewall (UFW)

Why: only SSH (both ports), HTTP and HTTPS reach the server.

Allow SSH before enabling, or you lock yourself out:
```bash
apt install -y ufw
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow 2222/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
```
Check:
```bash
ufw status verbose
```
Expected: `Status: active`, `Default: deny (incoming), allow (outgoing)`, and ALLOW rules for 22/tcp, 2222/tcp, 80/tcp and 443/tcp (plus the same for v6), nothing else. Open a new `ssh -p 2222 deploy@<SERVER_IP> true` to prove SSH still works.

Note: Docker publishes ports by editing iptables directly and bypasses UFW. The production Compose file must publish only 80 and 443.

## 7. fail2ban

Why: ban IPs that guess SSH logins, on both ports.

```bash
apt install -y fail2ban python3-systemd
install -m 644 /root/server-config/fail2ban-jail.local /etc/fail2ban/jail.local
systemctl enable fail2ban
systemctl restart fail2ban
```
Check:
```bash
fail2ban-client status sshd
fail2ban-client get sshd actions
```
Expected: `Status for the jail: sshd` with `Currently banned: 0`, and the action list shows `iptables-multiport` (set in `jail.local`). The `f2b-sshd` iptables chain may only appear at the first ban, so its absence on a fresh server is not an error.

Functional check (optional), on your computer, once:
```bash
ssh -p 2222 nobody@<SERVER_IP> true
```
Expected: `Permission denied (publickey)` at once, with no password prompt (step 4 allows only `deploy`, by key). sshd still logs the attempt as "not listed in AllowUsers", so a few seconds later `fail2ban-client status sshd` on the server shows `Total failed:` of at least 1. Do not repeat it 5 times from your own IP. If you ban yourself, lift it from the Hetzner console: `fail2ban-client set sshd unbanip <YOUR_IP>`.

## 8. Automatic security updates

Why: Ubuntu security patches install themselves, and the server reboots at 04:30 Kyiv time when a patch needs it.

Only Ubuntu's default origins are used. Docker Engine (step 10) is updated by hand, because a daemon restart restarts every container.

```bash
apt install -y unattended-upgrades
install -m 644 /root/server-config/20auto-upgrades /etc/apt/apt.conf.d/20auto-upgrades
install -m 644 /root/server-config/52unattended-upgrades-local /etc/apt/apt.conf.d/52unattended-upgrades-local
```
Check:
```bash
apt-config dump | grep -E 'Automatic-Reboot|Periodic::(Update-Package-Lists|Unattended-Upgrade)'
unattended-upgrade --dry-run --debug 2>&1 | tail -n 3
```
Expected: `Unattended-Upgrade::Automatic-Reboot "true";`, `Unattended-Upgrade::Automatic-Reboot-Time "04:30";`, and both `APT::Periodic` values `"1"`. The dry run ends without a Python error (typically `No packages found that can be upgraded unattended and no pending auto-removals`).

## 9. Swap file (2 GB)

Why: 4 GB RAM is tight for Postgres, Redis and the app, so swap absorbs spikes instead of the OOM killer.

First run `swapon --show`. If it already lists `/swapfile`, skip the first four lines below (the rest is safe to repeat). If it lists any other swap, stop and look before adding a second one.
```bash
fallocate -l 2G /swapfile
chmod 600 /swapfile
mkswap /swapfile
swapon /swapfile
grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
echo 'vm.swappiness=10' > /etc/sysctl.d/99-swap.conf
sysctl --system
```
Check:
```bash
swapon --show && free -h | grep Swap && sysctl vm.swappiness
```
Expected: `/swapfile file 2G ...`, a `Swap:` line with `2.0Gi` total, and `vm.swappiness = 10`.

## 10. Docker Engine and Compose plugin

Why: the runtime for all services, installed from Docker's own apt repository.

```bash
apt install -y ca-certificates curl
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
tee /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
EOF
apt update
apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```
Check:
```bash
docker --version && docker compose version && apt-cache policy docker-ce | grep -m1 download.docker.com
systemctl is-active docker
apt-config dump | grep -ci docker
```
Expected: `Docker version 2x.x.x`, `Docker Compose version v2.x.x`, an apt line that mentions `download.docker.com`, `active`, and `0` (unattended-upgrades has no Docker origin).

To update Docker later, pick a quiet moment and run `apt update && apt install --only-upgrade docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`.

Only now give `deploy` access (a docker-group member is effectively root, so only this one user gets it):
```bash
usermod -aG docker deploy
```
Check:
```bash
id deploy
```
Expected: the group list now includes `docker`. The change applies at the next login of `deploy`.

## 11. Docker log rotation (10 MB x 3)

Why: container logs can never fill the disk.

The setting applies to containers created after the restart:
```bash
install -m 644 /root/server-config/docker-daemon.json /etc/docker/daemon.json
systemctl restart docker
```
Check:
```bash
docker info --format '{{.LoggingDriver}}'
docker run -d --rm --name logtest alpine sleep 30
docker inspect logtest --format '{{json .HostConfig.LogConfig}}'
docker rm -f logtest
```
Expected: `json-file`, then `{"Type":"json-file","Config":{"max-file":"3","max-size":"10m"}}`.

## 12. Time zone

Why: logs, cron and the 04:30 reboot (step 8) use Kyiv time.

```bash
timedatectl set-timezone Europe/Kyiv
```
Check:
```bash
timedatectl | grep "Time zone"
```
Expected: `Time zone: Europe/Kyiv (EET, +0200)` (or `EEST, +0300` in summer).

## 13. Final checks

Why: prove the whole setup works from outside and survives a reboot.

Log out of everything. From your computer on the home network:
```bash
ssh -p 2222 deploy@<SERVER_IP> 'docker ps && echo DOCKER_OK'
ssh -p 2222 root@<SERVER_IP> true
```
Expected: `DOCKER_OK` (an empty container list above it), then `Permission denied (publickey)` for root.

From your computer on the hotspot (port 22, the one GitHub Actions uses):
```bash
ssh -p 22 deploy@<SERVER_IP> 'echo OK_22'
```
Expected: `OK_22`.

On the server (`sudo -i`):
```bash
ss -tlnp | grep sshd; ufw status | head -n 1; systemctl is-active fail2ban docker; swapon --show --noheadings; timedatectl show -p Timezone --value
```
Expected: sshd on 22 and 2222; `Status: active`; `active` twice; the swap file; `Europe/Kyiv`.

Finally reboot once (`reboot`) and repeat the three SSH commands after a minute. This proves `ssh` (not the socket), fail2ban, Docker and swap come back on their own. If SSH does not return, use the Hetzner console (see the top of this page).

Clean up: `rm -r /root/server-config` (it holds no secrets, but it is no longer needed).

## Rebuilding on the same IP

Why: a rebuilt server (or a new one that got the old IP) has new SSH host keys. Your laptop still remembers the old ones and refuses to connect with `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!`. That is the protection working. Do not silence it with `StrictHostKeyChecking=no`: remove the old entries, then check the new key yourself before you trust it.

1. Remove the old entries (on your computer). Port 22 is stored as the bare address and port 2222 as `[address]:2222`, so run both:
   ```bash
   ssh-keygen -R <SERVER_IP>
   ssh-keygen -R "[<SERVER_IP>]:2222"
   ```
   Expected: `Host ... found: line N` and `Updated` for each. "not found" for 2222 is fine on a first rebuild before step 3. If the domain name was used to connect, also run `ssh-keygen -R office.<DOMAIN>`.

2. Read the real fingerprint from the Hetzner Console. Open the Cloud Console, select `tsekh-prod`, click the console icon (web terminal), log in as `root` (use "Reset root password" in the Rescue tab if the server has no password yet), and run:
   ```bash
   ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
   ```
   Expected: one line like `256 SHA256:<FINGERPRINT> root@tsekh-prod (ED25519)`. The console is a separate path from SSH, so a man in the middle cannot fake it.

3. Connect once and compare (on your computer, from a network that allows port 22):
   ```bash
   ssh -p 22 -o VisualHostKey=no root@<SERVER_IP>
   ```
   The prompt shows `ED25519 key fingerprint is SHA256:<FINGERPRINT>`. Answer `yes` only if it is identical to step 2, character by character. If it differs, answer `no` and stop: something is between you and the server.

4. Port 2222 has its own entry but the same key (sshd uses the same host keys on both ports), so after step 3 connect once there too and expect the same fingerprint:
   ```bash
   ssh -p 2222 deploy@<SERVER_IP> true
   ```
   Until step 3 of this runbook has run on the new server, port 2222 does not exist yet; skip this and come back to it.

Do not run `deploy/scripts/verify-server.sh` before these steps: it uses `StrictHostKeyChecking=accept-new`, which stores an unknown key without asking. After `ssh-keygen -R` it would trust whatever answers first.
