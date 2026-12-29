---
name: peelpage-ops-infra
description: >-
  Operate, deploy, and troubleshoot PeelPage's self-hosted Supabase VM on GCP,
  Cloud Run admin console, Cloudflare R2 remote sticker/event publishing,
  Cloudflare CDN/email/security rules, and GCP billing/monitoring alerts. Use
  whenever deploying backend migrations or Edge Functions, publishing remote
  holiday assets/events, or investigating server alerts and GCP costs.
---

# PeelPage Cloud Ops, R2 Publishing & Billing Runbook

## 1. Production Infrastructure Map

- **GCP Project**: `peelpage-penguinjournal` (`690769150071`), billing account `013AA9-024B9D-56FAF8` (**currency: SGD**, shared with AI Studio project `gen-lang-client-0408580376`).
- **Backend VM**: `peelpage-api` (`us-central1-a`, `e2-medium`, 4 GB RAM, static IP `35.209.73.248`, `/opt/peelpage/infra/gcp-supabase`), serving `https://api-peelpage.poyocraft.com`. Daily 03:00 UTC backups go to `gs://peelpage-db-backups-peelpage-penguinjournal` via `/etc/cron.d/peelpage-supabase-backup`.
- **Legacy cloud project**: `xeobejjblotjsfikeatz` (Supabase Cloud) is **deprecated**—ignore its inactivity warnings for current production.
- **Admin Console**: Cloud Run `peelpage-admin` (`us-central1`), `https://admin-peelpage.poyocraft.com`.
- **Cloudflare (`poyocraft.com`)**:
  - Static compliance site + `app-ads.txt`: `https://poyocraft.com` (deploy via `npx wrangler deploy`).
  - R2 CDN: bucket `peelpage-assets` -> `https://assets.poyocraft.com`.
  - Email Routing: `support@poyocraft.com` -> `421779639@qq.com` (requires 3 MX + SPF + DKIM records; activation is via email link from `no-reply@notify.cloudflare.com`, not SMS).
  - Cloud Run custom domain CNAME must use **DNS-only (gray cloud)** pointing to `ghs.googlehosted.com.` after Google Search Console TXT verification (`google-site-verification`).

## 2. Production DB Migrations & Edge Function Deploys

1. **Backup first**: Always dump production DB to `/tmp/peelpage_pre_deploy_<date>.sql.gz` before applying any schema change. Never replay `supabase/bootstrap.sql` against an existing production database.
2. **Apply incremental migrations**: Execute only missing `supabase/migrations/*.sql` files using DB owner `supabase_admin` with `ON_ERROR_STOP=1`, and keep `supabase/bootstrap.sql` in sync in Git.
3. **Security check on SQL functions**: Never use `current_user` inside `SECURITY DEFINER` functions (it is always the owner `postgres`). Always validate `auth.role()` together with `session_user`, keep `apply_fish_delta` and `service_*` RPCs restricted to `service_role`, and never return raw `error.message` to clients.
4. **Deploy Edge Functions**: Sync all function folders (including `_shared/security.ts`) to `/opt/peelpage/infra/gcp-supabase/`, recreate the functions container, and verify Deno global annotations (`// @ts-expect-error EdgeRuntime is injected by supabase/edge-runtime`) when running type checks.
5. **Live smoke test**: Probe live endpoints (`/health`, `/functions/v1/_health`, `verify-pro-receipt`, `delete-account`, `google-play-rtdn`) and confirm expected HTTP statuses (`200` / `401`) and database effects with a disposable test account.

## 3. Zero-Touch Remote Holiday Assets & Scheduled Events (R2 + Admin)

Use this workflow to launch new sticker packs, templates, shop items, or seasonal events without forcing an app release:
1. **Asset preparation**: Export each remote sticker as `512×512` transparent PNG, `256×256` thumbnail, and `512×512` cover collage.
2. **Upload via Storage API (not raw R2 creds)**: Upload through Supabase Storage API (`supabase/storage-api:v1.19.3`, `STORAGE_BACKEND=s3`, `TUS_ALLOW_S3_TAGS=false`) using `SUPABASE_SERVICE_ROLE_KEY`.
3. **Versioned immutable CDN URLs**: Storage writes objects under `stub/stickers/{filename}/{version}`. Extract `version` and persist the immutable `https://assets.poyocraft.com/...` URL (`max-age=31536000, immutable`), then confirm `HEAD 200` on every URL.
4. **Backward compatibility & schedule hygiene**:
   - Preserve generated compatibility column `sticker_items.asset_url` (mapped from `image_url`) so older un-updated Android builds render R2 stickers without crashing.
   - Use `available_from` / `available_until` time windows on `templates`, `shop_items`, and seasonal events; close any overlapping active events first so points do not collide.
   - Populate all 7 locales and verify anonymous RLS visibility and admin thumbnail rendering after deploy.

## 4. GCP Billing Accuracy, Alert Hardening & Cost Protection

- **BigQuery billing queries (`admin/lib/gcp.ts`)**:
  - Export table: `peelpage-penguinjournal.billing_export.gcp_billing_export_v1_013AA9_024B9D_56FAF8` (US).
  - Strictly filter `AND project.id = '${safeProjectId}'` and **never** include `OR project.id IS NULL` (otherwise AI Studio costs leak into PeelPage bills).
  - Convert SGD to USD using each row's `currency_conversion_rate`, apply partition pruning + 60-minute cache, and compute list-price fallback hours from `max(month_start, creationTimestamp)` including static IPv4 (`$0.005/hr`).
  - Always display fetch timestamp, billing period (`America/Los_Angeles`), and basis next to every cost figure in `/monitor`.
- **Budgets & auto-shutdown circuit breaker**:
  - Set project budget on gross list cost (`EXCLUDE_ALL_CREDITS`) in **SGD** (e.g., `$45 USD ≈ 61 SGD`, with `$60 USD ≈ 81 SGD` account-level cap), plus 6-hour Pub/Sub deduplication and non-project filtering.
  - Keep Artifact Registry retention capped at the latest 3 images (500 MB free tier).
- **VM memory & health alerts (`admin/lib/monitor.ts`, `monitor-notify.ts`)**:
  - Persist `vm.swappiness=10` (keeping `net.ipv4.ip_forward=1`) in `/etc/sysctl.d/99-peelpage-memory.conf` and `bootstrap-vm.sh` so idle containers do not trigger Swap false positives.
  - Evaluate memory severity using both free physical RAM and Swap with recovery hysteresis; probe endpoints with 3 retries (8s timeout); short-circuit `db_unreachable` so DB downtime never triggers spurious fallback budget alerts.
  - Split GCP Cloud Logging alerts into separate policies (budget breaker, critical outage, warning/recovery) and truncate Chinese structured log fields (`what_happened`, `what_to_do`, `where_to_act`) cleanly on **UTF-8 byte boundaries (<= 1024 bytes)**.
- **Cloudflare R2 anti-abuse**: Keep 7-day edge cache for images, 60-second cache for 404/403, rate limit `180 req / 10s / IP` on `assets.poyocraft.com`, Enforce HTTPS, min TLS 1.2, Strict SSL, `_dmarc` TXT, and CAA records. Verify `cf-cache-status: HIT` via two consecutive live `GET` requests after changes.
