#!/bin/sh
# Starts nginx with a temporary self-signed certificate until Let's Encrypt issues the real one,
# and reloads nginx every 6 hours so renewed certificates are picked up.
set -e
LIVE="/etc/letsencrypt/live/${DOMAIN}"
if [ ! -f "$LIVE/fullchain.pem" ]; then
  echo "edids: no certificate for ${DOMAIN} yet, creating a temporary self-signed one"
  mkdir -p "$LIVE"
  openssl req -x509 -nodes -newkey rsa:2048 -days 2 -subj "/CN=${DOMAIN}" \
    -keyout "$LIVE/privkey.pem" -out "$LIVE/fullchain.pem" >/dev/null 2>&1
  touch "$LIVE/.self-signed"
fi
( while :; do sleep 21600; nginx -s reload; done ) &
