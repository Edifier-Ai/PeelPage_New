import crypto from "crypto";
import tls from "tls";
import { loadClientOpsConfig, recordAuditLog, saveClientOpsConfig } from "./backend";
import { fetchCloudflareMetrics } from "./cloudflare";
import { controlGcpVm, fetchGcpMetrics, getGcpTargetConfig } from "./gcp";
import { dispatchOpsNotification } from "./monitor-notify";
import {
  DEFAULT_MONITOR_CONFIG,
  type AlertCheckItem,
  type AlertEventRow,
  type AlertSeverity,
  type AlertStateRow,
  type BillingSnapshot,
  type BudgetStatus,
  type CircuitActionDecision,
  type CloudflareMetricsSnapshot,
  type CostLineItem,
  type DbHealthSnapshot,
  type EndpointProbeResult,
  type GcpMetricsSnapshot,
  type MonitorConfig,
  type MonitorDashboardData,
  type QuotaBar,
} from "./monitor-types";
import { loadStore, saveStore, usingRemote } from "./store";
import { AdminError } from "./types";

const BYTES_PER_GB = 1024 * 1024 * 1024;
const BYTES_PER_MB = 1024 * 1024;
const GCP_FREE_EGRESS_GB = 200;
const GCP_FREE_AR_MB = 500;
const GCP_FREE_SECRETS = 6;
const GCP_FREE_CLOUD_RUN_REQS = 2_000_000;
const CF_R2_FREE_GB = 10;
const CF_R2_FREE_CLASS_A = 1_000_000;
const CF_R2_FREE_CLASS_B = 10_000_000;

const E2_MEDIUM_HOURLY_USD = 0.0335;
const PD_BALANCED_GB_MONTHLY_USD = 0.1;
const IN_USE_EXTERNAL_IP_HOURLY_USD = 0.005;
const EXTRA_EGRESS_PER_GB_USD = 0.085;
const EXTRA_AR_PER_GB_USD = 0.1;
const EXTRA_SECRET_VERSION_USD = 0.06;

const CURRENCY_TO_USD_RATES: Record<string, number> = {
  USD: 1,
  SGD: 0.745,
  CNY: 0.138,
  HKD: 0.128,
  EUR: 1.08,
  GBP: 1.27,
  JPY: 0.0066,
};

export function convertToUsd(amount: number, currencyCode: string | null | undefined): number {
  const code = (currencyCode || "USD").trim().toUpperCase();
  const rate = CURRENCY_TO_USD_RATES[code] ?? 1;
  return Number((amount * rate).toFixed(4));
}

const SEVERITY_RANK: Record<AlertSeverity, number> = {
  ok: 0,
  warn: 1,
  crit: 2,
};

export function utcMonthKey(date: Date = new Date()): string {
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, "0")}`;
}

export function billingMonthKey(date: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    year: "numeric",
    month: "2-digit",
    timeZone: "America/Los_Angeles",
  }).formatToParts(date);
  const year = parts.find((p) => p.type === "year")?.value ?? String(date.getUTCFullYear());
  const month = parts.find((p) => p.type === "month")?.value ?? String(date.getUTCMonth() + 1).padStart(2, "0");
  return `${year}-${month}`;
}

function billingMonthRangeMs(date: Date): { billingMonth: string; monthStartMs: number; nextMonthStartMs: number } {
  const billingMonth = billingMonthKey(date);
  const [yStr, mStr] = billingMonth.split("-");
  const year = Number(yStr);
  const month = Number(mStr);
  const offsetHoursAt = (y: number, m: number) => {
    const probe = new Date(Date.UTC(y, m - 1, 1, 12, 0, 0));
    const laHour =
      Number(
        new Intl.DateTimeFormat("en-US", {
          hour: "2-digit",
          hour12: false,
          timeZone: "America/Los_Angeles",
        }).format(probe)
      ) % 24;
    return 12 - laHour; // 8 for PST, 7 for PDT
  };
  const nextYear = month === 12 ? year + 1 : year;
  const nextMonth = month === 12 ? 1 : month + 1;
  const monthStartMs = Date.UTC(year, month - 1, 1, offsetHoursAt(year, month), 0, 0);
  const nextMonthStartMs = Date.UTC(nextYear, nextMonth - 1, 1, offsetHoursAt(nextYear, nextMonth), 0, 0);
  return { billingMonth, monthStartMs, nextMonthStartMs };
}

export function formatBytes(bytes: number | null | undefined): string {
  if (bytes === null || bytes === undefined || !Number.isFinite(bytes)) return "—";
  if (bytes < 1024) return `${Math.round(bytes)} B`;
  if (bytes < BYTES_PER_MB) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < BYTES_PER_GB) return `${(bytes / BYTES_PER_MB).toFixed(1)} MB`;
  return `${(bytes / BYTES_PER_GB).toFixed(2)} GB`;
}

export function formatUsd(amount: number | null | undefined): string {
  if (amount === null || amount === undefined || !Number.isFinite(amount)) return "—";
  return `$${amount.toFixed(2)}`;
}

export function formatSignedUsd(amount: number | null | undefined): string {
  if (amount === null || amount === undefined || !Number.isFinite(amount)) return "—";
  const prefix = amount < 0 ? "-" : "";
  return `${prefix}$${Math.abs(amount).toFixed(2)}`;
}

export function formatBillingTime(iso: string | null | undefined): string {
  if (!iso) return "—";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "—";
  const parts = new Intl.DateTimeFormat("en-CA", {
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
    timeZone: "Asia/Shanghai",
  }).formatToParts(d);
  const pick = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  return `${pick("year")}-${pick("month")}-${pick("day")} ${pick("hour")}:${pick("minute")}`;
}

async function supabaseRest<T>(pathname: string, init: RequestInit = {}, timeoutMs = 6_000): Promise<T> {
  const root = (process.env.SUPABASE_URL || "").trim().replace(/\/$/, "");
  const key = (process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();
  if (!root || !key) {
    throw new AdminError("缺少 Supabase 连接配置");
  }
  const response = await fetch(`${root}${pathname}`, {
    ...init,
    signal: init.signal ?? AbortSignal.timeout(timeoutMs),
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
      ...(init.headers || {}),
    },
  });
  const text = await response.text();
  if (!response.ok) {
    throw new Error(`Supabase HTTP ${response.status}: ${text.slice(0, 180)}`);
  }
  return (text ? JSON.parse(text) : null) as T;
}

function toNumber(value: unknown, fallback: number): number {
  const n = typeof value === "number" ? value : Number(value);
  return Number.isFinite(n) ? n : fallback;
}

function defaultAlertEmail(): string {
  return (process.env.OPS_ALERT_EMAIL || "").trim() || DEFAULT_MONITOR_CONFIG.alert_email;
}

function normalizeMonitorConfig(raw: Partial<MonitorConfig> | null | undefined): MonitorConfig {
  const base = { ...DEFAULT_MONITOR_CONFIG, alert_email: defaultAlertEmail() };
  if (!raw) return base;
  const state =
    raw.circuit_state === "countdown" ||
    raw.circuit_state === "stopped" ||
    raw.circuit_state === "overridden"
      ? raw.circuit_state
      : "normal";
  return {
    monthly_budget_usd: Math.max(1, toNumber(raw.monthly_budget_usd, base.monthly_budget_usd)),
    warn_percent: Math.round(toNumber(raw.warn_percent, base.warn_percent)),
    crit_percent: Math.round(toNumber(raw.crit_percent, base.crit_percent)),
    hard_stop_percent: Math.round(toNumber(raw.hard_stop_percent, base.hard_stop_percent)),
    hard_stop_grace_hours: Math.round(toNumber(raw.hard_stop_grace_hours, base.hard_stop_grace_hours)),
    auto_stop_enabled: typeof raw.auto_stop_enabled === "boolean" ? raw.auto_stop_enabled : base.auto_stop_enabled,
    alert_email: typeof raw.alert_email === "string" && raw.alert_email.trim() ? raw.alert_email.trim() : base.alert_email,
    alert_cooldown_minutes: Math.round(toNumber(raw.alert_cooldown_minutes, base.alert_cooldown_minutes)),
    disk_warn_percent: Math.round(toNumber(raw.disk_warn_percent, base.disk_warn_percent)),
    disk_crit_percent: Math.round(toNumber(raw.disk_crit_percent, base.disk_crit_percent)),
    egress_warn_gb: Math.round(toNumber(raw.egress_warn_gb, base.egress_warn_gb)),
    egress_crit_gb: Math.round(toNumber(raw.egress_crit_gb, base.egress_crit_gb)),
    db_conn_warn_percent: Math.round(toNumber(raw.db_conn_warn_percent, base.db_conn_warn_percent)),
    db_conn_crit_percent: Math.round(toNumber(raw.db_conn_crit_percent, base.db_conn_crit_percent)),
    backup_max_age_hours: Math.round(toNumber(raw.backup_max_age_hours, base.backup_max_age_hours)),
    signup_1h_warn: Math.round(toNumber(raw.signup_1h_warn, base.signup_1h_warn)),
    signup_1h_crit: Math.round(toNumber(raw.signup_1h_crit, base.signup_1h_crit)),
    circuit_state: state,
    circuit_month: typeof raw.circuit_month === "string" ? raw.circuit_month : "",
    circuit_triggered_at: typeof raw.circuit_triggered_at === "string" ? raw.circuit_triggered_at : null,
    circuit_stop_scheduled_at: typeof raw.circuit_stop_scheduled_at === "string" ? raw.circuit_stop_scheduled_at : null,
    circuit_stopped_at: typeof raw.circuit_stopped_at === "string" ? raw.circuit_stopped_at : null,
    circuit_overridden_at: typeof raw.circuit_overridden_at === "string" ? raw.circuit_overridden_at : null,
    circuit_overridden_by: typeof raw.circuit_overridden_by === "string" ? raw.circuit_overridden_by : null,
    circuit_override_note: typeof raw.circuit_override_note === "string" ? raw.circuit_override_note : null,
    updated_at: typeof raw.updated_at === "string" ? raw.updated_at : undefined,
  };
}

export function validateMonitorConfigInput(config: MonitorConfig): void {
  if (!Number.isFinite(config.monthly_budget_usd) || config.monthly_budget_usd < 1 || config.monthly_budget_usd > 100_000) {
    throw new AdminError("月度预算必须在 $1 至 $100,000 之间");
  }
  if (config.warn_percent < 10 || config.warn_percent >= config.crit_percent) {
    throw new AdminError("预警比例必须大于等于 10% 且小于严重告警比例");
  }
  if (config.crit_percent > config.hard_stop_percent || config.hard_stop_percent < 100 || config.hard_stop_percent > 500) {
    throw new AdminError("熔断比例必须在 100% 至 500% 之间，且不低于严重告警比例");
  }
  if (config.hard_stop_grace_hours < 0 || config.hard_stop_grace_hours > 168) {
    throw new AdminError("停机缓冲时长必须在 0 至 168 小时之间");
  }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(config.alert_email)) {
    throw new AdminError("告警邮箱格式不正确");
  }
  if (config.alert_cooldown_minutes < 5 || config.alert_cooldown_minutes > 10080) {
    throw new AdminError("告警冷却时长必须在 5 至 10080 分钟之间");
  }
  if (config.disk_warn_percent < 30 || config.disk_warn_percent >= config.disk_crit_percent || config.disk_crit_percent > 99) {
    throw new AdminError("磁盘预警与严重阈值设置不合法");
  }
  if (config.egress_warn_gb < 1 || config.egress_warn_gb >= config.egress_crit_gb) {
    throw new AdminError("公网出站流量预警阈值必须小于严重阈值");
  }
  if (config.db_conn_warn_percent < 20 || config.db_conn_warn_percent >= config.db_conn_crit_percent || config.db_conn_crit_percent > 99) {
    throw new AdminError("数据库连接预警与严重阈值设置不合法");
  }
  if (config.backup_max_age_hours < 1 || config.backup_max_age_hours > 168) {
    throw new AdminError("备份最大允许间隔必须在 1 至 168 小时之间");
  }
  if (config.signup_1h_warn < 1 || config.signup_1h_warn >= config.signup_1h_crit) {
    throw new AdminError("每小时注册数预警阈值必须小于严重阈值");
  }
}

export async function loadMonitorConfigDetailed(): Promise<{ ok: boolean; config: MonitorConfig; error: string | null }> {
  if (usingRemote()) {
    try {
      const rows = await supabaseRest<Array<Partial<MonitorConfig>>>(
        "/rest/v1/ops_monitor_config?id=eq.1&select=*"
      );
      return { ok: true, config: normalizeMonitorConfig(rows?.[0]), error: null };
    } catch (err) {
      return {
        ok: false,
        config: { ...DEFAULT_MONITOR_CONFIG, alert_email: defaultAlertEmail() },
        error: err instanceof Error ? err.message : String(err),
      };
    }
  }
  const store = loadStore();
  return { ok: true, config: normalizeMonitorConfig(store.monitorConfig), error: null };
}

export async function loadMonitorConfig(): Promise<MonitorConfig> {
  const res = await loadMonitorConfigDetailed();
  return res.config;
}

export async function saveMonitorConfig(patch: Partial<MonitorConfig>): Promise<MonitorConfig> {
  const current = await loadMonitorConfig();
  const next = normalizeMonitorConfig({
    ...current,
    ...patch,
    updated_at: new Date().toISOString(),
  });
  validateMonitorConfigInput(next);

  if (usingRemote()) {
    await supabaseRest("/rest/v1/ops_monitor_config?on_conflict=id", {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
      body: JSON.stringify({ id: 1, ...next }),
    });
    return next;
  }

  const store = loadStore();
  store.monitorConfig = next;
  saveStore(store);
  return next;
}

export async function loadAlertStatesDetailed(): Promise<{ ok: boolean; states: Map<string, AlertStateRow>; error: string | null }> {
  const map = new Map<string, AlertStateRow>();
  if (usingRemote()) {
    try {
      const rows = await supabaseRest<AlertStateRow[]>("/rest/v1/ops_alert_states?select=*");
      for (const row of rows ?? []) {
        map.set(row.alert_key, row);
      }
      return { ok: true, states: map, error: null };
    } catch (err) {
      return { ok: false, states: map, error: err instanceof Error ? err.message : String(err) };
    }
  }
  const store = loadStore();
  for (const row of store.monitorAlertStates ?? []) {
    map.set(row.alert_key, row);
  }
  return { ok: true, states: map, error: null };
}

export async function loadAlertStates(): Promise<Map<string, AlertStateRow>> {
  const res = await loadAlertStatesDetailed();
  return res.states;
}

async function saveAlertStates(states: AlertStateRow[]): Promise<void> {
  if (states.length === 0) return;
  if (usingRemote()) {
    await supabaseRest("/rest/v1/ops_alert_states?on_conflict=alert_key", {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
      body: JSON.stringify(states),
    });
    return;
  }
  const store = loadStore();
  const map = new Map((store.monitorAlertStates ?? []).map((s) => [s.alert_key, s]));
  for (const row of states) {
    map.set(row.alert_key, row);
  }
  store.monitorAlertStates = Array.from(map.values());
  saveStore(store);
}

export async function listRecentAlertEvents(limit = 40): Promise<AlertEventRow[]> {
  if (usingRemote()) {
    try {
      const rows = await supabaseRest<Array<Record<string, unknown>>>(
        `/rest/v1/ops_alert_events?select=*&order=created_at.desc&limit=${Math.min(100, Math.max(1, limit))}`
      );
      return (rows ?? []).map((r) => ({
        id: String(r.id ?? ""),
        alert_key: String(r.alert_key ?? ""),
        severity: (r.severity as AlertEventRow["severity"]) || "warn",
        title: String(r.title ?? ""),
        message: String(r.message ?? ""),
        channel: String(r.channel ?? ""),
        delivered: Boolean(r.delivered),
        metadata: typeof r.metadata === "object" && r.metadata !== null ? (r.metadata as Record<string, unknown>) : {},
        created_at: String(r.created_at ?? ""),
      }));
    } catch {
      return [];
    }
  }
  const store = loadStore();
  return [...(store.monitorAlertEvents ?? [])]
    .sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime())
    .slice(0, limit);
}

export async function recordAlertEvent(event: Omit<AlertEventRow, "id" | "created_at">): Promise<void> {
  const nowIso = new Date().toISOString();
  if (usingRemote()) {
    try {
      await supabaseRest("/rest/v1/ops_alert_events", {
        method: "POST",
        headers: { Prefer: "return=minimal" },
        body: JSON.stringify({
          alert_key: event.alert_key,
          severity: event.severity,
          title: event.title,
          message: event.message,
          channel: event.channel,
          delivered: event.delivered,
          metadata: event.metadata ?? {},
        }),
      });
    } catch (err) {
      console.error("[peelpage-monitor] Failed to persist alert event:", err);
    }
    return;
  }
  const store = loadStore();
  const next: AlertEventRow = {
    id: crypto.randomUUID(),
    ...event,
    created_at: nowIso,
  };
  store.monitorAlertEvents = [next, ...(store.monitorAlertEvents ?? [])].slice(0, 100);
  saveStore(store);
}

export async function recordBudgetSnapshot(snapshot: Omit<BillingSnapshot, "recorded_at"> & { raw_payload?: Record<string, unknown> }): Promise<void> {
  const nowIso = new Date().toISOString();
  if (usingRemote()) {
    await supabaseRest("/rest/v1/ops_budget_snapshots", {
      method: "POST",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify({
        source: snapshot.source,
        billing_month: snapshot.billing_month,
        cost_amount: snapshot.cost_amount,
        budget_amount: snapshot.budget_amount,
        currency_code: snapshot.currency_code || "USD",
        threshold_exceeded: snapshot.threshold_exceeded,
        cost_interval_start: snapshot.cost_interval_start,
        raw_payload: snapshot.raw_payload ?? {},
      }),
    });
    return;
  }
  const store = loadStore();
  const row: BillingSnapshot = {
    source: snapshot.source,
    billing_month: snapshot.billing_month,
    cost_amount: snapshot.cost_amount,
    budget_amount: snapshot.budget_amount,
    currency_code: snapshot.currency_code || "USD",
    threshold_exceeded: snapshot.threshold_exceeded,
    cost_interval_start: snapshot.cost_interval_start,
    recorded_at: nowIso,
  };
  store.monitorBudgetSnapshots = [row, ...(store.monitorBudgetSnapshots ?? [])].slice(0, 60);
  saveStore(store);
}

export async function loadDbHealthSnapshotDetailed(): Promise<{
  ok: boolean;
  snapshot: DbHealthSnapshot | null;
  error: string | null;
}> {
  if (usingRemote()) {
    try {
      const res = await supabaseRest<DbHealthSnapshot>("/rest/v1/rpc/service_ops_health_snapshot", {
        method: "POST",
        body: JSON.stringify({}),
      });
      return { ok: true, snapshot: res ?? null, error: null };
    } catch (err) {
      return { ok: false, snapshot: null, error: err instanceof Error ? err.message : String(err) };
    }
  }
  const store = loadStore();
  const month = billingMonthKey();
  const billingRows = (store.monitorBudgetSnapshots ?? []).filter((b) => b.billing_month === month);
  const official = billingRows.find((b) => b.source === "gcp_budget_pubsub" || b.source === "gcp_bigquery") ?? null;
  const nowIso = new Date().toISOString();
  return {
    ok: true,
    error: null,
    snapshot: {
      collected_at: nowIso,
      db: {
        size_bytes: 28 * BYTES_PER_MB,
        total_connections: 12,
        active_connections: 2,
        max_connections: 100,
        cache_hit_ratio: 99.8,
        top_tables: [
          { table_name: "public.fish_ledger", total_bytes: 4 * BYTES_PER_MB, approx_rows: store.ledger.length },
          { table_name: "public.user_profiles", total_bytes: 2 * BYTES_PER_MB, approx_rows: store.users.length },
        ],
      },
      storage: {
        object_count: store.packs.length,
        total_bytes: store.packs.length * 420 * 1024,
      },
      activity: {
        signups_1h: 0,
        signups_24h: store.users.length,
        anonymous_signups_24h: store.users.length,
        total_users: store.users.length,
        active_pro_users: store.users.filter((u) => u.is_pro).length,
        purchases_active_24h: 0,
        purchases_inactive_24h: 0,
        fish_issued_24h: store.ledger.filter((l) => l.delta > 0).reduce((s, l) => s + l.delta, 0),
        ad_topup_count_24h: store.ledger.filter((l) => l.reason_type === "ad_fish_topup").length,
        ad_topup_max_user_24h: 0,
        audit_events_24h: store.audit.length,
      },
      latest_heartbeat: {
        host_name: "peelpage-api (本地模拟)",
        disk_total_bytes: 50 * BYTES_PER_GB,
        disk_used_bytes: 11 * BYTES_PER_GB,
        disk_used_percent: 22,
        mem_total_mb: 3908,
        mem_available_mb: 2741,
        mem_used_percent: 29.8,
        swap_total_mb: 2047,
        swap_used_mb: 0,
        load_1m: 0.08,
        load_5m: 0.12,
        uptime_seconds: 86400,
        containers: [
          { name: "caddy", state: "running", health: "healthy", restarts: 0 },
          { name: "kong", state: "running", health: "healthy", restarts: 0 },
          { name: "db", state: "running", health: "healthy", restarts: 0 },
          { name: "auth", state: "running", health: "healthy", restarts: 0 },
          { name: "rest", state: "running", health: "running", restarts: 0 },
          { name: "storage", state: "running", health: "healthy", restarts: 0 },
          { name: "functions", state: "running", health: "healthy", restarts: 0 },
        ],
        apple_jwt_days_left: null,
        storage_backend: "s3",
        recorded_at: nowIso,
      },
      recent_heartbeats: [],
      latest_billing_snapshot: official,
      recent_billing_snapshots: billingRows.slice(0, 30).reverse(),
    },
  };
}

export async function loadDbHealthSnapshot(): Promise<DbHealthSnapshot | null> {
  const res = await loadDbHealthSnapshotDetailed();
  return res.snapshot;
}

function checkTlsDaysRemaining(hostname: string, timeoutMs = 4000): Promise<number | null> {
  return new Promise((resolve) => {
    let settled = false;
    const finish = (value: number | null) => {
      if (settled) return;
      settled = true;
      resolve(value);
    };
    const socket = tls.connect(
      {
        host: hostname,
        port: 443,
        servername: hostname,
        rejectUnauthorized: false,
      },
      () => {
        try {
          const cert = socket.getPeerCertificate();
          if (cert && cert.valid_to) {
            const expMs = new Date(cert.valid_to).getTime();
            if (Number.isFinite(expMs)) {
              const days = Math.floor((expMs - Date.now()) / 86_400_000);
              socket.end();
              finish(days);
              return;
            }
          }
        } catch {
          // Ignore cert parsing errors
        }
        socket.end();
        finish(null);
      }
    );
    socket.setTimeout(timeoutMs, () => {
      socket.destroy();
      finish(null);
    });
    socket.on("error", () => {
      socket.destroy();
      finish(null);
    });
  });
}

export async function probeEndpoints(
  env: Record<string, string | undefined> = process.env
): Promise<EndpointProbeResult[]> {
  if (env.OPS_SKIP_EXTERNAL_PROBES === "1" || (!usingRemote() && env.NODE_ENV === "test")) {
    return [
      {
        id: "api_health",
        label: "API 网关 (/health)",
        url: "https://api-peelpage.poyocraft.com/health",
        ok: true,
        status: 200,
        latencyMs: 42,
        tlsDaysLeft: 78,
        error: null,
      },
      {
        id: "functions_health",
        label: "Edge Functions (_health)",
        url: "https://api-peelpage.poyocraft.com/functions/v1/_health",
        ok: true,
        status: 200,
        latencyMs: 55,
        tlsDaysLeft: 78,
        error: null,
      },
      {
        id: "app_ads_txt",
        label: "广告验权文件 (app-ads.txt)",
        url: "https://poyocraft.com/app-ads.txt",
        ok: true,
        status: 200,
        latencyMs: 36,
        tlsDaysLeft: 65,
        error: null,
      },
    ];
  }

  const apiBase = (env.SUPABASE_URL || "https://api-peelpage.poyocraft.com").trim().replace(/\/$/, "");
  const siteBase = (env.SITE_PUBLIC_URL || "https://poyocraft.com").trim().replace(/\/$/, "");
  const targets = [
    { id: "api_health", label: "API 网关 (/health)", url: `${apiBase}/health`, checkTls: true },
    { id: "functions_health", label: "Edge Functions (_health)", url: `${apiBase}/functions/v1/_health`, checkTls: false },
    { id: "app_ads_txt", label: "广告验权文件 (app-ads.txt)", url: `${siteBase}/app-ads.txt`, checkTls: true },
    { id: "site_root", label: "合规官网 (poyocraft.com)", url: `${siteBase}/`, checkTls: false },
  ];

  const tlsCache = new Map<string, Promise<number | null>>();
  const getTlsDays = (urlStr: string): Promise<number | null> => {
    try {
      const parsed = new URL(urlStr);
      if (parsed.protocol !== "https:") return Promise.resolve(null);
      const existing = tlsCache.get(parsed.hostname);
      if (existing) return existing;
      const promise = checkTlsDaysRemaining(parsed.hostname);
      tlsCache.set(parsed.hostname, promise);
      return promise;
    } catch {
      return Promise.resolve(null);
    }
  };

  const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
  const maxAttempts = env.NODE_ENV === "test" ? 1 : 3;

  return Promise.all(
    targets.map(async (target) => {
      let lastResult: EndpointProbeResult | null = null;
      const tlsPromise = target.checkTls ? getTlsDays(target.url) : Promise.resolve(null);
      for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
        const started = Date.now();
        try {
          const res = await fetch(target.url, {
            method: "GET",
            signal: AbortSignal.timeout(8000),
            headers: { "User-Agent": "PeelPage-Admin-Monitor/1.0" },
          });
          const latencyMs = Date.now() - started;
          const tlsDaysLeft = await tlsPromise;
          lastResult = {
            id: target.id,
            label: target.label,
            url: target.url,
            ok: res.ok,
            status: res.status,
            latencyMs,
            tlsDaysLeft,
            error: res.ok ? null : `HTTP ${res.status}`,
          };
          if (res.ok) return lastResult;
        } catch (err) {
          lastResult = {
            id: target.id,
            label: target.label,
            url: target.url,
            ok: false,
            status: null,
            latencyMs: Date.now() - started,
            tlsDaysLeft: null,
            error: err instanceof Error ? err.message : String(err),
          };
        }
        if (attempt < maxAttempts) {
          await sleep(1500);
        }
      }
      return lastResult!;
    })
  );
}

export function computeBudgetStatus(
  config: MonitorConfig,
  gcp: GcpMetricsSnapshot,
  latestBilling: BillingSnapshot | null,
  now: Date = new Date()
): BudgetStatus {
  const { billingMonth, monthStartMs, nextMonthStartMs } = billingMonthRangeMs(now);
  const totalMonthHours = (nextMonthStartMs - monthStartMs) / 3_600_000;
  const monthElapsedHours = Math.max(1, (now.getTime() - monthStartMs) / 3_600_000);
  const remainingHours = Math.max(0, (nextMonthStartMs - now.getTime()) / 3_600_000);

  const parsedVmCreatedMs = gcp.vmCreatedAt ? new Date(gcp.vmCreatedAt).getTime() : NaN;
  const hasValidVmCreated = Number.isFinite(parsedVmCreatedMs);
  const billableStartMs = hasValidVmCreated
    ? Math.min(now.getTime(), Math.max(monthStartMs, parsedVmCreatedMs))
    : monthStartMs;
  const billableHours = hasValidVmCreated
    ? Math.max(0, (now.getTime() - billableStartMs) / 3_600_000)
    : monthElapsedHours;
  const billableRatio = Math.min(1, billableHours / totalMonthHours);

  const vmRunning = gcp.vmStatus !== "TERMINATED" && gcp.vmStatus !== "STOPPED";
  const vmComputeUsd = vmRunning ? billableHours * E2_MEDIUM_HOURLY_USD : 0;
  const diskUsd = gcp.vmDiskGb * PD_BALANCED_GB_MONTHLY_USD * billableRatio;
  // GCP bills in-use external IPv4 on Standard VMs at $0.005/hour whether running or stopped while attached.
  const externalIpUsd = billableHours * IN_USE_EXTERNAL_IP_HOURLY_USD;
  const egressGb = (gcp.vmEgressMonthBytes ?? 0) / BYTES_PER_GB;
  const paidEgressGb = Math.max(0, egressGb - GCP_FREE_EGRESS_GB);
  const egressUsd = paidEgressGb * EXTRA_EGRESS_PER_GB_USD;
  const arGb = (gcp.artifactRegistryBytes ?? 0) / BYTES_PER_GB;
  const paidArGb = Math.max(0, arGb - 0.5);
  const arUsd = paidArGb * EXTRA_AR_PER_GB_USD * billableRatio;
  const paidSecrets = Math.max(0, (gcp.secretEnabledVersions ?? 0) - GCP_FREE_SECRETS);
  const secretsUsd = paidSecrets * EXTRA_SECRET_VERSION_USD * billableRatio;

  const estimatedCostUsd = Number(
    (vmComputeUsd + diskUsd + externalIpUsd + egressUsd + arUsd + secretsUsd).toFixed(2)
  );
  const estimatedAsOf = gcp.collectedAt || now.toISOString();
  const vmCreatedAt = hasValidVmCreated ? new Date(parsedVmCreatedMs).toISOString() : null;
  const bqTablePending = Boolean(gcp.bqTablePending);

  let officialCostUsd: number | null = null;
  let officialSource: BudgetStatus["officialSource"] = null;
  let officialUpdatedAt: string | null = null;
  let bqGrossCostUsd: number | null = null;
  let bqCreditsUsd: number | null = null;
  let netPayableUsd: number | null = null;

  const hasBqGross =
    gcp.bqMonthGrossUsd !== null &&
    gcp.bqMonthGrossUsd !== undefined &&
    Number.isFinite(gcp.bqMonthGrossUsd);
  const hasBqNet =
    gcp.bqMonthNetUsd !== null &&
    gcp.bqMonthNetUsd !== undefined &&
    Number.isFinite(gcp.bqMonthNetUsd);

  if (hasBqGross || hasBqNet) {
    // Evaluate budget risk on gross spend (pre-credits) so Free Trial credits never mask abnormal usage.
    officialCostUsd = hasBqGross ? Number(gcp.bqMonthGrossUsd) : Number(gcp.bqMonthNetUsd);
    officialSource = "gcp_bigquery";
    officialUpdatedAt = gcp.bqLatestExportAt || estimatedAsOf;
    bqGrossCostUsd = hasBqGross ? Number(gcp.bqMonthGrossUsd) : null;
    bqCreditsUsd =
      gcp.bqMonthCreditsUsd !== null && gcp.bqMonthCreditsUsd !== undefined && Number.isFinite(gcp.bqMonthCreditsUsd)
        ? Number(gcp.bqMonthCreditsUsd)
        : null;
    netPayableUsd = hasBqNet ? Number(gcp.bqMonthNetUsd) : null;
  } else if (latestBilling && latestBilling.billing_month === billingMonth) {
    officialCostUsd = Number(
      convertToUsd(toNumber(latestBilling.cost_amount, 0), latestBilling.currency_code).toFixed(2)
    );
    officialSource = latestBilling.source === "gcp_bigquery" ? "gcp_bigquery" : "gcp_budget_pubsub";
    officialUpdatedAt = latestBilling.recorded_at;
  }

  const effectiveCostUsd = officialCostUsd !== null ? officialCostUsd : estimatedCostUsd;
  const billingAsOf = officialUpdatedAt || estimatedAsOf;
  const billingBasisLabel =
    officialSource === "gcp_bigquery"
      ? "BigQuery 官方原价实账"
      : officialSource === "gcp_budget_pubsub"
        ? "GCP 官方预算推送（原价口径）"
        : bqTablePending
          ? "目录价估算（含固定 IP · 等待官方账单同步）"
          : "目录价估算（含固定 IP）";

  const fixedCostUsd = vmComputeUsd + diskUsd + externalIpUsd + arUsd + secretsUsd;
  const fixedRatePerHour = billableHours > 0 ? fixedCostUsd / Math.max(1, billableHours) : 0;
  const egressRatePerHour = egressUsd / Math.max(24, billableHours);

  let projectedMonthEndUsd: number;
  if (officialCostUsd !== null && effectiveCostUsd > 0) {
    const denomHours = Math.max(24, billableHours);
    projectedMonthEndUsd = Number(
      Math.max(effectiveCostUsd, effectiveCostUsd + (effectiveCostUsd / denomHours) * remainingHours).toFixed(2)
    );
  } else {
    projectedMonthEndUsd = Number(
      Math.max(effectiveCostUsd, effectiveCostUsd + (fixedRatePerHour + egressRatePerHour) * remainingHours).toFixed(2)
    );
  }

  const budgetUsd = config.monthly_budget_usd;
  const usedPercent = Number(((effectiveCostUsd / budgetUsd) * 100).toFixed(1));
  const warnUsd = Number(((budgetUsd * config.warn_percent) / 100).toFixed(2));
  const critUsd = Number(((budgetUsd * config.crit_percent) / 100).toFixed(2));
  const hardStopUsd = Number(((budgetUsd * config.hard_stop_percent) / 100).toFixed(2));

  let status: BudgetStatus["status"] = "ok";
  if (effectiveCostUsd >= hardStopUsd) {
    status = "hard_stop";
  } else if (effectiveCostUsd >= critUsd) {
    status = "crit";
  } else if (effectiveCostUsd >= warnUsd) {
    status = "warn";
  }

  const vmHoursRounded = Math.round(billableHours);
  const vmSinceLabel =
    hasValidVmCreated && parsedVmCreatedMs > monthStartMs
      ? `自 ${formatBillingTime(vmCreatedAt)} 创建起运行 ${vmHoursRounded} 小时`
      : `按本月已运行 ${vmHoursRounded} 小时`;

  const breakdown: CostLineItem[] =
    officialSource === "gcp_bigquery"
      ? gcp.bqServiceBreakdown.length > 0
        ? gcp.bqServiceBreakdown.map((item) => {
            const hasGross = typeof item.grossUsd === "number" && Number.isFinite(item.grossUsd);
            const hasCredits =
              typeof item.creditsUsd === "number" && Number.isFinite(item.creditsUsd) && Math.abs(item.creditsUsd) >= 0.005;
            const displayAmount = hasGross ? item.grossUsd! : item.netUsd;
            const detail = hasGross
              ? hasCredits
                ? `赠金抵扣 ${formatSignedUsd(item.creditsUsd)} · 实付 ${formatUsd(item.netUsd)}`
                : `无赠金抵扣 · 实付 ${formatUsd(item.netUsd)}`
              : "BigQuery 官方实账";
            return {
              name: item.service,
              amountUsd: displayAmount,
              grossUsd: item.grossUsd,
              creditsUsd: item.creditsUsd,
              asOf: billingAsOf,
              note: detail,
            };
          })
        : [
            {
              name: "当月官方原价实账汇总",
              amountUsd: effectiveCostUsd,
              asOf: billingAsOf,
              note: `BigQuery 官方实账（扣赠金实付 ${formatUsd(netPayableUsd)}）`,
            },
          ]
      : officialSource === "gcp_budget_pubsub"
        ? [
            {
              name: "GCP 官方累计原价（预算推送）",
              amountUsd: effectiveCostUsd,
              asOf: billingAsOf,
              note: `来自 GCP Cloud Billing Budget 推送（未扣赠金原价）；分项明细待 BigQuery 同步后展示，目录价估算参考 ${formatUsd(estimatedCostUsd)}`,
            },
          ]
        : [
            {
              name: `Compute Engine (${gcp.vmMachineType})`,
              amountUsd: Number(vmComputeUsd.toFixed(2)),
              asOf: estimatedAsOf,
              note: vmRunning ? `${vmSinceLabel}（$0.0335/h，整月约 $24.46）` : "主机已停机，计算费暂停",
            },
            {
              name: `持久化磁盘 (${gcp.vmDiskGb} GB pd-balanced)`,
              amountUsd: Number(diskUsd.toFixed(2)),
              asOf: estimatedAsOf,
              note: `整月固定 $5.00（停机仍计费，当前 ${vmHoursRounded}h）`,
            },
            {
              name: "静态外部 IPv4（挂载于 VM）",
              amountUsd: Number(externalIpUsd.toFixed(2)),
              asOf: estimatedAsOf,
              note: "$0.005/小时，整月固定约 $3.65（停机保持挂载仍计费）",
            },
            {
              name: "公网出站流量 / AR / Secret 附加费",
              amountUsd: Number((egressUsd + arUsd + secretsUsd).toFixed(2)),
              asOf: estimatedAsOf,
              note: `出站 ${egressGb.toFixed(2)} / 200 GB 免费（超额 $0.085/GB）`,
            },
          ];

  return {
    billingMonth,
    budgetUsd,
    officialCostUsd,
    officialSource,
    officialUpdatedAt,
    billingAsOf,
    billingBasisLabel,
    estimatedAsOf,
    estimatedHours: Number(billableHours.toFixed(1)),
    vmCreatedAt,
    bqGrossCostUsd,
    bqCreditsUsd,
    netPayableUsd,
    bqTablePending,
    estimatedCostUsd,
    effectiveCostUsd,
    projectedMonthEndUsd,
    usedPercent,
    warnUsd,
    critUsd,
    hardStopUsd,
    status,
    breakdown,
  };
}

export function evaluateCircuitBreakerDecision(
  config: MonitorConfig,
  budget: BudgetStatus,
  now: Date = new Date()
): CircuitActionDecision {
  const currentMonth = budget.billingMonth;
  const nowIso = now.toISOString();

  // Reset countdown/override state cleanly on new billing month (keep 'stopped' until admin resumes).
  if (config.circuit_month && config.circuit_month !== currentMonth && config.circuit_state !== "stopped") {
    return {
      action: "reset_new_month",
      nextConfigPatch: {
        circuit_state: "normal",
        circuit_month: currentMonth,
        circuit_triggered_at: null,
        circuit_stop_scheduled_at: null,
        circuit_overridden_at: null,
        circuit_overridden_by: null,
        circuit_override_note: null,
      },
    };
  }

  if (!config.auto_stop_enabled) {
    return { action: "none", nextConfigPatch: {} };
  }

  const exceededHardStop = budget.effectiveCostUsd >= budget.hardStopUsd;

  if (!exceededHardStop) {
    if (config.circuit_state === "countdown") {
      return {
        action: "reset_new_month",
        nextConfigPatch: {
          circuit_state: "normal",
          circuit_triggered_at: null,
          circuit_stop_scheduled_at: null,
        },
      };
    }
    return { action: "none", nextConfigPatch: {} };
  }

  if (config.circuit_state === "stopped") {
    return { action: "none", nextConfigPatch: {} };
  }

  if (config.circuit_state === "overridden" && config.circuit_month === currentMonth) {
    return { action: "none", nextConfigPatch: {} };
  }

  if (config.circuit_state === "normal" || config.circuit_month !== currentMonth) {
    if (config.hard_stop_grace_hours <= 0) {
      return {
        action: "execute_stop",
        nextConfigPatch: {
          circuit_state: "stopped",
          circuit_month: currentMonth,
          circuit_triggered_at: nowIso,
          circuit_stop_scheduled_at: nowIso,
          circuit_stopped_at: nowIso,
        },
        eventTitle: `费用达 ${formatUsd(budget.effectiveCostUsd)}（超预算 ${config.hard_stop_percent - 100}%），已自动停机止损`,
        eventMessage: `当前本月费用 ${formatUsd(budget.effectiveCostUsd)}（${budget.billingBasisLabel}，基于 ${formatBillingTime(budget.billingAsOf)} 获取的账单）已达到停机熔断线 ${formatUsd(budget.hardStopUsd)}（预算 ${formatUsd(budget.budgetUsd)} 的 ${config.hard_stop_percent}%）。已自动停止 GCP 主机并开启维护提示横幅，数据库磁盘与备份完整保留。`,
      };
    }

    const scheduledAt = new Date(now.getTime() + config.hard_stop_grace_hours * 3_600_000).toISOString();
    return {
      action: "start_countdown",
      nextConfigPatch: {
        circuit_state: "countdown",
        circuit_month: currentMonth,
        circuit_triggered_at: nowIso,
        circuit_stop_scheduled_at: scheduledAt,
      },
      eventTitle: `费用达 ${formatUsd(budget.effectiveCostUsd)}，已启动 ${config.hard_stop_grace_hours} 小时自动停机倒计时`,
      eventMessage: `当前本月费用 ${formatUsd(budget.effectiveCostUsd)}（${budget.billingBasisLabel}，基于 ${formatBillingTime(budget.billingAsOf)} 获取的账单）已超过预算 ${formatUsd(budget.budgetUsd)} 的 ${config.hard_stop_percent}%（${formatUsd(budget.hardStopUsd)}）。若 ${config.hard_stop_grace_hours} 小时内（UTC ${scheduledAt} 前）未在运维看板手动解除熔断，系统将自动停止 peelpage-api 计算主机以阻断后续计算与公网流量扣费（磁盘数据与备份不受影响）。`,
    };
  }

  if (config.circuit_state === "countdown" && config.circuit_stop_scheduled_at) {
    const scheduledMs = new Date(config.circuit_stop_scheduled_at).getTime();
    if (Number.isFinite(scheduledMs) && now.getTime() >= scheduledMs) {
      return {
        action: "execute_stop",
        nextConfigPatch: {
          circuit_state: "stopped",
          circuit_month: currentMonth,
          circuit_stopped_at: nowIso,
        },
        eventTitle: `${config.hard_stop_grace_hours} 小时倒计时已满未解除，已自动停止 peelpage-api 主机`,
        eventMessage: `当前本月费用 ${formatUsd(budget.effectiveCostUsd)}（熔断线 ${formatUsd(budget.hardStopUsd)}，${budget.billingBasisLabel}，基于 ${formatBillingTime(budget.billingAsOf)} 获取的账单）在 ${config.hard_stop_grace_hours} 小时缓冲期内未手动解除。系统已执行 GCP 主机停机并开启维护横幅，停止计算与出站流量计费。如需恢复服务，请登录运维看板点击「解除熔断并恢复开机」。`,
      };
    }
  }

  return { action: "none", nextConfigPatch: {} };
}

export function buildQuotaBars(
  config: MonitorConfig,
  gcp: GcpMetricsSnapshot,
  cloudflare: CloudflareMetricsSnapshot
): QuotaBar[] {
  const bars: QuotaBar[] = [];

  const egressGb = gcp.vmEgressMonthBytes !== null ? gcp.vmEgressMonthBytes / BYTES_PER_GB : null;
  const egressPct = egressGb !== null ? Math.min(100, Number(((egressGb / GCP_FREE_EGRESS_GB) * 100).toFixed(1))) : null;
  const egressSev: AlertSeverity =
    egressGb === null ? "ok" : egressGb >= config.egress_crit_gb ? "crit" : egressGb >= config.egress_warn_gb ? "warn" : "ok";
  bars.push({
    key: "gcp_egress",
    label: "GCP VM 公网出站流量（本月）",
    usedLabel: egressGb !== null ? `${egressGb.toFixed(2)} GB` : "待接入 GCP 指标",
    limitLabel: `${GCP_FREE_EGRESS_GB} GB 免费`,
    percent: egressPct,
    severity: egressSev,
    note: `超出 200 GB 后约 $0.085/GB（告警线 ${config.egress_warn_gb}/${config.egress_crit_gb} GB）`,
  });

  const arMb = gcp.artifactRegistryBytes !== null ? gcp.artifactRegistryBytes / BYTES_PER_MB : null;
  const arPct = arMb !== null ? Math.min(100, Number(((arMb / GCP_FREE_AR_MB) * 100).toFixed(1))) : null;
  const arSev: AlertSeverity = arMb === null ? "ok" : arMb >= 450 ? "crit" : arMb >= 350 ? "warn" : "ok";
  bars.push({
    key: "gcp_ar",
    label: "Artifact Registry 镜像存储",
    usedLabel: arMb !== null ? `${arMb.toFixed(1)} MB` : "待接入 GCP 指标",
    limitLabel: `${GCP_FREE_AR_MB} MB 免费`,
    percent: arPct,
    severity: arSev,
    note: "超出 500 MB 按 $0.10/GB/月计费，已建议保留最新 3 个镜像",
  });

  const secretCount = gcp.secretEnabledVersions;
  const secretPct = secretCount !== null ? Math.min(100, Number(((secretCount / GCP_FREE_SECRETS) * 100).toFixed(1))) : null;
  const secretSev: AlertSeverity =
    secretCount === null ? "ok" : secretCount > GCP_FREE_SECRETS ? "crit" : secretCount >= 5 ? "warn" : "ok";
  bars.push({
    key: "gcp_secrets",
    label: "Secret Manager 活跃密钥版本",
    usedLabel: secretCount !== null ? `${secretCount} 个` : "待接入 GCP 指标",
    limitLabel: `${GCP_FREE_SECRETS} 个免费`,
    percent: secretPct,
    severity: secretSev,
    note: "超出 6 个活跃版本按 $0.06/版本/月计费",
  });

  const runReqs = gcp.cloudRunRequestsMonth;
  const runPct = runReqs !== null ? Math.min(100, Number(((runReqs / GCP_FREE_CLOUD_RUN_REQS) * 100).toFixed(1))) : null;
  const runSev: AlertSeverity =
    runReqs === null ? "ok" : runReqs >= 1_800_000 ? "crit" : runReqs >= 1_400_000 ? "warn" : "ok";
  bars.push({
    key: "gcp_cloud_run",
    label: "Cloud Run 管理后台请求数（本月）",
    usedLabel: runReqs !== null ? `${runReqs.toLocaleString("zh-Hans")} 次` : "待接入 GCP 指标",
    limitLabel: "200 万次免费",
    percent: runPct,
    severity: runSev,
    note: "min-instances=0 按需唤醒，24h 5xx: " + (gcp.cloudRun5xx24h ?? 0),
  });

  if (cloudflare.configured) {
    const r2Gb = cloudflare.r2StorageBytes !== null ? cloudflare.r2StorageBytes / BYTES_PER_GB : null;
    const r2Pct = r2Gb !== null ? Math.min(100, Number(((r2Gb / CF_R2_FREE_GB) * 100).toFixed(1))) : null;
    bars.push({
      key: "cf_r2_storage",
      label: `Cloudflare R2 存储（${cloudflare.r2BucketName}）`,
      usedLabel: r2Gb !== null ? `${r2Gb.toFixed(3)} GB` : "查询失败",
      limitLabel: `${CF_R2_FREE_GB} GB 免费`,
      percent: r2Pct,
      severity: r2Gb !== null && r2Gb >= 9 ? "crit" : r2Gb !== null && r2Gb >= 7 ? "warn" : "ok",
      note: "公网下载出站流量 $0；超出 10 GB 存储按 $0.015/GB/月",
    });

    const classB = cloudflare.r2ClassBMonth;
    const classBPct = classB !== null ? Math.min(100, Number(((classB / CF_R2_FREE_CLASS_B) * 100).toFixed(1))) : null;
    bars.push({
      key: "cf_r2_ops",
      label: "Cloudflare R2 本月读取操作 (Class B)",
      usedLabel: classB !== null ? `${classB.toLocaleString("zh-Hans")} 次` : "查询失败",
      limitLabel: "1,000 万次免费",
      percent: classBPct,
      severity:
        (classB !== null && classB >= CF_R2_FREE_CLASS_B * 0.9) ||
        (cloudflare.r2ClassAMonth !== null && cloudflare.r2ClassAMonth >= CF_R2_FREE_CLASS_A * 0.9)
          ? "crit"
          : (classB !== null && classB >= CF_R2_FREE_CLASS_B * 0.7) ||
              (cloudflare.r2ClassAMonth !== null && cloudflare.r2ClassAMonth >= CF_R2_FREE_CLASS_A * 0.7)
            ? "warn"
            : "ok",
      note: `本月写入操作 Class A: ${(cloudflare.r2ClassAMonth ?? 0).toLocaleString("zh-Hans")} / 100 万次`,
    });
  } else {
    bars.push({
      key: "cf_r2_storage",
      label: `Cloudflare R2 资产桶（${cloudflare.r2BucketName}）`,
      usedLabel: "未配置只读 API Token",
      limitLabel: "10 GB / 100万A / 1,000万B 免费",
      percent: null,
      severity: "ok",
      note: "配置 CLOUDFLARE_API_TOKEN 与 CLOUDFLARE_ACCOUNT_ID 后自动拉取 R2 用量",
    });
  }

  return bars;
}

// Combine swap usage with available RAM and apply recovery hysteresis to avoid flapping near thresholds.
export function evaluateVmMemorySeverity(
  memAvailableMb: number,
  swapUsedMb: number,
  prevSeverity: AlertSeverity = "ok"
): AlertSeverity {
  if (memAvailableMb <= 200 || swapUsedMb >= 1024 || (swapUsedMb >= 500 && memAvailableMb <= 512)) {
    return "crit";
  }
  if (memAvailableMb <= 400 || swapUsedMb >= 600 || (swapUsedMb >= 250 && memAvailableMb <= 1024)) {
    return "warn";
  }
  if (prevSeverity !== "ok" && (memAvailableMb < 550 || swapUsedMb > 450)) {
    return "warn";
  }
  return "ok";
}

export function evaluateAlertChecks(
  config: MonitorConfig,
  budget: BudgetStatus,
  gcp: GcpMetricsSnapshot,
  cloudflare: CloudflareMetricsSnapshot,
  dbHealth: DbHealthSnapshot | null,
  probes: EndpointProbeResult[],
  now: Date = new Date(),
  options: { dbReachable?: boolean; dbError?: string | null; prevStates?: Map<string, AlertStateRow> } = {}
): AlertCheckItem[] {
  const checks: AlertCheckItem[] = [];
  const dbReachable = options.dbReachable ?? true;

  if (!dbReachable) {
    checks.push({
      key: "db_unreachable",
      title: "后端数据库监控链路",
      severity: "crit",
      metricValue: "连接失败",
      message: `无法连接 Supabase 监控接口（${options.dbError || "超时"}），已自动暂停基于目录价估算的预算告警与停机熔断，避免误触发`,
    });
  }

  // 1. Budget check (skipped from alarming when DB is unreachable and no BigQuery official figure exists)
  const skipBudgetAlarm = !dbReachable && budget.officialSource === null;
  const budgetSeverity: AlertSeverity = skipBudgetAlarm
    ? "ok"
    : budget.status === "hard_stop" || budget.status === "crit"
      ? "crit"
      : budget.status === "warn"
        ? "warn"
        : "ok";
  const billingMetaNote = `${budget.billingBasisLabel}，基于 ${formatBillingTime(budget.billingAsOf)} 获取的账单`;
  checks.push({
    key: "budget_spend",
    title: "月度云费用预算",
    severity: budgetSeverity,
    metricValue: `${formatUsd(budget.effectiveCostUsd)} / ${formatUsd(budget.budgetUsd)} (${budget.usedPercent}%) · 基于 ${formatBillingTime(budget.billingAsOf)} 账单`,
    message: skipBudgetAlarm
      ? `后端数据库暂不可达，已跳过目录价回退告警（当前估算 ${formatUsd(budget.effectiveCostUsd)}）`
      : budget.status === "hard_stop"
        ? `本月原价费用 ${formatUsd(budget.effectiveCostUsd)} 已达到熔断线 ${formatUsd(budget.hardStopUsd)}（预算 ${config.hard_stop_percent}%），预计月底 ${formatUsd(budget.projectedMonthEndUsd)}（${billingMetaNote}）`
        : budget.status === "crit"
          ? `本月原价费用 ${formatUsd(budget.effectiveCostUsd)} 已达到严重告警线 ${config.crit_percent}%（${formatUsd(budget.critUsd)}），预计月底 ${formatUsd(budget.projectedMonthEndUsd)}（${billingMetaNote}）`
          : budget.status === "warn"
            ? `本月原价费用 ${formatUsd(budget.effectiveCostUsd)} 已达到预警线 ${config.warn_percent}%（${formatUsd(budget.warnUsd)}），预计月底 ${formatUsd(budget.projectedMonthEndUsd)}（${billingMetaNote}）`
            : `本月原价费用 ${formatUsd(budget.effectiveCostUsd)}，预计月底 ${formatUsd(budget.projectedMonthEndUsd)}，处于安全区间（${billingMetaNote}）`,
  });

  // 2. GCP VM Egress
  if (gcp.vmEgressMonthBytes !== null) {
    const egressGb = gcp.vmEgressMonthBytes / BYTES_PER_GB;
    const sev: AlertSeverity =
      egressGb >= config.egress_crit_gb ? "crit" : egressGb >= config.egress_warn_gb ? "warn" : "ok";
    checks.push({
      key: "gcp_egress",
      title: "GCP VM 公网出站流量",
      severity: sev,
      metricValue: `${egressGb.toFixed(2)} / ${GCP_FREE_EGRESS_GB} GB`,
      message:
        sev === "ok"
          ? `本月出站流量 ${egressGb.toFixed(2)} GB，距离 200 GB 免费线余量充足`
          : `本月公网出站流量已达 ${egressGb.toFixed(2)} GB，逼近或超出 200 GB 免费额度，请排查流量来源`,
    });
  }

  // 3. Artifact Registry & Secret Manager free quotas
  if (gcp.artifactRegistryBytes !== null) {
    const arMb = gcp.artifactRegistryBytes / BYTES_PER_MB;
    const sev: AlertSeverity = arMb >= 450 ? "crit" : arMb >= 350 ? "warn" : "ok";
    checks.push({
      key: "gcp_ar_quota",
      title: "Artifact Registry 镜像体积",
      severity: sev,
      metricValue: `${arMb.toFixed(1)} / ${GCP_FREE_AR_MB} MB`,
      message:
        sev === "ok"
          ? `镜像仓库占用 ${arMb.toFixed(1)} MB（免费额度 500 MB）`
          : `镜像仓库占用 ${arMb.toFixed(1)} MB，接近或超过 500 MB 免费线，请清理历史镜像`,
    });
  }

  if (gcp.secretEnabledVersions !== null) {
    const sev: AlertSeverity =
      gcp.secretEnabledVersions > GCP_FREE_SECRETS ? "crit" : gcp.secretEnabledVersions >= 5 ? "warn" : "ok";
    checks.push({
      key: "gcp_secret_quota",
      title: "Secret Manager 活跃版本数",
      severity: sev,
      metricValue: `${gcp.secretEnabledVersions} / ${GCP_FREE_SECRETS}`,
      message:
        sev === "ok"
          ? `当前共 ${gcp.secretEnabledVersions} 个活跃密钥版本（6 个免费）`
          : `当前活跃密钥版本已达 ${gcp.secretEnabledVersions} 个，请禁用历史版本避免产生附加费`,
    });
  }

  // 4. Cloudflare R2 quota
  if (cloudflare.configured && cloudflare.r2StorageBytes !== null) {
    const r2Gb = cloudflare.r2StorageBytes / BYTES_PER_GB;
    const classA = cloudflare.r2ClassAMonth ?? 0;
    const classB = cloudflare.r2ClassBMonth ?? 0;
    const sev: AlertSeverity =
      r2Gb >= 9 || classA >= 900_000 || classB >= 9_000_000
        ? "crit"
        : r2Gb >= 7 || classA >= 700_000 || classB >= 7_000_000
          ? "warn"
          : "ok";
    checks.push({
      key: "cf_r2_quota",
      title: "Cloudflare R2 免费配额",
      severity: sev,
      metricValue: `${r2Gb.toFixed(2)} GB · A:${classA} · B:${classB}`,
      message:
        sev === "ok"
          ? "Cloudflare R2 存储与读写操作均在免费额度内"
          : `Cloudflare R2 用量偏高（存储 ${r2Gb.toFixed(2)} GB / 10 GB，Class A ${classA} / 100 万，Class B ${classB} / 1,000 万）`,
    });
  }

  // 5. VM Power Status & Host Resources
  if (gcp.available && gcp.vmStatus !== "UNKNOWN") {
    const running = gcp.vmStatus === "RUNNING";
    checks.push({
      key: "gcp_vm_status",
      title: `GCP 主机状态 (${gcp.vmName})`,
      severity: running ? "ok" : "crit",
      metricValue: gcp.vmStatus,
      message: running ? `${gcp.vmName} (${gcp.vmMachineType}) 运行正常` : `主机当前状态为 ${gcp.vmStatus}，后端 API 处于离线状态`,
    });
  }

  const hb = dbHealth?.latest_heartbeat ?? null;
  if (hb) {
    const hbAgeMin = Math.max(0, Math.round((now.getTime() - new Date(hb.recorded_at).getTime()) / 60_000));
    const hbSev: AlertSeverity = hbAgeMin >= 60 ? "crit" : hbAgeMin >= 20 ? "warn" : "ok";
    checks.push({
      key: "vm_heartbeat",
      title: "主机心跳上报时效",
      severity: hbSev,
      metricValue: `${hbAgeMin} 分钟前`,
      message:
        hbSev === "ok"
          ? `最近一次主机心跳为 ${hbAgeMin} 分钟前`
          : `主机已超过 ${hbAgeMin} 分钟未上报资源心跳，请检查 VM 存活或 cron 任务`,
    });

    const diskSev: AlertSeverity =
      hb.disk_used_percent >= config.disk_crit_percent
        ? "crit"
        : hb.disk_used_percent >= config.disk_warn_percent
          ? "warn"
          : "ok";
    checks.push({
      key: "vm_disk",
      title: "VM 磁盘使用率",
      severity: diskSev,
      metricValue: `${hb.disk_used_percent.toFixed(1)}% (${formatBytes(hb.disk_used_bytes)} / ${formatBytes(hb.disk_total_bytes)})`,
      message:
        diskSev === "ok"
          ? `根目录已使用 ${hb.disk_used_percent.toFixed(1)}%，空间充足`
          : `根目录磁盘已使用 ${hb.disk_used_percent.toFixed(1)}%，请及时清理日志/镜像或扩容`,
    });

    const prevMemSev = options.prevStates?.get("vm_memory")?.severity ?? "ok";
    const memSev = evaluateVmMemorySeverity(hb.mem_available_mb, hb.swap_used_mb, prevMemSev);
    checks.push({
      key: "vm_memory",
      title: "VM 内存与 Swap",
      severity: memSev,
      metricValue: `可用 ${hb.mem_available_mb} MB / Swap ${hb.swap_used_mb} MB`,
      message:
        memSev === "ok"
          ? `可用物理内存 ${hb.mem_available_mb} MB，Swap 已用 ${hb.swap_used_mb} MB`
          : `主机内存压力偏高：可用物理内存 ${hb.mem_available_mb} MB，Swap 已用 ${hb.swap_used_mb} MB`,
    });

    const unhealthy = (hb.containers ?? []).filter(
      (c) => c.state !== "running" || (c.health && c.health !== "healthy" && c.health !== "none" && c.health !== "running")
    );
    const restarted = (hb.containers ?? []).filter((c) => c.restarts >= 3);
    const containerSev: AlertSeverity = unhealthy.length > 0 ? "crit" : restarted.length > 0 ? "warn" : "ok";
    checks.push({
      key: "vm_containers",
      title: "Supabase 核心容器健康",
      severity: containerSev,
      metricValue: `${(hb.containers ?? []).length - unhealthy.length}/${(hb.containers ?? []).length} 正常`,
      message:
        unhealthy.length > 0
          ? `异常容器：${unhealthy.map((c) => `${c.name}(${c.state}/${c.health})`).join("、")}`
          : restarted.length > 0
            ? `频繁重启容器：${restarted.map((c) => `${c.name}(${c.restarts}次)`).join("、")}`
            : `全部 ${(hb.containers ?? []).length} 个容器运行正常`,
    });

    if (hb.apple_jwt_days_left !== null && Number.isFinite(hb.apple_jwt_days_left)) {
      const jwtSev: AlertSeverity = hb.apple_jwt_days_left <= 5 ? "crit" : hb.apple_jwt_days_left <= 14 ? "warn" : "ok";
      checks.push({
        key: "apple_jwt_expiry",
        title: "Apple 服务端验单令牌有效期",
        severity: jwtSev,
        metricValue: `剩余 ${hb.apple_jwt_days_left} 天`,
        message:
          jwtSev === "ok"
            ? `APPLE_APP_STORE_SERVER_API_BEARER 剩余有效天数 ${hb.apple_jwt_days_left} 天`
            : `APPLE_APP_STORE_SERVER_API_BEARER 仅剩 ${hb.apple_jwt_days_left} 天，过期将导致 iOS 会员验单失败，请尽快轮换`,
      });
    }
  }

  // 6. Database connections
  if (dbHealth) {
    const connPct =
      dbHealth.db.max_connections > 0
        ? Number(((dbHealth.db.total_connections / dbHealth.db.max_connections) * 100).toFixed(1))
        : 0;
    const connSev: AlertSeverity =
      connPct >= config.db_conn_crit_percent ? "crit" : connPct >= config.db_conn_warn_percent ? "warn" : "ok";
    checks.push({
      key: "db_connections",
      title: "PostgreSQL 连接数水位",
      severity: connSev,
      metricValue: `${dbHealth.db.total_connections} / ${dbHealth.db.max_connections} (${connPct}%)`,
      message:
        connSev === "ok"
          ? `当前连接数 ${dbHealth.db.total_connections}（活跃 ${dbHealth.db.active_connections}），缓存命中率 ${dbHealth.db.cache_hit_ratio}%`
          : `数据库连接占用率已达 ${connPct}%（${dbHealth.db.total_connections}/${dbHealth.db.max_connections}），请排查慢查询或连接泄漏`,
    });

    // 7. Abuse checks: 1h signup spike & ad topup anomaly
    const signupSev: AlertSeverity =
      dbHealth.activity.signups_1h >= config.signup_1h_crit
        ? "crit"
        : dbHealth.activity.signups_1h >= config.signup_1h_warn
          ? "warn"
          : "ok";
    checks.push({
      key: "abuse_signups",
      title: "近 1 小时新增注册防刷",
      severity: signupSev,
      metricValue: `${dbHealth.activity.signups_1h} 人/小时`,
      message:
        signupSev === "ok"
          ? `近 1 小时新增 ${dbHealth.activity.signups_1h} 人，近 24 小时新增 ${dbHealth.activity.signups_24h} 人（匿名 ${dbHealth.activity.anonymous_signups_24h}）`
          : `近 1 小时新增注册突增至 ${dbHealth.activity.signups_1h} 人，存在匿名刷号风险，请检查 Kong 限流与日志`,
    });

    const adSev: AlertSeverity =
      dbHealth.activity.ad_topup_max_user_24h >= 40
        ? "crit"
        : dbHealth.activity.ad_topup_max_user_24h >= 20
          ? "warn"
          : "ok";
    checks.push({
      key: "abuse_ad_topup",
      title: "24 小时激励小鱼干防刷",
      severity: adSev,
      metricValue: `总计 ${dbHealth.activity.ad_topup_count_24h} 笔 · 单人最高 ${dbHealth.activity.ad_topup_max_user_24h} 笔`,
      message:
        adSev === "ok"
          ? "激励补给领取频次正常"
          : `单用户 24 小时内领取激励补给达 ${dbHealth.activity.ad_topup_max_user_24h} 笔，请核查奖励规则与风控`,
    });
  }

  // 8. GCS Daily Backup Freshness
  if (gcp.available && gcp.backupTotalCount !== null) {
    const age = gcp.backupAgeHours;
    const size = gcp.backupLatestBytes ?? 0;
    const backupSev: AlertSeverity =
      age === null || age >= config.backup_max_age_hours + 12 || size < 1024
        ? "crit"
        : age >= config.backup_max_age_hours
          ? "warn"
          : "ok";
    checks.push({
      key: "gcs_backup",
      title: "GCS 数据库每日云端备份",
      severity: backupSev,
      metricValue: age !== null ? `${age} 小时前 (${formatBytes(size)})` : "无备份文件",
      message:
        backupSev === "ok"
          ? `最新备份 ${gcp.backupLatestName || ""} 上传于 ${age} 小时前（${formatBytes(size)}）`
          : age === null
            ? `备份桶 ${gcp.backupBucketName} 未找到每日备份文件`
            : `最新云端备份已超过 ${age} 小时（阈值 ${config.backup_max_age_hours} 小时）或体积异常（${formatBytes(size)}），请检查 VM /var/log/peelpage-backup.log`,
    });
  }

  // 9. Google Play RTDN Pub/Sub backlog
  if (gcp.pubsubUndelivered !== null) {
    const undelivered = gcp.pubsubUndelivered;
    const oldestSec = gcp.pubsubOldestUnackedSec ?? 0;
    const rtdnSev: AlertSeverity =
      undelivered >= 20 || oldestSec >= 1800
        ? "crit"
        : undelivered >= 5 || oldestSec >= 300
          ? "warn"
          : "ok";
    checks.push({
      key: "pubsub_rtdn",
      title: "Google Play RTDN 订阅通知队列",
      severity: rtdnSev,
      metricValue: `积压 ${undelivered} 条 · 最久 ${oldestSec}s`,
      message:
        rtdnSev === "ok"
          ? "Google Play 续费/退款实时通知消费正常，无积压"
          : `Pub/Sub 队列积压 ${undelivered} 条未确认消息（最老已等待 ${oldestSec} 秒），请检查 google-play-rtdn Edge Function`,
    });
  }

  // 10. Endpoints & TLS certificates
  const failedProbes = probes.filter((p) => !p.ok);
  const minTlsDays = probes.reduce<number | null>((min, p) => {
    if (p.tlsDaysLeft === null) return min;
    return min === null ? p.tlsDaysLeft : Math.min(min, p.tlsDaysLeft);
  }, null);
  const probeSev: AlertSeverity =
    failedProbes.length > 0 || (minTlsDays !== null && minTlsDays <= 5)
      ? "crit"
      : minTlsDays !== null && minTlsDays <= 14
        ? "warn"
        : "ok";
  checks.push({
    key: "endpoints_tls",
    title: "线上端点可达性与 HTTPS 证书",
    severity: probeSev,
    metricValue:
      failedProbes.length > 0
        ? `${failedProbes.length}/${probes.length} 不可达`
        : minTlsDays !== null
          ? `全部正常 · 证书余 ${minTlsDays} 天`
          : "全部正常",
    message:
      failedProbes.length > 0
        ? `不可达端点：${failedProbes.map((p) => `${p.label}(${p.error || p.status})`).join("、")}`
        : minTlsDays !== null && minTlsDays <= 14
          ? `HTTPS 证书剩余有效天数仅 ${minTlsDays} 天，请检查 Caddy 自动续签状态`
          : `全部 ${probes.length} 个核心端点（含 app-ads.txt）响应正常`,
  });

  return checks;
}

export type AlertGuidance = {
  whatHappened: string;
  whatToDo: string;
  whereToAct: string;
};

export function buildAlertGuidance(
  check: AlertCheckItem,
  adminBaseUrl: string,
  gcp: Pick<GcpMetricsSnapshot, "projectId" | "region" | "zone" | "vmName">
): AlertGuidance {
  const base = adminBaseUrl.replace(/\/$/, "");
  const monitorUrl = `${base}/monitor`;
  const opsUrl = `${base}/ops`;
  const usersUrl = `${base}/users`;
  const economyUrl = `${base}/economy`;
  const gcpInstancesUrl = `https://console.cloud.google.com/compute/instances?project=${gcp.projectId}`;
  const gcpBillingUrl = `https://console.cloud.google.com/billing?project=${gcp.projectId}`;
  const gcpArUrl = `https://console.cloud.google.com/artifacts/docker/${gcp.projectId}/${gcp.region}/cloud-run-source-deploy?project=${gcp.projectId}`;
  const gcpSecretsUrl = `https://console.cloud.google.com/security/secret-manager?project=${gcp.projectId}`;
  const gcpRtdnUrl = `https://console.cloud.google.com/cloudpubsub/subscription/detail/peelpage-play-rtdn-push?project=${gcp.projectId}`;
  const whatBase = `${check.message}（当前数值：${check.metricValue}）。`;

  if (check.severity === "ok") {
    return {
      whatHappened: `此前告警项「${check.title}」已恢复正常。${whatBase}`,
      whatToDo: "1. 无需紧急操作。2. 若刚才执行过重启或调参，可刷新看板确认所有关联指标均呈绿色。",
      whereToAct: `打开「运维监控」页面（${monitorUrl}）→ 查看「全量巡检明细」确认「${check.title}」已恢复为「正常」。`,
    };
  }

  switch (check.key) {
    case "db_unreachable":
      return {
        whatHappened: `${whatBase} 管理后台当前无法读取主机心跳、告警状态与数据库指标。`,
        whatToDo:
          "1. 先在 GCP 控制台核实主机 peelpage-api 是否在线以及是否因网络或容器异常中断。2. 恢复后点看板右上角「立即刷新巡检」确认链路恢复。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）核对顶部主机状态。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」执行 cd /opt/peelpage/infra/gcp-supabase && sudo docker compose ps。`,
      };
    case "budget_spend":
      return {
        whatHappened: whatBase,
        whatToDo:
          "1. 核对当月费用构成表，确认增长来自主机固定计费、公网出站流量还是其他服务。2. 属正常增长可上调月度预算；属异常刷流量请排查流量来源或准备停机止损。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「费用预算与自动停机熔断」明细；如需调预算，在底部「预算、告警与熔断规则配置」修改「月度预算上限」后点「保存监控与熔断规则」。2. 查官方分项账单：${gcpBillingUrl}`,
      };
    case "gcp_egress":
      return {
        whatHappened: `${whatBase} 超出 200 GB 免费线后将按 $0.085/GB 计费。`,
        whatToDo:
          "1. 核查是否存在匿名批量刷接口或图片/资源未走 Cloudflare R2。2. 若流量持续暴涨导致费用失控，可先执行应急停机阻断出站计费。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「免费额度与云用量水位」与「新增注册防刷」；需紧急止损时在「费用预算与自动停机熔断」下方点「应急停机止损」。2. 在 GCP 查看流量走势：${gcpInstancesUrl} → 点击 ${gcp.vmName} → 进入「可观测性」。`,
      };
    case "gcp_ar_quota":
      return {
        whatHappened: `${whatBase} 超出 500 MB 免费额度将按 $0.10/GB/月计费。`,
        whatToDo: "1. 进入 GCP 镜像仓库删除较旧的 peelpage-admin 历史镜像，仅保留最近 2～3 个版本。",
        whereToAct: `打开 GCP Artifact Registry（${gcpArUrl}）→ 点击「peelpage-admin」→ 勾选旧版本镜像 → 点击顶部「删除」。`,
      };
    case "gcp_secret_quota":
      return {
        whatHappened: `${whatBase} 超出 6 个活跃版本将按 $0.06/版本/月计费。`,
        whatToDo: "1. 依次检查各密钥的历史版本，将非最新的启用版本停用或销毁。",
        whereToAct: `打开 GCP Secret Manager（${gcpSecretsUrl}）→ 点开各密钥 → 在非最新版本右侧菜单点击「停用」。`,
      };
    case "cf_r2_quota":
      return {
        whatHappened: `${whatBase} 接近或超出 Cloudflare R2 月度免费额度（10 GB 存储 / 100 万次写 / 1,000 万次读）。`,
        whatToDo: "1. 检查 R2 资产桶中是否有异常大文件上传或缓存命中率过低。2. 清理无用对象并核查 CDN 缓存策略。",
        whereToAct: "打开 Cloudflare 控制台（https://dash.cloudflare.com/）→ 进入「R2 Object Storage」→ 点击桶「peelpage-assets」查看「Metrics」和对象列表。",
      };
    case "gcp_vm_status":
      return {
        whatHappened: `${whatBase} 此时 App 登录、云同步与内购验单均不可用。`,
        whatToDo:
          "1. 先确认是否因预算熔断自动停机或计划维护关机。2. 确认可以恢复上线后启动主机，等待约 1 分钟再刷新巡检确认所有接口恢复 200。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 在「费用预算与自动停机熔断」下方填备注，点击「解除熔断并恢复开机」或「启动主机」，随后点右上角「立即刷新巡检」。2. 备用入口：${gcpInstancesUrl} → 选中 ${gcp.vmName} 点「启动」。`,
      };
    case "vm_heartbeat":
      return {
        whatHappened: `${whatBase} 可能是主机离线、负载卡死或定时上报任务中断。`,
        whatToDo:
          "1. 先在看板看主机状态和端点探活是否仍正常。2. 若端点也失败，立即重启主机；若端点正常，登录主机排查 cron 定时任务。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 看顶部「后端主机（${gcp.vmName}）」和「线上端点探活与证书寿命」。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点击 ${gcp.vmName} → 点「SSH」检查 sudo systemctl status cron。`,
      };
    case "vm_disk":
      return {
        whatHappened: `${whatBase} 磁盘写满会导致数据库写入失败和容器异常退出。`,
        whatToDo:
          "1. 先在看板确认主要数据表体积是否异常膨胀。2. SSH 登录主机清理旧 Docker 镜像和日志；若为数据正常增长则在 GCP 扩容磁盘。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「PostgreSQL 数据库与存储」中的主要数据表占用。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」执行 df -h && docker system df，清理镜像运行 docker image prune -af。`,
      };
    case "vm_memory":
      return {
        whatHappened: `${whatBase} 内存不足会造成接口响应变慢甚至触发容器 OOM 重启。`,
        whatToDo:
          "1. 先在看板确认是否伴随突发注册量或单容器频繁重启。2. SSH 查看内存占用最高的容器，必要时重启异常容器或评估升级机型。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 看「主机资源与容器状态」和「新增注册防刷」。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」执行 docker stats --no-stream。`,
      };
    case "vm_containers":
      return {
        whatHappened: `${whatBase} 异常容器会导致对应功能（登录、数据库、存储或验单函数）报错。`,
        whatToDo: "1. 在看板确认具体标红或重启次数增加的容器名称。2. 登录主机查看该容器最近日志，排查报错并重启容器。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「主机资源与容器状态」中的「Docker 服务容器」标签。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」执行 cd /opt/peelpage/infra/gcp-supabase && sudo docker compose logs --tail=80 <容器名>。`,
      };
    case "apple_jwt_expiry":
      return {
        whatHappened: `${whatBase} 令牌过期后 iOS 会员购买将无法完成服务端验单。`,
        whatToDo: "1. 使用 App Store Connect 密钥重新签发新的服务端 JWT。2. 更新主机 .env 中的 APPLE_APP_STORE_SERVER_API_BEARER 并重启 functions 容器。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「全量巡检明细」剩余天数。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」编辑 /opt/peelpage/infra/gcp-supabase/.env 后执行 sudo docker compose up -d functions。`,
      };
    case "db_connections":
      return {
        whatHappened: `${whatBase} 连接数耗尽后新请求会出现超时或 500 报错。`,
        whatToDo: "1. 在看板核查是否伴随注册/请求突增。2. 登录主机查看数据库活跃连接与慢查询，必要时重启异常服务释放连接。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「PostgreSQL 数据库与存储」。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」执行 cd /opt/peelpage/infra/gcp-supabase && sudo docker compose exec db psql -U postgres -c "SELECT state,count(*) FROM pg_stat_activity GROUP BY state;"。`,
      };
    case "abuse_signups":
      return {
        whatHappened: `${whatBase} 存在匿名批量刷号或恶意接口攻击风险。`,
        whatToDo: "1. 前往后台检查最近注册账号是否大量为空壳匿名号。2. 同步查看公网出站流量是否激增，必要时在远程运维页开启维护横幅或在主机收紧限流。",
        whereToAct: `1. 打开「用户与资产」（${usersUrl}）核查最新注册用户。2. 打开「运维监控」（${monitorUrl}）查看出站流量；如需临时维护，打开「远程运维」（${opsUrl}）勾选「开启服务维护提示」并点「保存运维开关」。`,
      };
    case "abuse_ad_topup":
      return {
        whatHappened: `${whatBase} 可能存在脚本刷激励小鱼干行为。`,
        whatToDo: "1. 排查高频领取用户的流水记录并核实异常账号。2. 确认存在刷奖励时，先临时关闭激励广告入口再处理异常账号。",
        whereToAct: `1. 打开「用户与资产」（${usersUrl}）与「经济数值」（${economyUrl}）核查异常领取记录。2. 如需临时停用激励广告，打开「远程运维」（${opsUrl}）→ 关闭「激励视频广告」→ 点「保存运维开关」。`,
      };
    case "gcs_backup":
      return {
        whatHappened: `${whatBase} 备份中断会导致极端故障时缺少最新数据库恢复点。`,
        whatToDo: "1. 在看板核对最新一份备份时间与大小。2. 登录主机查看备份脚本日志报错，修复后手动补跑一次备份。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「GCS 每日数据库备份」。2. 打开 GCP 主机页（${gcpInstancesUrl}）→ 点 ${gcp.vmName} →「SSH」执行 tail -n 60 /var/log/peelpage-backup.log。`,
      };
    case "pubsub_rtdn":
      return {
        whatHappened: `${whatBase} 队列积压会导致 Android 会员续费、取消或退款状态延迟同步。`,
        whatToDo: "1. 先在看板确认 Edge Functions (_health) 与 functions 容器是否健康。2. 查看 Pub/Sub 推送失败状态码并检查函数日志。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「线上端点探活与证书寿命」与「Google Play RTDN 队列」。2. 打开 GCP Pub/Sub 订阅详情（${gcpRtdnUrl}）查看投递错误码。`,
      };
    case "endpoints_tls":
      return {
        whatHappened: `${whatBase} 端点不可达会直接中断对应线上服务，HTTPS 证书过期将导致客户端无法建立安全连接。`,
        whatToDo:
          "1. 在看板定位具体失败的端点或临期证书域名，先点一次刷新复测排除瞬时波动。2. 端点失败排查主机/容器或 Cloudflare；证书临期检查主机 Caddy 自动续签日志。",
        whereToAct: `1. 打开「运维监控」（${monitorUrl}）→ 查看「线上端点探活与证书寿命」标红行并点右上角「立即刷新巡检」。2. 查证书或网关日志：打开 ${gcpInstancesUrl} → 点 ${gcp.vmName} →「SSH」执行 cd /opt/peelpage/infra/gcp-supabase && sudo docker compose logs --tail=80 caddy。`,
      };
    default:
      return {
        whatHappened: whatBase,
        whatToDo: "1. 打开运维监控看板核对异常详情与关联指标。2. 确认影响范围后按指引处理。",
        whereToAct: `打开「运维监控」（${monitorUrl}）→ 查看「全量巡检明细」与「近期告警与熔断记录」。`,
      };
  }
}

export async function loadMonitorDashboardData(
  now: Date = new Date(),
  prevStates?: Map<string, AlertStateRow>
): Promise<MonitorDashboardData> {
  const [configRes, gcp, cloudflare, dbRes, probes, recentEvents] = await Promise.all([
    loadMonitorConfigDetailed(),
    fetchGcpMetrics(now),
    fetchCloudflareMetrics(now),
    loadDbHealthSnapshotDetailed(),
    probeEndpoints(),
    listRecentAlertEvents(40),
  ]);

  const dbReachable = !usingRemote() || (configRes.ok && dbRes.ok);
  const dbError = !dbReachable ? dbRes.error || configRes.error || "Supabase 不可达" : null;
  const config = configRes.config;
  const dbHealth = dbRes.snapshot;

  const budget = computeBudgetStatus(config, gcp, dbHealth?.latest_billing_snapshot ?? null, now);
  const quotas = buildQuotaBars(config, gcp, cloudflare);
  const checks = evaluateAlertChecks(config, budget, gcp, cloudflare, dbHealth, probes, now, {
    dbReachable,
    dbError,
    prevStates,
  });

  return {
    generatedAt: now.toISOString(),
    remoteMode: usingRemote(),
    dbReachable,
    dbError,
    config,
    budget,
    quotas,
    gcp,
    cloudflare,
    dbHealth,
    probes,
    checks,
    recentEvents,
  };
}

export async function runMonitorCheck(options: {
  trigger: "cron" | "manual" | "budget_pubsub";
  sendNotifications: boolean;
  now?: Date;
}): Promise<{
  dashboard: MonitorDashboardData;
  notificationsSent: number;
  circuitAction: CircuitActionDecision["action"];
  vmStopResult?: { ok: boolean; error?: string };
}> {
  const now = options.now ?? new Date();
  const nowIso = now.toISOString();
  const statesRes = await loadAlertStatesDetailed();
  const prevStates = statesRes.states;
  const dashboard = await loadMonitorDashboardData(now, prevStates);
  const { config, budget, checks, dbReachable } = dashboard;
  const canWriteDb = dbReachable && statesRes.ok;

  // Persist estimated snapshot periodically when DB is reachable.
  if (canWriteDb) {
    const latestSnap = dashboard.dbHealth?.recent_billing_snapshots?.at(-1);
    const snapAgeMs = latestSnap ? now.getTime() - new Date(latestSnap.recorded_at).getTime() : Infinity;
    if (snapAgeMs > 6 * 3_600_000) {
      await recordBudgetSnapshot({
        source: budget.officialSource ?? "estimated",
        billing_month: budget.billingMonth,
        cost_amount: budget.effectiveCostUsd,
        budget_amount: budget.budgetUsd,
        currency_code: "USD",
        threshold_exceeded: budget.usedPercent / 100,
        cost_interval_start: new Date(billingMonthRangeMs(now).monthStartMs).toISOString(),
        raw_payload: { trigger: options.trigger, estimated_usd: budget.estimatedCostUsd },
      }).catch((err) => console.error("[peelpage-monitor] Failed to record snapshot:", err));
    }
  }

  // Evaluate alert state transitions with cooldown deduplication.
  const updatedStates: AlertStateRow[] = [];
  let notificationsSent = 0;
  const cooldownMs = config.alert_cooldown_minutes * 60_000;

  const adminBaseUrl = (process.env.ADMIN_PUBLIC_URL || "https://admin-peelpage.poyocraft.com").trim().replace(/\/$/, "");
  const monitorUrl = `${adminBaseUrl}/monitor`;
  const gcpCfg = getGcpTargetConfig();

  // When DB is unreachable, short-circuit to emit only critical infrastructure checks without blocking on DB writes.
  if (!canWriteDb) {
    const criticalChecks = checks.filter((c) => c.key === "db_unreachable" || c.key === "gcp_vm_status");
    for (const check of criticalChecks) {
      if (check.severity === "ok" || !options.sendNotifications) continue;
      const guidance = buildAlertGuidance(check, adminBaseUrl, dashboard.gcp);
      await dispatchOpsNotification({
        alertKey: check.key,
        severity: check.severity,
        title: check.title,
        message: `${check.message}\n当前数值：${check.metricValue}`,
        whatHappened: guidance.whatHappened,
        whatToDo: guidance.whatToDo,
        whereToAct: guidance.whereToAct,
        alertEmail: config.alert_email,
        dashboardUrl: monitorUrl,
        metadata: { trigger: options.trigger, db_reachable: false, metric_value: check.metricValue },
      });
      notificationsSent += 1;
    }
    return {
      dashboard,
      notificationsSent,
      circuitAction: "none",
    };
  }

  for (const check of checks) {
    const prev = prevStates.get(check.key);
    const prevRank = prev ? SEVERITY_RANK[prev.severity] : 0;
    const currRank = SEVERITY_RANK[check.severity];
    const lastNotifiedMs = prev?.last_notified_at ? new Date(prev.last_notified_at).getTime() : 0;
    const cooldownElapsed = !lastNotifiedMs || now.getTime() - lastNotifiedMs >= cooldownMs;

    const shouldNotifyEscalation = currRank > prevRank;
    const shouldNotifyReminder = currRank > 0 && currRank === prevRank && cooldownElapsed;
    const shouldNotifyRecovery = currRank === 0 && prevRank > 0;
    const shouldNotify =
      options.sendNotifications && (shouldNotifyEscalation || shouldNotifyReminder || shouldNotifyRecovery);

    let notifiedAt = prev?.last_notified_at ?? null;
    if (shouldNotify) {
      const guidance = buildAlertGuidance(check, adminBaseUrl, dashboard.gcp);
      const delivery = await dispatchOpsNotification({
        alertKey: check.key,
        severity: check.severity,
        title: check.title,
        message: `${check.message}\n当前数值：${check.metricValue}`,
        whatHappened: guidance.whatHappened,
        whatToDo: guidance.whatToDo,
        whereToAct: guidance.whereToAct,
        alertEmail: config.alert_email,
        dashboardUrl: monitorUrl,
        metadata: { trigger: options.trigger, metric_value: check.metricValue },
      });
      notifiedAt = nowIso;
      notificationsSent += 1;
      await recordAlertEvent({
        alert_key: check.key,
        severity: check.severity,
        title: check.title,
        message: `${check.message}（${check.metricValue}）`,
        channel: delivery.channels.join(",") || "recorded_only",
        delivered: delivery.delivered,
        metadata: { errors: delivery.errors, trigger: options.trigger },
      });
    }

    updatedStates.push({
      alert_key: check.key,
      severity: check.severity,
      title: check.title,
      message: check.message,
      metric_value: check.metricValue,
      last_notified_at: notifiedAt,
      last_changed_at: prev && prev.severity === check.severity ? prev.last_changed_at : nowIso,
      updated_at: nowIso,
    });
  }

  await saveAlertStates(updatedStates).catch((err) =>
    console.error("[peelpage-monitor] Failed to persist alert states:", err)
  );

  // Evaluate budget hard-stop circuit breaker.
  const decision = evaluateCircuitBreakerDecision(config, budget, now);
  let vmStopResult: { ok: boolean; error?: string } | undefined;

  if (decision.action === "reset_new_month") {
    dashboard.config = await saveMonitorConfig(decision.nextConfigPatch);
  } else if (decision.action === "start_countdown") {
    dashboard.config = await saveMonitorConfig(decision.nextConfigPatch);
    if (options.sendNotifications && decision.eventTitle && decision.eventMessage) {
      const delivery = await dispatchOpsNotification({
        alertKey: "budget_circuit_countdown",
        severity: "action",
        title: decision.eventTitle,
        message: decision.eventMessage,
        whatHappened: decision.eventMessage,
        whatToDo:
          `1. 立刻核对费用构成，区分正常用户增长或异常刷流量。2. 若确认正常且需保持服务在线，必须在 ${config.hard_stop_grace_hours} 小时内手动解除熔断；若确认异常扣费，可直接等待到期自动停机或立即手动止损。`,
        whereToAct:
          `打开「运维监控」（${monitorUrl}）→ 在「费用预算与自动停机熔断」卡片下方填写备注 → 点击「手动解除本月熔断」（继续运行）或「应急停机止损」（立即停机）。`,
        alertEmail: config.alert_email,
        dashboardUrl: monitorUrl,
        metadata: {
          effective_usd: budget.effectiveCostUsd,
          hard_stop_usd: budget.hardStopUsd,
          stop_scheduled_at: dashboard.config.circuit_stop_scheduled_at,
        },
      });
      notificationsSent += 1;
      await recordAlertEvent({
        alert_key: "budget_circuit_countdown",
        severity: "action",
        title: decision.eventTitle,
        message: decision.eventMessage,
        channel: delivery.channels.join(",") || "recorded_only",
        delivered: delivery.delivered,
        metadata: { errors: delivery.errors },
      });
    }
  } else if (decision.action === "execute_stop") {
    const previousConfigPatch: Partial<MonitorConfig> = {
      circuit_state: config.circuit_state,
      circuit_month: config.circuit_month,
      circuit_triggered_at: config.circuit_triggered_at,
      circuit_stop_scheduled_at: config.circuit_stop_scheduled_at,
      circuit_stopped_at: config.circuit_stopped_at,
    };
    let prevMaintenanceMode: boolean | null = null;
    try {
      const opsCfg = await loadClientOpsConfig();
      prevMaintenanceMode = opsCfg.maintenance_mode;
      if (!opsCfg.maintenance_mode) {
        await saveClientOpsConfig({ ...opsCfg, maintenance_mode: true });
      }
    } catch (err) {
      console.error("[peelpage-monitor] Failed to enable maintenance banner before auto-stop:", err);
    }
    try {
      dashboard.config = await saveMonitorConfig(decision.nextConfigPatch);
    } catch (err) {
      console.error("[peelpage-monitor] Failed to persist stopped monitor config before auto-stop:", err);
    }
    await recordAuditLog({
      adminEmail: "system@peelpage-monitor",
      actionType: "auto_stop_budget_circuit",
      note: `月度费用 ${formatUsd(budget.effectiveCostUsd)}（基于 ${formatBillingTime(budget.billingAsOf)} 账单）触发 ${config.hard_stop_percent}% 预算熔断，准备自动停止 ${gcpCfg.vmName}`,
      payload: {
        effective_usd: budget.effectiveCostUsd,
        budget_usd: budget.budgetUsd,
        hard_stop_usd: budget.hardStopUsd,
        billing_as_of: budget.billingAsOf,
        billing_basis: budget.billingBasisLabel,
      },
    }).catch(() => {});

    vmStopResult = await controlGcpVm("stop");
    if (!vmStopResult.ok) {
      // VM did not stop so Postgres is still reachable; roll back pre-stop state changes.
      dashboard.config = await saveMonitorConfig(previousConfigPatch).catch(() => dashboard.config);
      if (prevMaintenanceMode === false) {
        try {
          const opsCfg = await loadClientOpsConfig();
          if (opsCfg.maintenance_mode) {
            await saveClientOpsConfig({ ...opsCfg, maintenance_mode: false });
          }
        } catch {
          // Ignore rollback error
        }
      }
    }

    const title = vmStopResult.ok
      ? decision.eventTitle || "已触发预算超额自动停机保护"
      : "自动停机熔断执行失败，请立即手动停止主机";
    const message = vmStopResult.ok
      ? decision.eventMessage || "已自动停止 GCP 主机"
      : `本月费用 ${formatUsd(budget.effectiveCostUsd)} 已超过熔断线 ${formatUsd(budget.hardStopUsd)}，系统尝试停止 ${gcpCfg.vmName} 时失败：${vmStopResult.error || "未知错误"}。请立即登录 GCP 控制台手动停机！`;

    if (options.sendNotifications) {
      const delivery = await dispatchOpsNotification({
        alertKey: "budget_circuit_stop",
        severity: vmStopResult.ok ? "action" : "crit",
        title,
        message,
        whatHappened: message,
        whatToDo: vmStopResult.ok
          ? "1. 主机已停机止损，计算与公网出站计费已停止，数据库磁盘和云端备份完好。2. 先核查账单确认超支原因，决定恢复上线时再手动解除熔断并开机。"
          : "1. 自动停机调用失败，请立即登录 GCP 控制台手动停止虚拟机，避免继续扣费。2. 停机后再核查费用来源与服务账号权限。",
        whereToAct: vmStopResult.ok
          ? `恢复服务时打开「运维监控」（${monitorUrl}）→ 在「费用预算与自动停机熔断」卡片下方填备注 → 点击「解除熔断并恢复开机」。`
          : `立即打开 GCP 虚拟机页面（https://console.cloud.google.com/compute/instances?project=${gcpCfg.projectId}）→ 勾选「${gcpCfg.vmName}」→ 点击顶部「停止」。`,
        alertEmail: config.alert_email,
        dashboardUrl: monitorUrl,
        metadata: { vmStopResult, effective_usd: budget.effectiveCostUsd },
      });
      notificationsSent += 1;
      await recordAlertEvent({
        alert_key: "budget_circuit_stop",
        severity: vmStopResult.ok ? "action" : "crit",
        title,
        message,
        channel: delivery.channels.join(",") || "recorded_only",
        delivered: delivery.delivered,
        metadata: { vmStopResult, errors: delivery.errors },
      });
    }
  }

  return {
    dashboard,
    notificationsSent,
    circuitAction: decision.action,
    vmStopResult,
  };
}

export type GcpBudgetPubSubData = {
  budgetDisplayName?: string;
  alertThresholdExceeded?: number;
  costAmount?: number;
  costIntervalStart?: string;
  budgetAmount?: number;
  budgetAmountType?: string;
  currencyCode?: string;
};

export async function handleBudgetPubSubPayload(payload: GcpBudgetPubSubData): Promise<{
  recorded: boolean;
  deduplicated?: boolean;
  ignored?: boolean;
  costAmount: number;
  budgetAmount: number;
  circuitAction: CircuitActionDecision["action"];
  notificationsSent: number;
}> {
  const costAmount = Number(payload.costAmount);
  const budgetAmount = Number(payload.budgetAmount);
  if (!Number.isFinite(costAmount) || costAmount < 0 || !Number.isFinite(budgetAmount) || budgetAmount <= 0) {
    throw new AdminError("无效的 GCP 预算推送数据");
  }

  const displayName = (payload.budgetDisplayName || "").trim();
  if (displayName && !/peelpage/i.test(displayName)) {
    return {
      recorded: false,
      ignored: true,
      costAmount,
      budgetAmount,
      circuitAction: "none",
      notificationsSent: 0,
    };
  }

  const startDate = payload.costIntervalStart ? new Date(payload.costIntervalStart) : new Date();
  const billingMonth = Number.isNaN(startDate.getTime()) ? billingMonthKey() : billingMonthKey(startDate);
  const normalizedCost = Number(costAmount.toFixed(4));
  const normalizedBudget = Number(budgetAmount.toFixed(2));
  const normalizedCurrency = (payload.currencyCode || "USD").trim().toUpperCase();
  const normalizedThreshold =
    typeof payload.alertThresholdExceeded === "number" && Number.isFinite(payload.alertThresholdExceeded)
      ? payload.alertThresholdExceeded
      : null;

  // Deduplicate unchanged Pub/Sub heartbeat notifications within 6 hours to prevent snapshot table bloat and redundant API fan-out.
  const currentHealth = await loadDbHealthSnapshot();
  const prev = currentHealth?.latest_billing_snapshot;
  if (
    prev &&
    prev.source === "gcp_budget_pubsub" &&
    prev.billing_month === billingMonth &&
    Math.abs(toNumber(prev.cost_amount, -1) - normalizedCost) < 0.0001 &&
    Math.abs(toNumber(prev.budget_amount, -1) - normalizedBudget) < 0.01 &&
    (prev.currency_code || "USD").toUpperCase() === normalizedCurrency &&
    (prev.threshold_exceeded ?? null) === normalizedThreshold
  ) {
    const prevMs = new Date(prev.recorded_at).getTime();
    if (Number.isFinite(prevMs) && Date.now() - prevMs < 6 * 3_600_000) {
      return {
        recorded: false,
        deduplicated: true,
        costAmount,
        budgetAmount,
        circuitAction: "none",
        notificationsSent: 0,
      };
    }
  }

  await recordBudgetSnapshot({
    source: "gcp_budget_pubsub",
    billing_month: billingMonth,
    cost_amount: normalizedCost,
    budget_amount: normalizedBudget,
    currency_code: normalizedCurrency,
    threshold_exceeded: normalizedThreshold,
    cost_interval_start: payload.costIntervalStart || null,
    raw_payload: payload as Record<string, unknown>,
  });

  const result = await runMonitorCheck({
    trigger: "budget_pubsub",
    sendNotifications: true,
  });

  return {
    recorded: true,
    costAmount,
    budgetAmount,
    circuitAction: result.circuitAction,
    notificationsSent: result.notificationsSent,
  };
}

export async function overrideBudgetCircuit(
  adminEmail: string,
  note: string,
  resumeVm: boolean
): Promise<{ config: MonitorConfig; vmStarted: boolean; vmError?: string }> {
  const trimmedNote = note.trim();
  if (trimmedNote.length < 2) {
    throw new AdminError("请填写至少两个字的解除熔断原因");
  }
  const nowIso = new Date().toISOString();
  const month = billingMonthKey();
  let vmStarted = false;
  let vmError: string | undefined;

  if (resumeVm) {
    const startRes = await controlGcpVm("start");
    vmStarted = startRes.ok;
    vmError = startRes.error;
    if (startRes.ok) {
      try {
        const opsCfg = await loadClientOpsConfig();
        if (opsCfg.maintenance_mode) {
          await saveClientOpsConfig({ ...opsCfg, maintenance_mode: false });
        }
      } catch {
        // Non-blocking if VM is still booting PostgreSQL
      }
    }
  }

  const next = await saveMonitorConfig({
    circuit_state: "overridden",
    circuit_month: month,
    circuit_stop_scheduled_at: null,
    circuit_overridden_at: nowIso,
    circuit_overridden_by: adminEmail,
    circuit_override_note: trimmedNote,
  });

  await recordAuditLog({
    adminEmail,
    actionType: "override_budget_circuit",
    note: `解除 ${month} 预算自动停机熔断：${trimmedNote}${resumeVm ? (vmStarted ? "（已发送主机启动指令）" : `（主机启动未成功：${vmError || "请手动确认"}）`) : ""}`,
    payload: { month, resume_vm: resumeVm, vm_started: vmStarted, vm_error: vmError ?? null },
  });

  const adminBaseUrl = (process.env.ADMIN_PUBLIC_URL || "https://admin-peelpage.poyocraft.com").trim().replace(/\/$/, "");
  const delivery = await dispatchOpsNotification({
    alertKey: "budget_circuit_override",
    severity: "action",
    title: `管理员已手动解除 ${month} 预算熔断`,
    message: `操作人：${adminEmail}\n原因：${trimmedNote}\n本月后续费用将不再触发自动停机。${resumeVm ? (vmStarted ? "\n已向 peelpage-api 发送开机指令。" : `\n主机恢复指令失败：${vmError || "未知错误"}`) : ""}`,
    whatHappened: `管理员 ${adminEmail} 已手动解除 ${month} 预算自动停机保护（备注：${trimmedNote}）。${resumeVm ? (vmStarted ? "已同步发送开机指令。" : `开机指令失败：${vmError || "未知错误"}。`) : ""}`,
    whatToDo:
      "1. 本月剩余时间不再触发自动停机，请定期关注费用走势。2. 若非本人操作，立即修改管理后台密码并检查审计日志。",
    whereToAct: `打开「运维监控」（${adminBaseUrl}/monitor）核对主机和费用状态；查看操作明细请打开「审计日志」（${adminBaseUrl}/audit）。`,
    alertEmail: next.alert_email,
    dashboardUrl: `${adminBaseUrl}/monitor`,
  });

  await recordAlertEvent({
    alert_key: "budget_circuit_override",
    severity: "action",
    title: `手动解除 ${month} 预算熔断`,
    message: `操作人 ${adminEmail}：${trimmedNote}`,
    channel: delivery.channels.join(",") || "recorded_only",
    delivered: delivery.delivered,
  });

  return { config: next, vmStarted, vmError };
}

export async function manualControlBackendVm(
  action: "stop" | "start",
  adminEmail: string,
  note: string
): Promise<{ ok: boolean; error?: string }> {
  const trimmedNote = note.trim();
  if (trimmedNote.length < 2) {
    throw new AdminError("请填写至少两个字的操作原因");
  }

  const nowIso = new Date().toISOString();
  if (action === "stop") {
    const prevConfig = await loadMonitorConfig();
    let prevMaintenanceMode: boolean | null = null;
    try {
      const opsCfg = await loadClientOpsConfig();
      prevMaintenanceMode = opsCfg.maintenance_mode;
      if (!opsCfg.maintenance_mode) {
        await saveClientOpsConfig({ ...opsCfg, maintenance_mode: true });
      }
    } catch {
      // Non-blocking
    }
    await saveMonitorConfig({
      circuit_state: "stopped",
      circuit_month: billingMonthKey(),
      circuit_stopped_at: nowIso,
    }).catch(() => {});
    await recordAuditLog({
      adminEmail,
      actionType: "manual_vm_control",
      note: `手动停止主机 ${getGcpTargetConfig().vmName}：${trimmedNote}`,
      payload: { action },
    }).catch(() => {});
    await recordAlertEvent({
      alert_key: "manual_vm_control",
      severity: "action",
      title: "管理员手动停止后端主机",
      message: `操作人 ${adminEmail}：${trimmedNote}`,
      channel: "admin_action",
      delivered: true,
    }).catch(() => {});

    const res = await controlGcpVm("stop");
    if (!res.ok) {
      await saveMonitorConfig({
        circuit_state: prevConfig.circuit_state,
        circuit_month: prevConfig.circuit_month,
        circuit_stopped_at: prevConfig.circuit_stopped_at,
      }).catch(() => {});
      if (prevMaintenanceMode === false) {
        try {
          const opsCfg = await loadClientOpsConfig();
          if (opsCfg.maintenance_mode) {
            await saveClientOpsConfig({ ...opsCfg, maintenance_mode: false });
          }
        } catch {
          // Ignore rollback error
        }
      }
      throw new AdminError(`执行主机停机失败：${res.error || "未知错误"}`);
    }
    return res;
  }

  const res = await controlGcpVm("start");
  if (!res.ok) {
    throw new AdminError(`执行主机启动失败：${res.error || "未知错误"}`);
  }

  const current = await loadMonitorConfig();
  if (current.circuit_state === "stopped") {
    await saveMonitorConfig({
      circuit_state: "overridden",
      circuit_month: billingMonthKey(),
      circuit_overridden_at: nowIso,
      circuit_overridden_by: adminEmail,
      circuit_override_note: trimmedNote,
    });
  }

  await recordAuditLog({
    adminEmail,
    actionType: "manual_vm_control",
    note: `手动启动主机 ${getGcpTargetConfig().vmName}：${trimmedNote}`,
    payload: { action, operation: res.operationName ?? null },
  });

  await recordAlertEvent({
    alert_key: "manual_vm_control",
    severity: "action",
    title: "管理员手动启动后端主机",
    message: `操作人 ${adminEmail}：${trimmedNote}`,
    channel: "admin_action",
    delivered: true,
  });

  return res;
}

export async function sendMonitorTestAlert(adminEmail: string): Promise<{ delivered: boolean; channels: string[]; errors: string[] }> {
  const config = await loadMonitorConfig();
  const adminBaseUrl = (process.env.ADMIN_PUBLIC_URL || "https://admin-peelpage.poyocraft.com").trim().replace(/\/$/, "");
  const delivery = await dispatchOpsNotification({
    alertKey: "manual_test_alert",
    severity: "warn",
    title: "测试告警通知链路验证",
    message: `这是一条由管理员 ${adminEmail} 在 PeelPage 运维监控看板发起的测试通知。\n当前月度预算：${formatUsd(config.monthly_budget_usd)}（${config.warn_percent}% 预警 / ${config.crit_percent}% 严重 / ${config.hard_stop_percent}% 触发 ${config.hard_stop_grace_hours} 小时自动停机熔断）。`,
    whatHappened: `管理员 ${adminEmail} 在后台手动发起了一条测试告警，用于验证中文告警邮件的收信与指引格式正常。当前月度预算 ${formatUsd(config.monthly_budget_usd)}（${config.warn_percent}% 预警 / ${config.crit_percent}% 严重 / ${config.hard_stop_percent}% 触发 ${config.hard_stop_grace_hours} 小时自动停机）。`,
    whatToDo: "1. 本次为测试通知，无需执行故障处理。2. 确认邮件中能清晰看到「发生了什么 / 你现在该怎么做 / 打开哪个页面、操作什么」三段提示即可。",
    whereToAct: `打开「运维监控」（${adminBaseUrl}/monitor）→ 右下角「近期告警与熔断记录」可核对本次发送记录，左侧「预算、告警与熔断规则配置」可随时调整阈值和邮箱。`,
    alertEmail: config.alert_email,
    dashboardUrl: `${adminBaseUrl}/monitor`,
    metadata: { test: true, requested_by: adminEmail },
  });

  await recordAlertEvent({
    alert_key: "manual_test_alert",
    severity: "action",
    title: "发送测试告警通知",
    message: `收件邮箱：${config.alert_email}，渠道：${delivery.channels.join(", ") || "本地模式未启用外部发送"}`,
    channel: delivery.channels.join(",") || "local_only",
    delivered: delivery.delivered,
    metadata: { errors: delivery.errors },
  });

  await recordAuditLog({
    adminEmail,
    actionType: "send_monitor_test_alert",
    note: `向 ${config.alert_email} 发送运维测试告警`,
    payload: { email: config.alert_email, channels: delivery.channels, delivered: delivery.delivered },
  });

  return delivery;
}
