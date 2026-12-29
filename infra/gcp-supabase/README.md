# PeelPage Self-Hosted Supabase on GCP

Self-hosted open-source Supabase stack tuned for a single GCP Compute Engine `e2-medium` VM (2 vCPU / 4 GB RAM, 50 GB `pd-balanced`, Standard Tier networking).

## Included Services

- **Caddy (`:80`, `:443`)**: Automatic Let's Encrypt HTTPS for `api-peelpage.poyocraft.com`
- **Kong**: Declarative API gateway routing `/auth/v1`, `/rest/v1`, `/storage/v1`, `/functions/v1` with per-IP local rate limiting (`/auth/v1/signup`: 10/min, `/auth/v1`: 60/min, `/rest/v1`: 300/min, `/functions/v1`: 60/min, `/storage/v1/object/public`: 120/min) using `X-Real-IP` forwarded by Caddy
- **PostgreSQL 15 (`supabase/postgres`)**: Tuned for 4 GB RAM, never exposed publicly
- **GoTrue (`auth`)**: Anonymous sign-in, Sign in with Apple, and Google Sign-In
- **PostgREST (`rest`)**: Auto-generated REST & RPC API
- **Supabase Storage (`storage`)**: Public `stickers` bucket for admin cover uploads (local volume by default, Cloudflare R2 S3-ready with `TUS_ALLOW_S3_TAGS=false`)
- **Supabase Edge Runtime (`functions`)**: Runs all 4 functions in `supabase/functions/` with per-function JWT enforcement matching `supabase/config.toml`
- **Optional Studio (`--profile studio`)**: Bound strictly to `127.0.0.1:3001` for SSH tunnel access only

## Deployment Workflow

### 1. Provision GCP VM, Static IP, Backup Bucket & RTDN Pub/Sub

Run inside **GCP Cloud Shell** (no local `gcloud` installation required):

```bash
export GCP_PROJECT_ID="peelpage-penguinjournal"
export GCP_REGION="us-central1"
bash infra/gcp-supabase/scripts/provision-gcp.sh
```

### 2. Add DNS Record in Cloudflare

Create an `A` record for `api-peelpage` pointing to the printed `Static IP` (set Proxy status to **DNS only** initially so Caddy can complete Let's Encrypt verification).

### 3. Bootstrap the VM

```bash
gcloud compute ssh peelpage-api --zone=us-central1-a
git clone <YOUR_REPO_URL> PeelPage
cd PeelPage/infra/gcp-supabase
bash scripts/generate-secrets.sh
# Fill GOOGLE_PLAY_SERVICE_ACCOUNT_JSON, GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL, and optional OAuth keys in .env
nano .env
sudo bash scripts/bootstrap-vm.sh --init-schema
```

### 4. Verify Endpoints

```bash
curl -fsS https://api-peelpage.poyocraft.com/health
curl -fsS https://api-peelpage.poyocraft.com/functions/v1/_health
```

### 5. Optional: Migrate Existing Data from Supabase Cloud

```bash
export SOURCE_DATABASE_URL="postgresql://postgres.xeobejjblotjsfikeatz:<DB_PASSWORD>@aws-0-<region>.pooler.supabase.com:5432/postgres"
bash scripts/migrate-from-supabase-cloud.sh
bash scripts/migrate-from-supabase-cloud.sh --import
```

### 6. Switch Local Client Configs

```bash
SUPABASE_URL="https://api-peelpage.poyocraft.com" \
SUPABASE_ANON_KEY="<ANON_KEY_FROM_VM_ENV>" \
SUPABASE_SERVICE_ROLE_KEY="<SERVICE_ROLE_KEY_FROM_VM_ENV>" \
bash infra/gcp-supabase/scripts/switch-client-endpoints.sh
```

## Switching Storage to Cloudflare R2 (Zero-Egress Asset Delivery)

1. Create an R2 bucket (e.g. `peelpage-assets`) in Cloudflare and bind a public custom domain (e.g. `assets.poyocraft.com`).
2. Create an R2 S3 API token with Object Read & Write permissions for that bucket.
3. Update `infra/gcp-supabase/.env` on the VM:

```bash
STORAGE_BACKEND=s3
STORAGE_TENANT_ID=stub
S3_BUCKET=peelpage-assets
S3_REGION=auto
S3_ENDPOINT=https://<ACCOUNT_ID>.r2.cloudflarestorage.com
S3_PROTOCOL=https
AWS_ACCESS_KEY_ID=<R2_ACCESS_KEY_ID>
AWS_SECRET_ACCESS_KEY=<R2_SECRET_ACCESS_KEY>
```

4. Recreate `storage`:

```bash
docker compose up -d storage
```

5. For direct zero-egress R2 CDN downloads (bypassing GCP VM proxy): deploy `admin` Cloud Run with `PUBLIC_STORAGE_BASE_URL="https://assets.poyocraft.com"` and `PUBLIC_STORAGE_TENANT_ID="stub"`. Supabase Storage v1.19+ stores versioned objects at `{tenant}/{bucket}/{name}/{version}`; `admin` resolves the object version via `/storage/v1/object/info/authenticated/stickers/{name}` after upload and writes the immutable R2 URL.

## Multi-App Expansion

To host a second PoyoCraft app on this VM (until total load exceeds 4 GB RAM or needs isolation), create a separate PostgreSQL database or schema (`app2`) or deploy a second Compose project behind Caddy under `api-<app2>.poyocraft.com`.
