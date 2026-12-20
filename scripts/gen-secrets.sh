#!/usr/bin/env bash
# Creates .env from .env.example with strong random passwords and JWT secret filled in.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -f .env ]]; then echo ".env already exists, not overwriting"; exit 1; fi
rand() { openssl rand -base64 64 | tr -d '/+=\n' | cut -c1-"$1"; }
sed -e "s|^MYSQL_ROOT_PASSWORD=.*|MYSQL_ROOT_PASSWORD=$(rand 40)|" \
    -e "s|^DB_PASSWORD=.*|DB_PASSWORD=$(rand 40)|" \
    -e "s|^JWT_SECRET=.*|JWT_SECRET=$(rand 64)|" \
    -e "s|^OWNER_PASSWORD=.*|OWNER_PASSWORD=$(rand 16)|" \
    -e "s|^GRAFANA_ADMIN_PASSWORD=.*|GRAFANA_ADMIN_PASSWORD=$(rand 20)|" \
    .env.example > .env
chmod 600 .env
echo ".env created. Now set DOMAIN, LETSENCRYPT_EMAIL, OWNER_MOBILE and the provider keys."
grep '^OWNER_PASSWORD=' .env
