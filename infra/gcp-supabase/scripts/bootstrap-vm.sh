#!/usr/bin/env bash
set -euo pipefail

# Bootstrap Ubuntu 24.04 GCP VM with Docker Compose, swap, UFW firewall,
# self-hosted Supabase services, schema initialization, and daily backups.

if [[ "${EUID}" -ne 0 ]]; then
  echo "Error: run with sudo (sudo bash scripts/bootstrap-vm.sh [--init-schema])" >&2
  exit 1
fi

INIT_SCHEMA=false
for arg in "$@"; do
  case "${arg}" in
    --init-schema) INIT_SCHEMA=true ;;
    *) echo "Unknown argument: ${arg}" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${INFRA_DIR}/../.." && pwd)"
ENV_FILE="${INFRA_DIR}/.env"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "Error: ${ENV_FILE} not found. Run 'bash scripts/generate-secrets.sh' first." >&2
  exit 1
fi

set -a
# shellcheck source=/dev/null
source "${ENV_FILE}"
set +a

if [[ "${POSTGRES_PASSWORD:-}" == CHANGE_ME* || "${JWT_SECRET:-}" == CHANGE_ME* ]]; then
  echo "Error: placeholder secrets detected in ${ENV_FILE}. Run scripts/generate-secrets.sh first." >&2
  exit 1
fi

if [[ -n "${GOOGLE_PLAY_RTDN_AUDIENCE:-}" && -z "${GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL:-}" && -z "${GOOGLE_PLAY_RTDN_TOKEN:-}" ]]; then
  echo "Error: GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL must be set when GOOGLE_PLAY_RTDN_AUDIENCE is configured." >&2
  exit 1
fi

chmod 600 "${ENV_FILE}"
chown root:root "${ENV_FILE}"

echo "==> Ensuring 2 GB swapfile (safety cushion for 4 GB RAM VM)"
if [[ ! -f /swapfile ]]; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
# Keep cold pages in abundant RAM and preserve Docker IP forwarding across sysctl reloads
printf 'vm.swappiness=10\nnet.ipv4.ip_forward=1\n' > /etc/sysctl.d/99-peelpage-memory.conf
sysctl -p /etc/sysctl.d/99-peelpage-memory.conf >/dev/null 2>&1 || true

echo "==> Ensuring security & maintenance packages (ufw, cron, unattended-upgrades, fail2ban)"
if ! command -v fail2ban-client >/dev/null 2>&1 || ! command -v ufw >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y ca-certificates curl gnupg ufw cron gzip unattended-upgrades fail2ban
fi
dpkg-reconfigure -f noninteractive unattended-upgrades >/dev/null 2>&1 || true
systemctl enable --now fail2ban >/dev/null 2>&1 || true

echo "==> Installing Docker Engine & Compose plugin if missing"
if ! command -v docker >/dev/null 2>&1; then
  apt-get update -y
  apt-get install -y ca-certificates curl gnupg
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
  chmod a+r /etc/apt/keyrings/docker.gpg
  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list
  apt-get update -y
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  systemctl enable --now docker
fi

echo "==> Configuring UFW firewall (SSH, HTTP, HTTPS only)"
ufw --force default deny incoming
ufw --force default allow outgoing
ufw allow 22/tcp >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw --force enable >/dev/null

echo "==> Starting PostgreSQL container first to synchronize internal Supabase role passwords"
cd "${INFRA_DIR}"
docker compose up -d db

echo "==> Waiting for PostgreSQL readiness"
for _ in $(seq 1 40); do
  if docker compose exec -T db pg_isready -U postgres -h localhost >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

if ! docker compose exec -T db pg_isready -U postgres -h localhost >/dev/null 2>&1; then
  echo "Error: PostgreSQL did not become ready in time." >&2
  exit 1
fi

echo "==> Synchronizing Supabase service role passwords"
docker compose exec -T -e PG_NEW_PW="${POSTGRES_PASSWORD}" db sh -lc '
psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -v pw="$PG_NEW_PW" <<SQL
ALTER ROLE postgres WITH PASSWORD :'\''pw'\'';
ALTER ROLE authenticator WITH PASSWORD :'\''pw'\'';
ALTER ROLE supabase_admin WITH PASSWORD :'\''pw'\'';
ALTER ROLE supabase_auth_admin WITH PASSWORD :'\''pw'\'';
ALTER ROLE supabase_storage_admin WITH PASSWORD :'\''pw'\'';
SQL
'

echo "==> Starting full Supabase + Caddy stack"
docker compose up -d

echo "==> Waiting for Storage migrations to finish, then ensuring public 'stickers' bucket"
for _ in $(seq 1 30); do
  if docker compose exec -T db psql -U supabase_admin -d postgres -tAc "select to_regclass('storage.buckets')" | grep -q 'storage.buckets'; then
    break
  fi
  sleep 2
done

docker compose exec -T db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 <<'SQL'
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('stickers', 'stickers', true, 5242880, ARRAY['image/png', 'image/webp', 'image/jpeg'])
ON CONFLICT (id) DO UPDATE SET
  public = true,
  file_size_limit = 5242880,
  allowed_mime_types = ARRAY['image/png', 'image/webp', 'image/jpeg'];
SQL

if [[ "${INIT_SCHEMA}" == "true" ]]; then
  HAS_PROFILES="$(docker compose exec -T db psql -U supabase_admin -d postgres -tAc "select to_regclass('public.user_profiles')")"
  if [[ "${HAS_PROFILES}" == "public.user_profiles" ]]; then
    echo "==> Schema already initialized (public.user_profiles exists); skipping bootstrap.sql."
  else
    BOOTSTRAP_SQL="${REPO_ROOT}/supabase/bootstrap.sql"
    if [[ ! -f "${BOOTSTRAP_SQL}" ]]; then
      echo "Error: ${BOOTSTRAP_SQL} not found." >&2
      exit 1
    fi
    echo "==> Applying PeelPage schema and seed catalog from ${BOOTSTRAP_SQL}"
    docker compose exec -T db psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 < "${BOOTSTRAP_SQL}"
  fi
fi

echo "==> Installing daily 03:00 UTC PostgreSQL backup cron job"
install -o root -g root -m 0700 "${SCRIPT_DIR}/backup-db.sh" /usr/local/sbin/peelpage-backup-db.sh
chmod +x "${SCRIPT_DIR}/restore-db.sh"
CRON_FILE="/etc/cron.d/peelpage-supabase-backup"
cat > "${CRON_FILE}" <<EOF
SHELL=/bin/bash
PATH=/snap/bin:/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
INFRA_DIR=${INFRA_DIR}
0 3 * * * root /usr/local/sbin/peelpage-backup-db.sh >> /var/log/peelpage-backup.log 2>&1
EOF
chmod 644 "${CRON_FILE}"

echo "==> Installing 5-minute lightweight host & container heartbeat cron job"
if [[ -f "${SCRIPT_DIR}/report-host-metrics.sh" ]]; then
  install -o root -g root -m 0700 "${SCRIPT_DIR}/report-host-metrics.sh" /usr/local/sbin/peelpage-report-host-metrics.sh
  METRICS_CRON="/etc/cron.d/peelpage-host-metrics"
  cat > "${METRICS_CRON}" <<EOF
SHELL=/bin/bash
PATH=/snap/bin:/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
INFRA_DIR=${INFRA_DIR}
*/5 * * * * root /usr/local/sbin/peelpage-report-host-metrics.sh >> /var/log/peelpage-host-metrics.log 2>&1
EOF
  chmod 644 "${METRICS_CRON}"
fi

echo "==> Verifying service status"
docker compose ps

echo ""
echo "Bootstrap complete. Verify external HTTPS endpoint once DNS points to this VM:"
echo "  curl -fsS https://${API_DOMAIN}/health"
echo "  curl -fsS https://${API_DOMAIN}/functions/v1/_health"
