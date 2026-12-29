#!/usr/bin/env bash
set -euo pipefail

# Export existing users, profiles, commerce ledger, and storage metadata from Supabase Cloud
# (e.g. xeobejjblotjsfikeatz.supabase.co) and import into the self-hosted GCP PostgreSQL container.
#
# Prerequisites:
#   1. Target GCP Supabase stack is already bootstrapped with --init-schema.
#   2. SOURCE_DATABASE_URL is set to the Supabase Cloud Direct/Session Postgres connection string:
#      export SOURCE_DATABASE_URL="postgresql://postgres.<ref>:<db_password>@aws-0-<region>.pooler.supabase.com:5432/postgres"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DUMP_DIR="${INFRA_DIR}/backups/migration-$(date -u +%Y%m%dT%H%M%SZ)"

if [[ -z "${SOURCE_DATABASE_URL:-}" ]]; then
  echo "Error: export SOURCE_DATABASE_URL before running this script." >&2
  exit 1
fi

mkdir -p "${DUMP_DIR}"
chmod 700 "${DUMP_DIR}"

echo "==> Exporting auth & public data from Supabase Cloud"
cd "${INFRA_DIR}"

docker compose exec -T db pg_dump "${SOURCE_DATABASE_URL}" \
  --data-only \
  --column-inserts \
  --on-conflict-do-nothing \
  --disable-triggers \
  --no-owner \
  --no-privileges \
  --table='auth.users' \
  --table='auth.identities' \
  --table='public.user_profiles' \
  --table='public.user_inventory' \
  --table='public.user_items' \
  --table='public.fish_ledger' \
  --table='public.verified_store_purchases' \
  --table='public.friendships' \
  --table='public.friend_greetings' \
  --table='public.gift_transfers' \
  --table='public.user_quests' \
  --table='public.user_achievements' \
  --table='public.user_event_claims' \
  --table='public.user_announcement_claims' \
  --table='public.user_item_consumptions' \
  --table='public.admin_audit_logs' \
  --table='public.app_remote_config' \
  --table='public.sticker_packs' \
  --table='public.sticker_items' \
  --table='public.shop_items' \
  --table='public.seasonal_events' \
  --table='public.announcements' \
  --table='public.curated_templates' \
  > "${DUMP_DIR}/cloud-data.sql"

echo "==> Export saved to ${DUMP_DIR}/cloud-data.sql"
if [[ "${1:-}" != "--import" ]]; then
  echo "Dry export completed. Inspect ${DUMP_DIR}/cloud-data.sql, then run:"
  echo "  bash scripts/migrate-from-supabase-cloud.sh --import"
  exit 0
fi

echo "==> Taking pre-import safety backup of target database"
bash "${SCRIPT_DIR}/backup-db.sh"

echo "==> Importing exported data into self-hosted GCP PostgreSQL"
docker compose exec -T db psql -U postgres -d postgres -v ON_ERROR_STOP=1 < "${DUMP_DIR}/cloud-data.sql"
echo "==> Migration import finished. Verify row counts in public.user_profiles and public.verified_store_purchases."
