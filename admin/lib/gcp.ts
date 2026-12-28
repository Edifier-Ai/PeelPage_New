import type { GcpMetricsSnapshot } from "./monitor-types";

type TokenCache = {
  token: string;
  expiresAtMs: number;
};

let cachedToken: TokenCache | null = null;

export function getGcpTargetConfig(env: Record<string, string | undefined> = process.env) {
  const projectId = (env.GCP_PROJECT_ID || "peelpage-penguinjournal").trim();
  const region = (env.GCP_REGION || "us-central1").trim();
  const zone = (env.GCP_ZONE || `${region}-a`).trim();
  const vmName = (env.GCP_VM_NAME || "peelpage-api").trim();
  const cloudRunService = (env.GCP_CLOUD_RUN_SERVICE || "peelpage-admin").trim();
  const backupBucket = (env.GCP_BACKUP_BUCKET || `peelpage-db-backups-${projectId}`).trim();
  const arRepo = (env.GCP_AR_REPO || "cloud-run-source-deploy").trim();
  const rtdnSub = (env.GCP_RTDN_SUBSCRIPTION || "peelpage-play-rtdn-push").trim();
  const bqBillingTable = (env.GCP_BILLING_BQ_TABLE || "").trim();
  return {
    projectId,
    region,
    zone,
    vmName,
    cloudRunService,
    backupBucket,
    arRepo,
    rtdnSub,
    bqBillingTable,
  };
}

export async function getGcpAccessToken(
  env: Record<string, string | undefined> = process.env
): Promise<string | null> {
  const override = (env.GCP_ACCESS_TOKEN || "").trim();
  if (override) return override;

  const now = Date.now();
  if (cachedToken && cachedToken.expiresAtMs > now + 60_000) {
    return cachedToken.token;
  }

  try {
    const res = await fetch(
      "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token",
      {
        headers: { "Metadata-Flavor": "Google" },
        signal: AbortSignal.timeout(2500),
      }
    );
    if (!res.ok) return null;
    const data = (await res.json()) as { access_token?: string; expires_in?: number };
    if (!data.access_token) return null;
    cachedToken = {
      token: data.access_token,
      expiresAtMs: now + Math.max(60, Number(data.expires_in ?? 300)) * 1000,
    };
    return data.access_token;
  } catch {
    return null;
  }
}

type BqBillingCacheEntry = {
  expiresAtMs: number;
  table: string;
  invoiceMonth: string;
  monthGrossUsd: number | null;
  monthCreditsUsd: number | null;
  monthNetUsd: number | null;
  yesterdayUsd: number | null;
  latestExportAt: string | null;
  tablePending: boolean;
  breakdown: Array<{ service: string; netUsd: number; grossUsd?: number; creditsUsd?: number }>;
};

let cachedBqBilling: BqBillingCacheEntry | null = null;

function gcpBillingMonthBounds(now: Date): { invoiceMonth: string; monthStartIso: string; partitionStartDate: string } {
  // GCP Cloud Billing invoices follow US Pacific Time (America/Los_Angeles).
  const parts = new Intl.DateTimeFormat("en-CA", {
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    timeZone: "America/Los_Angeles",
  }).formatToParts(now);
  const year = Number(parts.find((p) => p.type === "year")?.value || now.getUTCFullYear());
  const month = Number(parts.find((p) => p.type === "month")?.value || now.getUTCMonth() + 1);
  const invoiceMonth = `${year}${String(month).padStart(2, "0")}`;
  // Determine whether the 1st of the billing month is PST (UTC-8) or PDT (UTC-7) via noon-probe.
  const probeUtc = new Date(Date.UTC(year, month - 1, 1, 12, 0, 0));
  const laHourStr = new Intl.DateTimeFormat("en-US", {
    hour: "2-digit",
    hour12: false,
    timeZone: "America/Los_Angeles",
  }).format(probeUtc);
  const laHour = Number(laHourStr) % 24;
  const offsetHours = 12 - laHour; // 8 for PST, 7 for PDT
  const monthStartMs = Date.UTC(year, month - 1, 1, offsetHours, 0, 0);
  const partitionStart = new Date(monthStartMs - 3 * 86_400_000).toISOString().slice(0, 10);
  return {
    invoiceMonth,
    monthStartIso: new Date(monthStartMs).toISOString(),
    partitionStartDate: partitionStart,
  };
}

export function resetGcpTokenCache(): void {
  cachedToken = null;
  cachedBqBilling = null;
}

async function gcpFetchJson<T>(
  url: string,
  token: string,
  init: RequestInit = {},
  timeoutMs = 8000
): Promise<T> {
  const res = await fetch(url, {
    ...init,
    signal: init.signal ?? AbortSignal.timeout(timeoutMs),
    headers: {
      Authorization: `Bearer ${token}`,
      Accept: "application/json",
      ...(init.headers || {}),
    },
  });
  const text = await res.text();
  if (!res.ok) {
    throw new Error(`HTTP ${res.status}: ${text.slice(0, 180)}`);
  }
  return (text ? JSON.parse(text) : {}) as T;
}

type MonitoringPoint = {
  value?: {
    int64Value?: string | number;
    doubleValue?: number;
  };
};

type MonitoringTimeSeries = {
  points?: MonitoringPoint[];
};

type MonitoringResponse = {
  timeSeries?: MonitoringTimeSeries[];
};

function pointNumericValue(point: MonitoringPoint | undefined): number {
  if (!point?.value) return 0;
  if (typeof point.value.doubleValue === "number" && Number.isFinite(point.value.doubleValue)) {
    return point.value.doubleValue;
  }
  if (point.value.int64Value !== undefined) {
    const parsed = Number(point.value.int64Value);
    return Number.isFinite(parsed) ? parsed : 0;
  }
  return 0;
}

async function queryMonitoringSeries(
  projectId: string,
  token: string,
  params: {
    filter: string;
    startTime: string;
    endTime: string;
    alignmentPeriod: string;
    perSeriesAligner: string;
  }
): Promise<MonitoringTimeSeries[]> {
  const qs = new URLSearchParams({
    filter: params.filter,
    "interval.startTime": params.startTime,
    "interval.endTime": params.endTime,
    "aggregation.alignmentPeriod": params.alignmentPeriod,
    "aggregation.perSeriesAligner": params.perSeriesAligner,
  });
  const data = await gcpFetchJson<MonitoringResponse>(
    `https://monitoring.googleapis.com/v3/projects/${encodeURIComponent(projectId)}/timeSeries?${qs.toString()}`,
    token
  );
  return Array.isArray(data.timeSeries) ? data.timeSeries : [];
}

function sumAllPoints(series: MonitoringTimeSeries[]): number {
  let total = 0;
  for (const ts of series) {
    for (const point of ts.points ?? []) {
      total += pointNumericValue(point);
    }
  }
  return total;
}

function latestMaxPoint(series: MonitoringTimeSeries[]): number | null {
  let found = false;
  let maxVal = 0;
  for (const ts of series) {
    const latest = ts.points?.[0];
    if (!latest) continue;
    const val = pointNumericValue(latest);
    if (!found || val > maxVal) {
      maxVal = val;
      found = true;
    }
  }
  return found ? maxVal : null;
}

export function buildBqBillingQuery(params: {
  bqBillingTable: string;
  partitionStartDate: string;
  invoiceMonth: string;
  projectId: string;
}): string {
  const safeProjectId = params.projectId.replace(/'/g, "");
  // Divide local billing currency (e.g. SGD) by GCP's currency_conversion_rate to normalize to USD.
  const fxExpr = "IF(currency_conversion_rate IS NULL OR currency_conversion_rate = 0, 1, currency_conversion_rate)";
  const creditsExpr = "IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)";
  // Scope strictly to this project so billing-account-level adjustments/taxes (e.g. AI Studio wallet top-ups where project.id IS NULL)
  // never inflate PeelPage spend or falsely trip the budget circuit breaker.
  return `
            SELECT
              IFNULL(service.description, '其他服务') AS service_name,
              ROUND(SUM(SAFE_DIVIDE(cost, ${fxExpr})), 4) AS gross_usd,
              ROUND(SUM(SAFE_DIVIDE(${creditsExpr}, ${fxExpr})), 4) AS credits_usd,
              ROUND(SUM(SAFE_DIVIDE(cost + ${creditsExpr}, ${fxExpr})), 4) AS net_usd,
              ROUND(SUM(CASE WHEN DATE(usage_start_time, 'America/Los_Angeles') = DATE_SUB(CURRENT_DATE('America/Los_Angeles'), INTERVAL 1 DAY)
                THEN SAFE_DIVIDE(cost, ${fxExpr}) ELSE 0 END), 4) AS yesterday_usd,
              FORMAT_TIMESTAMP('%Y-%m-%dT%H:%M:%SZ', MAX(export_time)) AS latest_export_time
            FROM \`${params.bqBillingTable}\`
            WHERE DATE(_PARTITIONTIME) >= '${params.partitionStartDate}'
              AND invoice.month = '${params.invoiceMonth}'
              AND project.id = '${safeProjectId}'
            GROUP BY service_name
            ORDER BY ABS(gross_usd) DESC
          `;
}

export async function fetchGcpMetrics(
  now: Date = new Date(),
  env: Record<string, string | undefined> = process.env
): Promise<GcpMetricsSnapshot> {
  const cfg = getGcpTargetConfig(env);
  const base: GcpMetricsSnapshot = {
    available: false,
    collectedAt: now.toISOString(),
    projectId: cfg.projectId,
    region: cfg.region,
    zone: cfg.zone,
    vmName: cfg.vmName,
    vmStatus: "UNKNOWN",
    vmMachineType: "e2-medium",
    vmDiskGb: 50,
    vmCreatedAt: null,
    vmEgressMonthBytes: null,
    vmCpuPercent1h: null,
    cloudRunRequestsMonth: null,
    cloudRun5xx24h: null,
    pubsubUndelivered: null,
    pubsubOldestUnackedSec: null,
    backupBucketName: cfg.backupBucket,
    backupLatestName: null,
    backupLatestAt: null,
    backupLatestBytes: null,
    backupAgeHours: null,
    backupTotalCount: null,
    backupTotalBytes: null,
    artifactRegistryBytes: null,
    secretEnabledVersions: null,
    bqMonthNetUsd: null,
    bqMonthGrossUsd: null,
    bqMonthCreditsUsd: null,
    bqLatestExportAt: null,
    bqTablePending: false,
    bqYesterdayUsd: null,
    bqServiceBreakdown: [],
    errors: [],
  };

  const token = await getGcpAccessToken(env);
  if (!token) {
    return base;
  }
  base.available = true;

  const endIso = now.toISOString();
  const billingWindow = gcpBillingMonthBounds(now);
  const monthStartIso = billingWindow.monthStartIso;
  const hourAgoIso = new Date(now.getTime() - 3600 * 1000).toISOString();
  const dayAgoIso = new Date(now.getTime() - 24 * 3600 * 1000).toISOString();
  const tenMinAgoIso = new Date(now.getTime() - 10 * 60 * 1000).toISOString();

  const tasks: Array<Promise<void>> = [
    (async () => {
      try {
        const vm = await gcpFetchJson<{
          status?: string;
          machineType?: string;
          creationTimestamp?: string;
          disks?: Array<{ diskSizeGb?: string }>;
        }>(
          `https://compute.googleapis.com/compute/v1/projects/${encodeURIComponent(cfg.projectId)}/zones/${encodeURIComponent(cfg.zone)}/instances/${encodeURIComponent(cfg.vmName)}`,
          token
        );
        if (vm.status) base.vmStatus = vm.status;
        if (vm.creationTimestamp) base.vmCreatedAt = vm.creationTimestamp;
        if (vm.machineType) {
          base.vmMachineType = vm.machineType.split("/").pop() || base.vmMachineType;
        }
        const diskSize = Number(vm.disks?.[0]?.diskSizeGb);
        if (Number.isFinite(diskSize) && diskSize > 0) base.vmDiskGb = diskSize;
      } catch (err) {
        base.errors.push(`Compute VM: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const series = await queryMonitoringSeries(cfg.projectId, token, {
          filter: `metric.type="compute.googleapis.com/instance/network/sent_bytes_count" AND metric.labels.instance_name="${cfg.vmName}"`,
          startTime: monthStartIso,
          endTime: endIso,
          alignmentPeriod: "86400s",
          perSeriesAligner: "ALIGN_SUM",
        });
        base.vmEgressMonthBytes = Math.max(0, Math.round(sumAllPoints(series)));
      } catch (err) {
        base.errors.push(`VM 出站流量: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const series = await queryMonitoringSeries(cfg.projectId, token, {
          filter: `metric.type="compute.googleapis.com/instance/cpu/utilization" AND metric.labels.instance_name="${cfg.vmName}"`,
          startTime: hourAgoIso,
          endTime: endIso,
          alignmentPeriod: "300s",
          perSeriesAligner: "ALIGN_MEAN",
        });
        const maxUtil = latestMaxPoint(series);
        base.vmCpuPercent1h = maxUtil !== null ? Number((maxUtil * 100).toFixed(1)) : 0;
      } catch (err) {
        base.errors.push(`VM CPU: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const [reqSeries, errSeries] = await Promise.all([
          queryMonitoringSeries(cfg.projectId, token, {
            filter: `metric.type="run.googleapis.com/request_count" AND resource.labels.service_name="${cfg.cloudRunService}"`,
            startTime: monthStartIso,
            endTime: endIso,
            alignmentPeriod: "86400s",
            perSeriesAligner: "ALIGN_SUM",
          }),
          queryMonitoringSeries(cfg.projectId, token, {
            filter: `metric.type="run.googleapis.com/request_count" AND resource.labels.service_name="${cfg.cloudRunService}" AND metric.labels.response_code_class="5xx"`,
            startTime: dayAgoIso,
            endTime: endIso,
            alignmentPeriod: "3600s",
            perSeriesAligner: "ALIGN_SUM",
          }),
        ]);
        base.cloudRunRequestsMonth = Math.max(0, Math.round(sumAllPoints(reqSeries)));
        base.cloudRun5xx24h = Math.max(0, Math.round(sumAllPoints(errSeries)));
      } catch (err) {
        base.errors.push(`Cloud Run 指标: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const [undeliveredSeries, oldestSeries] = await Promise.all([
          queryMonitoringSeries(cfg.projectId, token, {
            filter: `metric.type="pubsub.googleapis.com/subscription/num_undelivered_messages" AND resource.labels.subscription_id="${cfg.rtdnSub}"`,
            startTime: tenMinAgoIso,
            endTime: endIso,
            alignmentPeriod: "300s",
            perSeriesAligner: "ALIGN_MAX",
          }),
          queryMonitoringSeries(cfg.projectId, token, {
            filter: `metric.type="pubsub.googleapis.com/subscription/oldest_unacked_message_age" AND resource.labels.subscription_id="${cfg.rtdnSub}"`,
            startTime: tenMinAgoIso,
            endTime: endIso,
            alignmentPeriod: "300s",
            perSeriesAligner: "ALIGN_MAX",
          }),
        ]);
        base.pubsubUndelivered = Math.max(0, Math.round(latestMaxPoint(undeliveredSeries) ?? 0));
        base.pubsubOldestUnackedSec = Math.max(0, Math.round(latestMaxPoint(oldestSeries) ?? 0));
      } catch (err) {
        base.errors.push(`Pub/Sub RTDN: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const res = await gcpFetchJson<{
          items?: Array<{ name?: string; size?: string; timeCreated?: string; updated?: string }>;
        }>(
          `https://storage.googleapis.com/storage/v1/b/${encodeURIComponent(cfg.backupBucket)}/o?prefix=daily/&maxResults=100`,
          token
        );
        const items = Array.isArray(res.items) ? res.items : [];
        base.backupTotalCount = items.length;
        base.backupTotalBytes = items.reduce((sum, item) => sum + (Number(item.size) || 0), 0);
        if (items.length > 0) {
          const sorted = [...items].sort((a, b) => {
            const ta = new Date(a.timeCreated || a.updated || 0).getTime();
            const tb = new Date(b.timeCreated || b.updated || 0).getTime();
            return tb - ta;
          });
          const latest = sorted[0];
          const ts = latest.timeCreated || latest.updated || null;
          base.backupLatestName = latest.name || null;
          base.backupLatestAt = ts;
          base.backupLatestBytes = Number(latest.size) || 0;
          if (ts) {
            const ageMs = Math.max(0, now.getTime() - new Date(ts).getTime());
            base.backupAgeHours = Number((ageMs / 3_600_000).toFixed(1));
          }
        }
      } catch (err) {
        base.errors.push(`GCS 备份桶: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const repo = await gcpFetchJson<{ sizeBytes?: string }>(
          `https://artifactregistry.googleapis.com/v1/projects/${encodeURIComponent(cfg.projectId)}/locations/${encodeURIComponent(cfg.region)}/repositories/${encodeURIComponent(cfg.arRepo)}`,
          token
        );
        base.artifactRegistryBytes = Math.max(0, Number(repo.sizeBytes || 0));
      } catch (err) {
        base.errors.push(`Artifact Registry: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),

    (async () => {
      try {
        const list = await gcpFetchJson<{ secrets?: Array<{ name?: string }> }>(
          `https://secretmanager.googleapis.com/v1/projects/${encodeURIComponent(cfg.projectId)}/secrets?pageSize=50`,
          token
        );
        const secrets = Array.isArray(list.secrets) ? list.secrets : [];
        let enabledCount = 0;
        await Promise.all(
          secrets.map(async (secret) => {
            if (!secret.name) return;
            const versions = await gcpFetchJson<{ versions?: Array<{ state?: string }> }>(
              `https://secretmanager.googleapis.com/v1/${secret.name}/versions?filter=state:ENABLED&pageSize=100`,
              token
            );
            enabledCount += (versions.versions ?? []).filter((v) => v.state === "ENABLED").length;
          })
        );
        base.secretEnabledVersions = enabledCount;
      } catch (err) {
        base.errors.push(`Secret Manager: ${err instanceof Error ? err.message : String(err)}`);
      }
    })(),
  ];

  if (cfg.bqBillingTable && /^[A-Za-z0-9_.*-]+$/.test(cfg.bqBillingTable)) {
    tasks.push(
      (async () => {
        const invoiceMonth = billingWindow.invoiceMonth;
        const nowMs = now.getTime();
        if (
          cachedBqBilling &&
          cachedBqBilling.table === cfg.bqBillingTable &&
          cachedBqBilling.invoiceMonth === invoiceMonth &&
          cachedBqBilling.expiresAtMs > nowMs
        ) {
          base.bqMonthGrossUsd = cachedBqBilling.monthGrossUsd;
          base.bqMonthCreditsUsd = cachedBqBilling.monthCreditsUsd;
          base.bqMonthNetUsd = cachedBqBilling.monthNetUsd;
          base.bqYesterdayUsd = cachedBqBilling.yesterdayUsd;
          base.bqLatestExportAt = cachedBqBilling.latestExportAt;
          base.bqTablePending = cachedBqBilling.tablePending;
          base.bqServiceBreakdown = cachedBqBilling.breakdown;
          return;
        }
        try {
          const query = buildBqBillingQuery({
            bqBillingTable: cfg.bqBillingTable,
            partitionStartDate: billingWindow.partitionStartDate,
            invoiceMonth,
            projectId: cfg.projectId,
          });
          const res = await gcpFetchJson<{
            rows?: Array<{ f?: Array<{ v?: string | null }> }>;
          }>(
            `https://bigquery.googleapis.com/bigquery/v2/projects/${encodeURIComponent(cfg.projectId)}/queries`,
            token,
            {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ query, useLegacySql: false, timeoutMs: 7000 }),
            }
          );
          const rows = Array.isArray(res.rows) ? res.rows : [];
          if (rows.length === 0) {
            base.bqTablePending = true;
            cachedBqBilling = {
              expiresAtMs: nowMs + 30 * 60 * 1000,
              table: cfg.bqBillingTable,
              invoiceMonth,
              monthGrossUsd: null,
              monthCreditsUsd: null,
              monthNetUsd: null,
              yesterdayUsd: null,
              latestExportAt: null,
              tablePending: true,
              breakdown: [],
            };
            return;
          }
          let monthGrossTotal = 0;
          let monthCreditsTotal = 0;
          let monthNetTotal = 0;
          let yesterdayTotal = 0;
          let latestExportMs = 0;
          let latestExportIso: string | null = null;
          const breakdown: Array<{ service: string; netUsd: number; grossUsd: number; creditsUsd: number }> = [];
          for (const row of rows) {
            const service = String(row.f?.[0]?.v || "其他服务");
            const grossUsd = Number(row.f?.[1]?.v || 0);
            const creditsUsd = Number(row.f?.[2]?.v || 0);
            const netUsd = Number(row.f?.[3]?.v || 0);
            const yUsd = Number(row.f?.[4]?.v || 0);
            const exportIso = row.f?.[5]?.v ? String(row.f[5].v) : null;
            if (exportIso) {
              const ms = new Date(exportIso).getTime();
              if (Number.isFinite(ms) && ms > latestExportMs) {
                latestExportMs = ms;
                latestExportIso = exportIso;
              }
            }
            monthGrossTotal += grossUsd;
            monthCreditsTotal += creditsUsd;
            monthNetTotal += netUsd;
            yesterdayTotal += yUsd;
            if (Math.abs(grossUsd) >= 0.001 || Math.abs(netUsd) >= 0.001) {
              breakdown.push({
                service,
                grossUsd: Number(grossUsd.toFixed(2)),
                creditsUsd: Number(creditsUsd.toFixed(2)),
                netUsd: Number(netUsd.toFixed(2)),
              });
            }
          }
          base.bqMonthGrossUsd = Number(Math.max(0, monthGrossTotal).toFixed(2));
          base.bqMonthCreditsUsd = Number(monthCreditsTotal.toFixed(2));
          base.bqMonthNetUsd = Number(Math.max(0, monthNetTotal).toFixed(2));
          base.bqYesterdayUsd = Number(Math.max(0, yesterdayTotal).toFixed(2));
          base.bqLatestExportAt = latestExportIso ?? now.toISOString();
          base.bqServiceBreakdown = breakdown;
          cachedBqBilling = {
            expiresAtMs: nowMs + 60 * 60 * 1000,
            table: cfg.bqBillingTable,
            invoiceMonth,
            monthGrossUsd: base.bqMonthGrossUsd,
            monthCreditsUsd: base.bqMonthCreditsUsd,
            monthNetUsd: base.bqMonthNetUsd,
            yesterdayUsd: base.bqYesterdayUsd,
            latestExportAt: base.bqLatestExportAt,
            tablePending: false,
            breakdown,
          };
        } catch (err) {
          const msg = err instanceof Error ? err.message : String(err);
          // Cloud Billing creates the export table lazily after initial enablement.
          if (msg.includes("HTTP 404") || /Not found:\s*Table/i.test(msg)) {
            base.bqTablePending = true;
            cachedBqBilling = {
              expiresAtMs: nowMs + 30 * 60 * 1000,
              table: cfg.bqBillingTable,
              invoiceMonth,
              monthGrossUsd: null,
              monthCreditsUsd: null,
              monthNetUsd: null,
              yesterdayUsd: null,
              latestExportAt: null,
              tablePending: true,
              breakdown: [],
            };
          } else {
            base.errors.push(`BigQuery 账单: ${msg}`);
          }
        }
      })()
    );
  }

  await Promise.all(tasks);
  return base;
}

export async function controlGcpVm(
  action: "stop" | "start",
  env: Record<string, string | undefined> = process.env
): Promise<{ ok: boolean; operationName?: string; error?: string }> {
  const cfg = getGcpTargetConfig(env);
  const token = await getGcpAccessToken(env);
  if (!token) {
    return { ok: false, error: "当前环境无法获取 GCP IAM 访问令牌（仅 Cloud Run / 配置 GCP_ACCESS_TOKEN 时可用）" };
  }
  try {
    const url = `https://compute.googleapis.com/compute/v1/projects/${encodeURIComponent(cfg.projectId)}/zones/${encodeURIComponent(cfg.zone)}/instances/${encodeURIComponent(cfg.vmName)}/${action}`;
    const op = await gcpFetchJson<{ name?: string; status?: string }>(url, token, { method: "POST" }, 12000);
    return { ok: true, operationName: op.name || action };
  } catch (err) {
    return { ok: false, error: err instanceof Error ? err.message : String(err) };
  }
}
