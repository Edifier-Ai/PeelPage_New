#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH="/snap/bin:/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin:${PATH:-}"

# Daily PostgreSQL logical backup to local disk, GCS bucket, and optional Cloudflare R2.
# Set BACKUP_AGE_RECIPIENT (age public key) in .env to enforce client-side encryption at rest.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="${INFRA_DIR:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
ENV_FILE="${INFRA_DIR}/.env"
BACKUP_DIR="${INFRA_DIR}/backups"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "Error: ${ENV_FILE} not found." >&2
  exit 1
fi

read_env_var() {
  local key="$1"
  local line
  line="$(grep -E "^${key}=" "${ENV_FILE}" | tail -n 1 || true)"
  line="${line#${key}=}"
  line="${line%\"}"
  line="${line#\"}"
  line="${line%\'}"
  line="${line#\'}"
  printf '%s' "${line}"
}

BACKUP_RETENTION_DAYS="$(read_env_var BACKUP_RETENTION_DAYS)"
BACKUP_GCS_BUCKET="$(read_env_var BACKUP_GCS_BUCKET)"
BACKUP_R2_REMOTE="$(read_env_var BACKUP_R2_REMOTE)"
BACKUP_AGE_RECIPIENT="$(read_env_var BACKUP_AGE_RECIPIENT)"

mkdir -p "${BACKUP_DIR}"
chmod 700 "${BACKUP_DIR}"

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_FILE="${BACKUP_DIR}/peelpage-db-${STAMP}.sql.gz"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-7}"

echo "[$(date -u +%FT%TZ)] Starting PostgreSQL backup -> ${OUT_FILE}"
cd "${INFRA_DIR}"
docker compose exec -T db pg_dump \
  -U supabase_admin \
  -d postgres \
  --clean \
  --if-exists \
  --no-owner \
  --no-privileges \
  --schema=public \
  --schema=auth \
  --schema=storage \
  | gzip -9 > "${OUT_FILE}"

gzip -t "${OUT_FILE}"
chmod 600 "${OUT_FILE}"

UPLOAD_FILE="${OUT_FILE}"
if [[ -n "${BACKUP_AGE_RECIPIENT}" ]]; then
  if ! command -v age >/dev/null 2>&1; then
    echo "Error: BACKUP_AGE_RECIPIENT is set but 'age' binary is not installed." >&2
    rm -f "${OUT_FILE}"
    exit 1
  fi
  ENC_FILE="${OUT_FILE}.age"
  age -r "${BACKUP_AGE_RECIPIENT}" -o "${ENC_FILE}" "${OUT_FILE}"
  chmod 600 "${ENC_FILE}"
  rm -f "${OUT_FILE}"
  UPLOAD_FILE="${ENC_FILE}"
fi

SIZE_HUMAN="$(du -h "${UPLOAD_FILE}" | awk '{print $1}')"
echo "[$(date -u +%FT%TZ)] Backup verified (${SIZE_HUMAN})"

if [[ -n "${BACKUP_GCS_BUCKET}" ]]; then
  GCLOUD_BIN="$(command -v gcloud || true)"
  if [[ -z "${GCLOUD_BIN}" && -x /snap/bin/gcloud ]]; then
    GCLOUD_BIN="/snap/bin/gcloud"
  fi
  if [[ -n "${GCLOUD_BIN}" ]]; then
    "${GCLOUD_BIN}" storage cp "${UPLOAD_FILE}" "gs://${BACKUP_GCS_BUCKET}/daily/$(basename "${UPLOAD_FILE}")"
    echo "[$(date -u +%FT%TZ)] Uploaded to gs://${BACKUP_GCS_BUCKET}/daily/$(basename "${UPLOAD_FILE}")"
  elif command -v gsutil >/dev/null 2>&1; then
    gsutil cp "${UPLOAD_FILE}" "gs://${BACKUP_GCS_BUCKET}/daily/$(basename "${UPLOAD_FILE}")"
    echo "[$(date -u +%FT%TZ)] Uploaded to gs://${BACKUP_GCS_BUCKET}/daily/$(basename "${UPLOAD_FILE}")"
  else
    echo "Error: BACKUP_GCS_BUCKET is set but neither gcloud nor gsutil was found in PATH." >&2
    exit 1
  fi
fi

if [[ -n "${BACKUP_R2_REMOTE}" ]]; then
  if command -v rclone >/dev/null 2>&1; then
    rclone copy "${UPLOAD_FILE}" "${BACKUP_R2_REMOTE}"
    echo "[$(date -u +%FT%TZ)] Uploaded to R2 remote ${BACKUP_R2_REMOTE}"
  else
    echo "Warning: rclone not installed; skipped R2 upload." >&2
  fi
fi

find "${BACKUP_DIR}" -type f \( -name 'peelpage-db-*.sql.gz' -o -name 'peelpage-db-*.sql.gz.age' \) -mtime "+${RETENTION_DAYS}" -delete
echo "[$(date -u +%FT%TZ)] Backup completed."
