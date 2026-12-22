#!/usr/bin/env bash
# Read-only check of the server hardening from outside and over SSH.
# Run from your laptop: ./verify-server.sh <SERVER_IP> [DOMAIN]
# Changes nothing on the server. Prints only PASS/FAIL/SKIP lines, never keys or config.
# Needs: bash, ssh, nc (nmap is used for the port scan when installed).
# Exit status: 0 = no FAIL, 1 = at least one FAIL, 2 = usage error.

set -u

usage() {
  cat >&2 <<'EOF'
Usage: verify-server.sh <SERVER_IP> [DOMAIN]

  SERVER_IP  address of the server (IPv4 or IPv6)
  DOMAIN     optional, e.g. example.com; also checks that office.<DOMAIN> resolves to SERVER_IP

Uses your default SSH key or agent to log in as "deploy". Read-only.
EOF
  exit 2
}

[ $# -ge 1 ] && [ $# -le 2 ] || usage
IP=$1
DOMAIN=${2:-}
case $IP in
  '' | -* | *[!A-Za-z0-9.:]*) echo "Invalid SERVER_IP: $IP" >&2; usage ;;
esac
case $DOMAIN in
  -* | *[!A-Za-z0-9.-]*) echo "Invalid DOMAIN: $DOMAIN" >&2; usage ;;
esac

SSH_USER=deploy
FAILS=0
SKIPS=0

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s%s\n' "$1" "${2:+ ($2)}"; FAILS=$((FAILS + 1)); }
skip() { printf 'SKIP  %s%s\n' "$1" "${2:+ ($2)}"; SKIPS=$((SKIPS + 1)); }

SSH_BASE=(ssh -o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new -o LogLevel=ERROR)

# ssh_try <port> <user> [extra ssh options...] -> stdout+stderr of "true" on the server
ssh_try() {
  local port=$1 user=$2
  shift 2
  "${SSH_BASE[@]}" -p "$port" "$@" "${user}@${IP}" true 2>&1
}

echo "Checking ${IP} (read-only)"

# --- SSH access ---------------------------------------------------------
out=$(ssh_try 2222 root -o PreferredAuthentications=publickey)
rc=$?
if [ $rc -eq 0 ]; then
  fail "root SSH login refused" "root logged in"
elif grep -q 'Permission denied' <<<"$out"; then
  pass "root SSH login refused"
else
  fail "root SSH login refused" "no answer from sshd on 2222, cannot tell"
fi

out=$(ssh_try 2222 "$SSH_USER" -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive)
rc=$?
if [ $rc -eq 0 ]; then
  fail "password login refused" "login without a key worked"
elif grep -q 'Permission denied' <<<"$out"; then
  # The server lists the methods it still accepts; password or keyboard-interactive means it is on.
  if grep -Eq 'Permission denied \(.*(password|keyboard-interactive)' <<<"$out"; then
    fail "password login refused" "server offers password authentication"
  else
    pass "password login refused"
  fi
else
  fail "password login refused" "no answer from sshd on 2222, cannot tell"
fi

if ssh_try 22 "$SSH_USER" >/dev/null; then
  pass "${SSH_USER} key login on port 22"
else
  fail "${SSH_USER} key login on port 22" "if your home network blocks port 22, rerun from a hotspot"
fi

if ssh_try 2222 "$SSH_USER" >/dev/null; then
  pass "${SSH_USER} key login on port 2222"
  SSH_OK=1
else
  fail "${SSH_USER} key login on port 2222"
  SSH_OK=0
fi

# --- Ports --------------------------------------------------------------
port_open() { nc -z -w2 "$IP" "$1" >/dev/null 2>&1; }

for p in 22 2222; do
  if port_open "$p"; then pass "port $p reachable"; else fail "port $p reachable" "closed or filtered"; fi
done
for p in 80 443; do
  # Allowed by ufw, but nothing listens until Nginx is up (Day 3), so a closed port is not a failure.
  if port_open "$p"; then pass "port $p reachable"; else skip "port $p reachable" "nothing listening yet, expected before Nginx"; fi
done

if command -v nmap >/dev/null 2>&1; then
  extra=$(nmap -Pn -T4 --open -oG - "$IP" 2>/dev/null | grep -o '[0-9]*/open' | cut -d/ -f1 | grep -vxE '22|2222|80|443' | tr '\n' ' ')
  scan="nmap top 1000 ports"
else
  extra=""
  for p in 21 23 25 53 110 111 139 143 445 2375 2376 3000 3306 5000 5432 5555 6379 8000 8080 8443 9000 9090 9100 15672; do
    port_open "$p" && extra="$extra$p "
  done
  scan="nc on 24 common ports"
fi
if [ -z "$extra" ]; then
  pass "no ports open besides 22, 2222, 80, 443 ($scan)"
else
  fail "no ports open besides 22, 2222, 80, 443 ($scan)" "open: ${extra% }"
fi

# --- Server state over SSH (one connection, read-only commands) --------------
if [ "$SSH_OK" -eq 1 ]; then
  state=$("${SSH_BASE[@]}" -p 2222 "${SSH_USER}@${IP}" 'bash -s' 2>/dev/null <<'REMOTE'
printf 'ufw=%s\n' "$(sudo -n ufw status 2>/dev/null | head -n 1)"
printf 'f2b=%s\n' "$(systemctl is-active fail2ban 2>/dev/null)"
printf 'uu=%s\n' "$(apt-config dump 2>/dev/null | grep -c 'APT::Periodic::Unattended-Upgrade "1"')"
printf 'swap=%s\n' "$(swapon --noheadings --show=NAME 2>/dev/null | wc -l)"
printf 'dockerlog=%s\n' "$(grep -c -E '"max-size"|"max-file"' /etc/docker/daemon.json 2>/dev/null)"
printf 'tz=%s\n' "$(timedatectl show -p Timezone --value 2>/dev/null)"
REMOTE
  )
  get() { sed -n "s/^$1=//p" <<<"$state" | head -n 1; }

  v=$(get ufw)
  if [ "$v" = "Status: active" ]; then pass "ufw active"
  elif [ -z "$v" ]; then skip "ufw active" "needs passwordless sudo for 'ufw status'"
  else fail "ufw active" "$v"; fi

  v=$(get f2b)
  if [ "$v" = "active" ]; then pass "fail2ban running"; else fail "fail2ban running" "state: ${v:-unknown}"; fi

  v=$(get uu)
  if [ "${v:-0}" -ge 1 ] 2>/dev/null; then pass "unattended-upgrades enabled"; else fail "unattended-upgrades enabled"; fi

  v=$(get swap)
  if [ "${v:-0}" -ge 1 ] 2>/dev/null; then pass "swap present"; else fail "swap present"; fi

  v=$(get dockerlog)
  if [ "${v:-0}" -ge 2 ] 2>/dev/null; then pass "docker log options set (max-size, max-file)"; else fail "docker log options set (max-size, max-file)"; fi

  v=$(get tz)
  if [ "$v" = "Europe/Kyiv" ]; then pass "time zone Europe/Kyiv"; else fail "time zone Europe/Kyiv" "is: ${v:-unknown}"; fi
else
  for c in "ufw active" "fail2ban running" "unattended-upgrades enabled" "swap present" "docker log options set" "time zone Europe/Kyiv"; do
    skip "$c" "no SSH login on 2222"
  done
fi

# --- DNS (only when a domain was given) -----------------------------------
if [ -n "$DOMAIN" ]; then
  if getent ahosts "office.${DOMAIN}" | awk '{print $1}' | grep -qxF "$IP"; then
    pass "office.${DOMAIN} resolves to ${IP}"
  else
    fail "office.${DOMAIN} resolves to ${IP}" "see docs/runbook/domain-dns.md"
  fi
else
  skip "office.<DOMAIN> resolves to the server" "no DOMAIN argument"
fi

echo
if [ "$FAILS" -eq 0 ]; then
  echo "Result: no FAIL (${SKIPS} skipped)"
  exit 0
fi
echo "Result: ${FAILS} FAIL (${SKIPS} skipped)"
exit 1
