# PeelPage Admin on Google Cloud Run

Deploys `admin/` (Next.js 15 standalone container) to **Google Cloud Run** (`min-instances=0`, `512 MiB` RAM, built remotely with Cloud Build — zero local Docker required).

## Deploy

Run in **GCP Cloud Shell** (or any authenticated `gcloud` terminal):

```bash
export GCP_PROJECT_ID="peelpage-penguinjournal"
export GCP_REGION="us-central1"
export SUPABASE_URL="https://api-peelpage.poyocraft.com"
export SUPABASE_SERVICE_ROLE_KEY="<SERVICE_ROLE_KEY>"
export ADMIN_EMAIL="admin@poyocraft.com"
export ADMIN_PASSWORD="<STRONG_ADMIN_PASSWORD>"

bash infra/gcp-admin/deploy-cloud-run.sh
```

Secrets (`SUPABASE_SERVICE_ROLE_KEY`, `ADMIN_PASSWORD`, `ADMIN_SESSION_SECRET`) are stored in **GCP Secret Manager** and mounted into Cloud Run at runtime.

## Health Endpoint

`GET /api/health` returns `{"ok":true,"service":"peelpage-admin"}` without requiring a session cookie.

## Operations Monitoring & \$35 Budget Guard

Run once (idempotent) to configure the \$35/month GCP Billing Budget (60% / 80% / 100% / 150%), `421779639@qq.com` email notification channel, Pub/Sub push to `/api/monitor/budget-webhook`, Cloud Monitoring Uptime Checks, log-based alert forwarding, 10-minute Cloud Scheduler cron to `/api/monitor/check`, and Artifact Registry / GCS cleanup policies:

```bash
export GCP_PROJECT_ID="peelpage-penguinjournal"
export GCP_REGION="us-central1"
export ALERT_EMAIL="421779639@qq.com"
export MONTHLY_BUDGET_USD="35"

bash infra/gcp-admin/setup-ops-monitoring.sh
```
