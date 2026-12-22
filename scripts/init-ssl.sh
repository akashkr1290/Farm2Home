#!/usr/bin/env bash
# Requests a Let's Encrypt certificate for $DOMAIN (DNS must already point to this server).
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; source .env; set +a
: "${DOMAIN:?DOMAIN missing in .env}" "${LETSENCRYPT_EMAIL:?LETSENCRYPT_EMAIL missing in .env}"

LIVE="deploy/certbot/conf/live/${DOMAIN}"
if [[ -f "$LIVE/fullchain.pem" && ! -f "$LIVE/.self-signed" ]]; then
  echo "A real certificate already exists for ${DOMAIN}"; exit 0
fi

docker compose up -d nginx
# Move the temporary self-signed certificate aside so certbot can create the real one
# (it is already gone when an earlier attempt failed).
docker compose exec -T -e D="${DOMAIN}" nginx sh -c '[ ! -d "/etc/letsencrypt/live/$D" ] || mv "/etc/letsencrypt/live/$D" "/etc/letsencrypt/selfsigned-$D-$(date +%s)"'
docker compose run --rm --entrypoint certbot certbot certonly --webroot -w /var/www/certbot \
  -d "${DOMAIN}" --email "${LETSENCRYPT_EMAIL}" --agree-tos --no-eff-email --non-interactive
docker compose exec -T nginx nginx -s reload
echo "HTTPS is active for https://${DOMAIN}"
