#!/usr/bin/env bash
set -euo pipefail

# Provision GCP resources for PeelPage self-hosted Supabase + backup bucket + RTDN Pub/Sub.
# Designed to run directly inside GCP Cloud Shell or any authenticated gcloud environment.

GCP_PROJECT_ID="${GCP_PROJECT_ID:-peelpage-penguinjournal}"
GCP_REGION="${GCP_REGION:-us-central1}"
GCP_ZONE="${GCP_ZONE:-${GCP_REGION}-a}"
VM_NAME="${VM_NAME:-peelpage-api}"
IP_NAME="${IP_NAME:-peelpage-api-ip}"
MACHINE_TYPE="${MACHINE_TYPE:-e2-medium}"
DISK_SIZE_GB="${DISK_SIZE_GB:-50}"
NETWORK_TAG="${NETWORK_TAG:-peelpage-api}"
API_DOMAIN="${API_DOMAIN:-api-peelpage.poyocraft.com}"
BACKUP_BUCKET="${BACKUP_BUCKET:-peelpage-db-backups-${GCP_PROJECT_ID}}"
BACKUP_SA_NAME="${BACKUP_SA_NAME:-peelpage-vm-backup}"
RTDN_TOPIC="${RTDN_TOPIC:-peelpage-play-rtdn}"
RTDN_SUB="${RTDN_SUB:-peelpage-play-rtdn-push}"
RTDN_SA_NAME="${RTDN_SA_NAME:-peelpage-rtdn-push}"

if ! command -v gcloud >/dev/null 2>&1; then
  echo "Error: gcloud CLI not found. Run this script in GCP Cloud Shell or install Google Cloud SDK." >&2
  exit 1
fi

echo "==> Setting active GCP project: ${GCP_PROJECT_ID}"
gcloud config set project "${GCP_PROJECT_ID}" >/dev/null

echo "==> Enabling required GCP APIs"
gcloud services enable \
  compute.googleapis.com \
  run.googleapis.com \
  cloudbuild.googleapis.com \
  artifactregistry.googleapis.com \
  pubsub.googleapis.com \
  secretmanager.googleapis.com \
  storage.googleapis.com

BACKUP_SA_EMAIL="${BACKUP_SA_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${BACKUP_SA_EMAIL}" >/dev/null 2>&1; then
  echo "==> Creating backup service account: ${BACKUP_SA_EMAIL}"
  gcloud iam service-accounts create "${BACKUP_SA_NAME}" \
    --display-name="PeelPage VM Database Backup"
fi

echo "==> Ensuring GCS backup bucket: gs://${BACKUP_BUCKET}"
if ! gcloud storage buckets describe "gs://${BACKUP_BUCKET}" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://${BACKUP_BUCKET}" \
    --location="${GCP_REGION}" \
    --uniform-bucket-level-access \
    --public-access-prevention
fi

LIFECYCLE_FILE="$(mktemp)"
cat > "${LIFECYCLE_FILE}" <<'JSON'
{
  "rule": [
    {
      "action": { "type": "Delete" },
      "condition": { "age": 30, "isLive": true }
    },
    {
      "action": { "type": "Delete" },
      "condition": { "daysSinceNoncurrentTime": 7, "isLive": false }
    }
  ]
}
JSON
gcloud storage buckets update "gs://${BACKUP_BUCKET}" --lifecycle-file="${LIFECYCLE_FILE}" >/dev/null
rm -f "${LIFECYCLE_FILE}"

# Grant objectCreator + objectViewer (without delete) so gcloud storage cp can upload while a compromised VM cannot delete or overwrite historical backups.
gcloud storage buckets add-iam-policy-binding "gs://${BACKUP_BUCKET}" \
  --member="serviceAccount:${BACKUP_SA_EMAIL}" \
  --role="roles/storage.objectCreator" >/dev/null
gcloud storage buckets add-iam-policy-binding "gs://${BACKUP_BUCKET}" \
  --member="serviceAccount:${BACKUP_SA_EMAIL}" \
  --role="roles/storage.objectViewer" >/dev/null

echo "==> Ensuring Standard Tier static IP: ${IP_NAME} (${GCP_REGION})"
if ! gcloud compute addresses describe "${IP_NAME}" --region="${GCP_REGION}" >/dev/null 2>&1; then
  gcloud compute addresses create "${IP_NAME}" \
    --region="${GCP_REGION}" \
    --network-tier=STANDARD
fi
STATIC_IP="$(gcloud compute addresses describe "${IP_NAME}" --region="${GCP_REGION}" --format='get(address)')"

echo "==> Ensuring HTTP/HTTPS firewall rule (ports 80 & 443 only)"
if ! gcloud compute firewall-rules describe "allow-peelpage-web" >/dev/null 2>&1; then
  gcloud compute firewall-rules create "allow-peelpage-web" \
    --allow="tcp:80,tcp:443" \
    --target-tags="${NETWORK_TAG}" \
    --direction=INGRESS \
    --description="Allow public HTTP/HTTPS traffic to PeelPage API reverse proxy (Caddy)"
fi

echo "==> Ensuring Compute Engine VM: ${VM_NAME} (${MACHINE_TYPE}, ${DISK_SIZE_GB}GB pd-balanced, Standard Tier)"
if ! gcloud compute instances describe "${VM_NAME}" --zone="${GCP_ZONE}" >/dev/null 2>&1; then
  gcloud compute instances create "${VM_NAME}" \
    --zone="${GCP_ZONE}" \
    --machine-type="${MACHINE_TYPE}" \
    --image-family="ubuntu-2404-lts-amd64" \
    --image-project="ubuntu-os-cloud" \
    --boot-disk-type="pd-balanced" \
    --boot-disk-size="${DISK_SIZE_GB}GB" \
    --address="${STATIC_IP}" \
    --network-tier=STANDARD \
    --tags="${NETWORK_TAG}" \
    --deletion-protection \
    --service-account="${BACKUP_SA_EMAIL}" \
    --scopes="https://www.googleapis.com/auth/devstorage.read_write"
fi

echo "==> Ensuring Google Play RTDN Pub/Sub topic and push service account"
if ! gcloud pubsub topics describe "${RTDN_TOPIC}" >/dev/null 2>&1; then
  gcloud pubsub topics create "${RTDN_TOPIC}"
fi
gcloud pubsub topics add-iam-policy-binding "${RTDN_TOPIC}" \
  --member="serviceAccount:google-play-developer-notifications@system.gserviceaccount.com" \
  --role="roles/pubsub.publisher" >/dev/null

RTDN_SA_EMAIL="${RTDN_SA_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${RTDN_SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${RTDN_SA_NAME}" \
    --display-name="PeelPage Google Play RTDN Push OIDC"
fi

RTDN_ENDPOINT="https://${API_DOMAIN}/functions/v1/google-play-rtdn"
if ! gcloud pubsub subscriptions describe "${RTDN_SUB}" >/dev/null 2>&1; then
  gcloud pubsub subscriptions create "${RTDN_SUB}" \
    --topic="${RTDN_TOPIC}" \
    --push-endpoint="${RTDN_ENDPOINT}" \
    --push-auth-service-account="${RTDN_SA_EMAIL}" \
    --push-auth-token-audience="${RTDN_ENDPOINT}" \
    --ack-deadline=30 \
    --min-retry-delay=10s \
    --max-retry-delay=600s
fi

echo ""
echo "==================================================================="
echo "GCP Provisioning Complete"
echo "==================================================================="
echo "VM Name          : ${VM_NAME} (${GCP_ZONE})"
echo "Static IP (STD)  : ${STATIC_IP}"
echo "Backup Bucket    : gs://${BACKUP_BUCKET} (30-day auto-retention)"
echo "RTDN Topic       : projects/${GCP_PROJECT_ID}/topics/${RTDN_TOPIC}"
echo "RTDN Push URL    : ${RTDN_ENDPOINT}"
echo "RTDN OIDC Email  : ${RTDN_SA_EMAIL}"
echo ""
echo "REQUIRED DNS RECORD (Cloudflare DNS for poyocraft.com):"
echo "  Type : A"
echo "  Name : ${API_DOMAIN%%.poyocraft.com}"
echo "  Value: ${STATIC_IP}"
echo "  Proxy: DNS only (Gray Cloud) initially so Caddy can issue Let's Encrypt TLS"
echo ""
echo "NEXT COMMANDS:"
echo "  1. Add the DNS A record above and wait ~60s for propagation."
echo "  2. SSH into the VM:"
echo "     gcloud compute ssh ${VM_NAME} --zone=${GCP_ZONE}"
echo "  3. Clone/upload repo on VM and run:"
echo "     cd PeelPage/infra/gcp-supabase"
echo "     bash scripts/generate-secrets.sh"
echo "     # Edit .env to add GOOGLE_PLAY_SERVICE_ACCOUNT_JSON & GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL=${RTDN_SA_EMAIL}"
echo "     sudo bash scripts/bootstrap-vm.sh --init-schema"
echo "==================================================================="
