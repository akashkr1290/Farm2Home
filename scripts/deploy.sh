#!/usr/bin/env bash
# Deploy: backup, rebuild, restart, wait for health.
set -euo pipefail
cd "$(dirname "$0")/.."
if docker compose ps -q mysql | grep -q .; then ./scripts/backup.sh; fi
docker compose build backend nginx
docker compose up -d --remove-orphans
echo -n "Waiting for backend to become healthy"
for _ in $(seq 1 60); do
  status=$(docker inspect -f '{{.State.Health.Status}}' "$(docker compose ps -q backend)" 2>/dev/null || echo starting)
  if [[ "$status" == "healthy" ]]; then echo " ok"; docker image prune -f >/dev/null; exit 0; fi
  echo -n "."; sleep 5
done
echo; echo "Backend did not become healthy. Recent logs:"; docker compose logs --tail=100 backend; exit 1
