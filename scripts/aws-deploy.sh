#!/usr/bin/env bash
# Puts the committed code and the built web app on an Ubuntu server over SSH. Run it through `make aws`.
# IP          server address (remembered after the first run)
# KEY         SSH key file (default: farm2home*.pem from the Windows Downloads folder)
# APP_DOMAIN  own domain that points to the server (default: the free name 1-2-3-4.sslip.io)
set -euo pipefail
cd "$(dirname "$0")/.."

saved=.aws-server
IP="${IP:-$(sed -n 's/^IP=//p' "$saved" 2>/dev/null || true)}"
[[ "$IP" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "Give the server address: make aws IP=1.2.3.4"; exit 1; }
DOMAIN="${APP_DOMAIN:-}"
if [[ -z "$DOMAIN" ]] && grep -qx "IP=$IP" "$saved" 2>/dev/null; then DOMAIN=$(sed -n 's/^DOMAIN=//p' "$saved"); fi
DOMAIN="${DOMAIN:-${IP//./-}.sslip.io}"
[[ "$DOMAIN" =~ ^[A-Za-z0-9.-]+$ ]] || { echo "Wrong domain: $DOMAIN"; exit 1; }

# SSH refuses keys that everyone can read, and files on /mnt/c always look like that: keep a private copy
key="$HOME/.ssh/farm2home.pem"
if [[ -z "${KEY:-}" && ! -f "$key" ]]; then KEY=$(ls -t /mnt/c/Users/*/Downloads/farm2home*.pem 2>/dev/null | head -1 || true); fi
if [[ -n "${KEY:-}" ]]; then mkdir -p "$HOME/.ssh"; install -m 600 "$KEY" "$key"; fi
[[ -f "$key" ]] || { echo "SSH key not found. Download farm2home.pem from AWS, or run: make aws IP=$IP KEY=/path/key.pem"; exit 1; }
[[ -f apps/app/build/web/index.html ]] || { echo "Build the web app first: make aws"; exit 1; }
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || echo "Note: changes that are not committed are not sent."

server="${SSH_USER:-ubuntu}@$IP"
ssh_opts=(-i "$key" -p "${SSH_PORT:-22}" -o StrictHostKeyChecking=accept-new -o ConnectTimeout=15 -o ServerAliveInterval=30)
run() { ssh "${ssh_opts[@]}" "$server" "$@"; }

echo "==> Connecting to $IP"
run true || { echo "Cannot connect. Check the IP, the key, and that port 22 is open in the security group."; exit 1; }
printf 'IP=%s\nDOMAIN=%s\n' "$IP" "$DOMAIN" > "$saved"

echo "==> Sending the code and the app"
run 'sudo mkdir -p /opt/edids && sudo rm -rf /opt/edids/backend/src'
git archive --format=tar HEAD -- . ':!apps' | gzip | run 'sudo tar -xz --no-same-owner -C /opt/edids'
tar -cz -C apps/app/build/web . | run 'sudo find /opt/edids/deploy/web -mindepth 1 ! -name .gitkeep -delete; sudo tar -xz --no-same-owner -C /opt/edids/deploy/web && sudo chmod -R a+rX /opt/edids/deploy/web'

# the admin login is made once, from the laptop's .env
if ! grep -Eq '^ADMIN_EMAIL=.' .env 2>/dev/null && [[ -t 0 ]]; then
  echo "Admin login (only for you). Press Enter to skip."
  read -rp "Admin mobile number: " m
  read -rp "Admin email: " e
  if [[ "$m" =~ ^[6-9][0-9]{9}$ && "$e" == *@*.* ]]; then
    touch .env && chmod 600 .env
    { grep -Ev '^ADMIN_(MOBILE|EMAIL)=' .env || true; printf 'ADMIN_MOBILE=%s\nADMIN_EMAIL=%s\n' "$m" "$e"; } > .env.new
    chmod 600 .env.new && mv .env.new .env
  else
    echo "No admin login made. Run make aws again to add it."
  fi
fi

# these settings go through stdin, so no key shows up in a process list
settings() { grep -E "^($1)=." .env 2>/dev/null || true; }
{ settings 'BREVO_API_KEY|EMAIL_FROM|EMAIL_FROM_NAME|ADMIN_MOBILE|ADMIN_EMAIL|GOOGLE_MAPS_SERVER_KEY|GOOGLE_MAPS_WEB_KEY'; echo "DOMAIN=$DOMAIN"; } | run 'umask 077; cat > ~/edids-always'
settings 'OWNER_EMAIL|OWNER_MOBILE|OWNER_NAME' | run 'umask 077; cat > ~/edids-first'

# commands inside read from /dev/null, or they would swallow the rest of this script
run 'sudo bash -s' <<'REMOTE'
set -euo pipefail
cd /opt/edids
home=$(getent passwd "$SUDO_USER" | cut -d: -f6)
if ! docker compose version >/dev/null 2>&1; then
  echo "==> Preparing the server (first time only)"
  ./scripts/server-setup.sh < /dev/null > /var/log/edids-setup.log 2>&1 || { tail -20 /var/log/edids-setup.log; exit 1; }
fi
put() { # put FILE: copies KEY=value lines into .env
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    grep -v "^${line%%=*}=" .env > .env.new || true
    printf '%s\n' "$line" >> .env.new
    chmod 600 .env.new && mv .env.new .env
  done < "$1"
}
if [[ ! -f .env ]]; then
  ./scripts/gen-secrets.sh > /dev/null
  put "$home/edids-first"
  touch .first-run
fi
put "$home/edids-always"
rm -f "$home/edids-first" "$home/edids-always"
mail=$(sed -n 's/^OWNER_EMAIL=//p' .env); mail=${mail:-$(sed -n 's/^EMAIL_FROM=//p' .env)}
if [[ -n "$mail" ]] && grep -q '^LETSENCRYPT_EMAIL=admin@example.in' .env; then echo "LETSENCRYPT_EMAIL=$mail" > .mail; put .mail; rm .mail; fi

echo "==> Building and starting (the first time takes several minutes)"
./scripts/deploy.sh < /dev/null
echo "==> HTTPS certificate"
./scripts/init-ssl.sh < /dev/null || echo "No certificate yet: check that ports 80 and 443 are open, then run make aws again."
# daily backup at 02:30
echo '30 2 * * * root cd /opt/edids && mkdir -p backups && ./scripts/backup.sh >> backups/backup.log 2>&1' > /etc/cron.d/edids-backup
REMOTE

echo
echo "App: https://$DOMAIN/"
if run 'sudo test -f /opt/edids/.first-run'; then
  echo "Owner login on the server (write it down, do not share it):"
  run "sudo grep -E '^OWNER_(MOBILE|PASSWORD)=' /opt/edids/.env; sudo rm /opt/edids/.first-run"
fi
