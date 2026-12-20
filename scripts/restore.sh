#!/usr/bin/env bash
# Restores a backup created by backup.sh.  Usage: ./scripts/restore.sh backups/edids_YYYYmmdd_HHMMSS.sql.gz
set -euo pipefail
cd "$(dirname "$0")/.."
FILE="${1:?usage: restore.sh <backup.sql.gz>}"
[[ -f "$FILE" ]] || { echo "No such file: $FILE"; exit 1; }
read -r -p "This REPLACES the current database with $FILE. Type 'restore' to continue: " ok
[[ "$ok" == "restore" ]] || { echo "Cancelled"; exit 1; }
docker compose stop backend
gunzip -c "$FILE" | docker compose exec -T mysql sh -c 'exec mysql -uroot -p"$MYSQL_ROOT_PASSWORD" "$MYSQL_DATABASE"'
docker compose start backend
echo "Restore finished"
