#!/usr/bin/env bash
set -euo pipefail

# Safe database restore from a .sql.gz dump produced by backup-db.sh.
# Usage: bash scripts/restore-db.sh /path/to/peelpage-db-YYYYMMDDTHHMMSSZ.sql.gz --confirm-overwrite

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

DUMP_FILE="${1:-}"
CONFIRM="${2:-}"

if [[ -z "${DUMP_FILE}" || ! -f "${DUMP_FILE}" ]]; then
  echo "Usage: bash scripts/restore-db.sh <backup.sql.gz> --confirm-overwrite" >&2
  exit 1
fi

if [[ "${CONFIRM}" != "--confirm-overwrite" ]]; then
  echo "Refusing to overwrite live database without --confirm-overwrite." >&2
  exit 1
fi

gzip -t "${DUMP_FILE}"

echo "==> Taking pre-restore safety backup first"
bash "${SCRIPT_DIR}/backup-db.sh"

echo "==> Stopping API consumers before restore"
cd "${INFRA_DIR}"
docker compose stop auth rest storage functions

echo "==> Restoring ${DUMP_FILE}"
gunzip -c "${DUMP_FILE}" | docker compose exec -T db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1

echo "==> Restarting services"
docker compose up -d
echo "Restore complete."
