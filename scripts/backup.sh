#!/usr/bin/env bash
# Consistent MySQL backup (no table locks) into ./backups, keeps the last 14 days.
# Cron example (daily 02:30):  30 2 * * * cd /opt/edids && ./scripts/backup.sh >> backups/backup.log 2>&1
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p backups
FILE="backups/edids_$(date +%Y%m%d_%H%M%S).sql.gz"
docker compose exec -T mysql sh -c \
  'exec mysqldump -uroot -p"$MYSQL_ROOT_PASSWORD" --single-transaction --routines --triggers --source-data=2 "$MYSQL_DATABASE"' \
  | gzip -9 > "$FILE"
gzip -t "$FILE"
# keep 14 days of backups
find backups -maxdepth 1 -name 'edids_*.sql.gz' -mtime +14 -delete
echo "$(date -Is) backup ok: $FILE ($(du -h "$FILE" | cut -f1))"
# Optional off-site copy, e.g.:  rclone copy "$FILE" remote:edids-backups/
