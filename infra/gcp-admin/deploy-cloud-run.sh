#!/usr/bin/env bash
set -euo pipefail

# Build and deploy PeelPage Next.js 15 Admin to Google Cloud Run (scale-to-zero, $0/mo within free tier).
# Builds remotely via Cloud Build using admin/Dockerfile (no local Docker required).
#
# Required environment variables:
#   SUPABASE_SERVICE_ROLE_KEY   - Self-hosted Supabase service_role JWT
#   ADMIN_PASSWORD              - Strong admin login password
# Optional environment variables:
#   ADMIN_SESSION_SECRET        - Random >=32-byte HMAC secret (auto-generated if omitted)
#   GCP_PROJECT_ID              - Default: peelpage-penguinjournal
#   GCP_REGION                  - Default: us-central1
#   SERVICE_NAME                - Default: peelpage-admin
#   SUPABASE_URL                - Default: https://api-peelpage.poyocraft.com
#   ADMIN_EMAIL                 - Default: admin@poyocraft.com
#   ADMIN_DOMAIN                - Default: admin-peelpage.poyocraft.com
#   ADMIN_TRUSTED_PROXY_HOPS    - Default: 1 (use 2 if proxied behind Cloudflare Orange Cloud)
#   PUBLIC_STORAGE_BASE_URL     - Optional Cloudflare R2 public custom domain (e.g. https://assets.poyocraft.com)
#   PUBLIC_STORAGE_TENANT_ID    - Optional Supabase Storage tenant prefix in R2 (default: stub)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
ADMIN_DIR="${REPO_ROOT}/admin"

GCP_PROJECT_ID="${GCP_PROJECT_ID:-peelpage-penguinjournal}"
GCP_REGION="${GCP_REGION:-us-central1}"
SERVICE_NAME="${SERVICE_NAME:-peelpage-admin}"
SUPABASE_URL="${SUPABASE_URL:-https://api-peelpage.poyocraft.com}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@peelpage.app}"
ADMIN_DOMAIN="${ADMIN_DOMAIN:-admin-peelpage.poyocraft.com}"
ADMIN_TRUSTED_PROXY_HOPS="${ADMIN_TRUSTED_PROXY_HOPS:-1}"
PUBLIC_STORAGE_BASE_URL="${PUBLIC_STORAGE_BASE_URL:-https://assets.poyocraft.com}"
PUBLIC_STORAGE_TENANT_ID="${PUBLIC_STORAGE_TENANT_ID:-stub}"
ADMIN_INGRESS="${ADMIN_INGRESS:-all}"
ADMIN_SA_NAME="${ADMIN_SA_NAME:-peelpage-admin-run}"
ROTATE_SESSION_SECRET="${ROTATE_SESSION_SECRET:-false}"
GCP_ZONE="${GCP_ZONE:-${GCP_REGION}-a}"
GCP_VM_NAME="${GCP_VM_NAME:-peelpage-api}"
GCP_BACKUP_BUCKET="${GCP_BACKUP_BUCKET:-peelpage-db-backups-${GCP_PROJECT_ID}}"
ADMIN_PUBLIC_URL="${ADMIN_PUBLIC_URL:-https://${ADMIN_DOMAIN}}"
OPS_SCHEDULER_SA_EMAIL="${OPS_SCHEDULER_SA_EMAIL:-peelpage-ops-scheduler@${GCP_PROJECT_ID}.iam.gserviceaccount.com}"
OPS_BUDGET_PUSH_SA_EMAIL="${OPS_BUDGET_PUSH_SA_EMAIL:-peelpage-budget-push@${GCP_PROJECT_ID}.iam.gserviceaccount.com}"
GCP_BILLING_BQ_TABLE="${GCP_BILLING_BQ_TABLE:-${GCP_PROJECT_ID}.billing_export.gcp_billing_export_v1_013AA9_024B9D_56FAF8}"
CLOUDFLARE_API_TOKEN="${CLOUDFLARE_API_TOKEN:-}"
CLOUDFLARE_ACCOUNT_ID="${CLOUDFLARE_ACCOUNT_ID:-dd67aeaf7e3a850e598bfd106146b40c}"
CLOUDFLARE_R2_BUCKET="${CLOUDFLARE_R2_BUCKET:-peelpage-assets}"
CLOUDFLARE_ZONE_ID="${CLOUDFLARE_ZONE_ID:-994f054fabe63fe2920fbedc95aff10e}"

if ! command -v gcloud >/dev/null 2>&1; then
  echo "Error: gcloud CLI not found. Run in GCP Cloud Shell or install Google Cloud SDK." >&2
  exit 1
fi

if [[ -z "${SUPABASE_SERVICE_ROLE_KEY:-}" || -z "${ADMIN_PASSWORD:-}" ]]; then
  echo "Error: export SUPABASE_SERVICE_ROLE_KEY and ADMIN_PASSWORD before deploying." >&2
  exit 1
fi

gcloud config set project "${GCP_PROJECT_ID}" >/dev/null

upsert_secret() {
  local name="$1"
  local value="$2"
  if ! gcloud secrets describe "${name}" >/dev/null 2>&1; then
    gcloud secrets create "${name}" --replication-policy="automatic" >/dev/null
  fi
  local prev_versions
  prev_versions="$(gcloud secrets versions list "${name}" --filter="state=ENABLED" --format="value(name.basename())" 2>/dev/null || true)"
  printf '%s' "${value}" | gcloud secrets versions add "${name}" --data-file=- >/dev/null
  # Disable previous enabled versions to keep total active versions within Secret Manager's 6-version free tier.
  for ver in ${prev_versions}; do
    gcloud secrets versions disable "${ver}" --secret="${name}" >/dev/null 2>&1 || true
  done
}

echo "==> Syncing runtime secrets into GCP Secret Manager"
  upsert_secret "peelpage-admin-supabase-service-key" "${SUPABASE_SERVICE_ROLE_KEY}"
  upsert_secret "peelpage-admin-password" "${ADMIN_PASSWORD}"

if [[ -n "${CLOUDFLARE_API_TOKEN}" ]]; then
  upsert_secret "peelpage-admin-cloudflare-token" "${CLOUDFLARE_API_TOKEN}"
fi

if [[ -n "${ADMIN_SESSION_SECRET:-}" ]]; then
  if [[ "${ADMIN_SESSION_SECRET}" == "${ADMIN_PASSWORD}" ]]; then
    echo "Error: ADMIN_SESSION_SECRET must not equal ADMIN_PASSWORD." >&2
    exit 1
  fi
  upsert_secret "peelpage-admin-session-secret" "${ADMIN_SESSION_SECRET}"
elif [[ "${ROTATE_SESSION_SECRET}" == "true" ]] || ! gcloud secrets describe "peelpage-admin-session-secret" >/dev/null 2>&1; then
  ADMIN_SESSION_SECRET="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
  upsert_secret "peelpage-admin-session-secret" "${ADMIN_SESSION_SECRET}"
  echo "==> Generated random ADMIN_SESSION_SECRET (stored in GCP Secret Manager)"
else
  echo "==> Reusing existing peelpage-admin-session-secret in GCP Secret Manager"
fi

# Dedicated least-privilege runtime service account instead of default Compute Editor SA.
ADMIN_SA_EMAIL="${ADMIN_SA_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${ADMIN_SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${ADMIN_SA_NAME}" \
    --display-name="PeelPage Admin Cloud Run Runtime" >/dev/null
fi

for secret_name in \
  peelpage-admin-supabase-service-key \
  peelpage-admin-password \
  peelpage-admin-session-secret; do
  gcloud secrets add-iam-policy-binding "${secret_name}" \
    --member="serviceAccount:${ADMIN_SA_EMAIL}" \
    --role="roles/secretmanager.secretAccessor" >/dev/null
done

SECRETS_FLAGS="SUPABASE_SERVICE_ROLE_KEY=peelpage-admin-supabase-service-key:latest,ADMIN_PASSWORD=peelpage-admin-password:latest,ADMIN_SESSION_SECRET=peelpage-admin-session-secret:latest"
if gcloud secrets describe "peelpage-admin-cloudflare-token" >/dev/null 2>&1; then
  gcloud secrets add-iam-policy-binding "peelpage-admin-cloudflare-token" \
    --member="serviceAccount:${ADMIN_SA_EMAIL}" \
    --role="roles/secretmanager.secretAccessor" >/dev/null
  SECRETS_FLAGS="${SECRETS_FLAGS},CLOUDFLARE_API_TOKEN=peelpage-admin-cloudflare-token:latest"
fi

echo "==> Granting least-privilege monitoring & budget auto-stop IAM roles to ${ADMIN_SA_EMAIL}"
for role in \
  roles/monitoring.viewer \
  roles/artifactregistry.reader \
  roles/secretmanager.viewer \
  roles/bigquery.jobUser; do
  gcloud projects add-iam-policy-binding "${GCP_PROJECT_ID}" \
    --member="serviceAccount:${ADMIN_SA_EMAIL}" \
    --role="${role}" >/dev/null
done

gcloud storage buckets add-iam-policy-binding "gs://${GCP_BACKUP_BUCKET}" \
  --member="serviceAccount:${ADMIN_SA_EMAIL}" \
  --role="roles/storage.objectViewer" >/dev/null 2>&1 || true

# Scope Compute Engine VM start/stop permission strictly to the single peelpage-api instance.
gcloud compute instances add-iam-policy-binding "${GCP_VM_NAME}" \
  --zone="${GCP_ZONE}" \
  --member="serviceAccount:${ADMIN_SA_EMAIL}" \
  --role="roles/compute.instanceAdmin.v1" >/dev/null 2>&1 || true

ENV_VARS="SUPABASE_URL=${SUPABASE_URL},ADMIN_EMAIL=${ADMIN_EMAIL},ADMIN_TRUST_PROXY=true,ADMIN_TRUSTED_PROXY_HOPS=${ADMIN_TRUSTED_PROXY_HOPS},PUBLIC_STORAGE_BASE_URL=${PUBLIC_STORAGE_BASE_URL},PUBLIC_STORAGE_TENANT_ID=${PUBLIC_STORAGE_TENANT_ID},GCP_PROJECT_ID=${GCP_PROJECT_ID},GCP_REGION=${GCP_REGION},GCP_ZONE=${GCP_ZONE},GCP_VM_NAME=${GCP_VM_NAME},GCP_BACKUP_BUCKET=${GCP_BACKUP_BUCKET},ADMIN_PUBLIC_URL=${ADMIN_PUBLIC_URL},OPS_SCHEDULER_SA_EMAIL=${OPS_SCHEDULER_SA_EMAIL},OPS_SCHEDULER_AUDIENCE=${ADMIN_PUBLIC_URL}/api/monitor/check,OPS_BUDGET_PUSH_SA_EMAIL=${OPS_BUDGET_PUSH_SA_EMAIL},OPS_BUDGET_PUSH_AUDIENCE=${ADMIN_PUBLIC_URL}/api/monitor/budget-webhook,CLOUDFLARE_R2_BUCKET=${CLOUDFLARE_R2_BUCKET}"
if [[ -n "${GCP_BILLING_BQ_TABLE}" ]]; then
  ENV_VARS="${ENV_VARS},GCP_BILLING_BQ_TABLE=${GCP_BILLING_BQ_TABLE}"
fi
if [[ -n "${CLOUDFLARE_ACCOUNT_ID}" ]]; then
  ENV_VARS="${ENV_VARS},CLOUDFLARE_ACCOUNT_ID=${CLOUDFLARE_ACCOUNT_ID}"
fi
if [[ -n "${CLOUDFLARE_ZONE_ID}" ]]; then
  ENV_VARS="${ENV_VARS},CLOUDFLARE_ZONE_ID=${CLOUDFLARE_ZONE_ID}"
fi

echo "==> Building and deploying ${SERVICE_NAME} to Cloud Run (${GCP_REGION})"
gcloud run deploy "${SERVICE_NAME}" \
  --source "${ADMIN_DIR}" \
  --region "${GCP_REGION}" \
  --platform managed \
  --service-account "${ADMIN_SA_EMAIL}" \
  --ingress "${ADMIN_INGRESS}" \
  --allow-unauthenticated \
  --port 8080 \
  --cpu 1 \
  --memory 512Mi \
  --concurrency 40 \
  --min-instances 0 \
  --max-instances 2 \
  --timeout 60 \
  --set-env-vars "${ENV_VARS}" \
  --set-secrets "${SECRETS_FLAGS}"

SERVICE_URL="$(gcloud run services describe "${SERVICE_NAME}" --region "${GCP_REGION}" --format='value(status.url)')"

echo ""
echo "==================================================================="
echo "Cloud Run Deployment Complete"
echo "==================================================================="
echo "Service URL : ${SERVICE_URL}"
echo "Health Check: ${SERVICE_URL}/api/health"
echo ""
echo "OPTIONAL CUSTOM DOMAIN (${ADMIN_DOMAIN}):"
echo "  1. Verify poyocraft.com ownership in Google Search Console (one-time)."
echo "  2. Run:"
echo "     gcloud beta run domain-mappings create \\"
echo "       --service=${SERVICE_NAME} \\"
echo "       --domain=${ADMIN_DOMAIN} \\"
echo "       --region=${GCP_REGION}"
echo "  3. Add the printed CNAME record (ghs.googlehosted.com) in Cloudflare DNS (DNS only)."
echo "==================================================================="
