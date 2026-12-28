export type CircuitState = "normal" | "countdown" | "stopped" | "overridden";
export type AlertSeverity = "ok" | "warn" | "crit";

export type MonitorConfig = {
  monthly_budget_usd: number;
  warn_percent: number;
  crit_percent: number;
  hard_stop_percent: number;
  hard_stop_grace_hours: number;
  auto_stop_enabled: boolean;
  alert_email: string;
  alert_cooldown_minutes: number;
  disk_warn_percent: number;
  disk_crit_percent: number;
  egress_warn_gb: number;
  egress_crit_gb: number;
  db_conn_warn_percent: number;
  db_conn_crit_percent: number;
  backup_max_age_hours: number;
  signup_1h_warn: number;
  signup_1h_crit: number;
  circuit_state: CircuitState;
  circuit_month: string;
  circuit_triggered_at: string | null;
  circuit_stop_scheduled_at: string | null;
  circuit_stopped_at: string | null;
  circuit_overridden_at: string | null;
  circuit_overridden_by: string | null;
  circuit_override_note: string | null;
  updated_at?: string;
};

export const DEFAULT_MONITOR_CONFIG: MonitorConfig = {
  monthly_budget_usd: 45,
  warn_percent: 80,
  crit_percent: 100,
  hard_stop_percent: 130,
  hard_stop_grace_hours: 4,
  auto_stop_enabled: true,
  alert_email: "ops@peelpage.app",
  alert_cooldown_minutes: 360,
  disk_warn_percent: 75,
  disk_crit_percent: 85,
  egress_warn_gb: 140,
  egress_crit_gb: 180,
  db_conn_warn_percent: 70,
  db_conn_crit_percent: 85,
  backup_max_age_hours: 26,
  signup_1h_warn: 200,
  signup_1h_crit: 1000,
  circuit_state: "normal",
  circuit_month: "",
  circuit_triggered_at: null,
  circuit_stop_scheduled_at: null,
  circuit_stopped_at: null,
  circuit_overridden_at: null,
  circuit_overridden_by: null,
  circuit_override_note: null,
};

export type ContainerStatus = {
  name: string;
  state: string;
  health: string;
  restarts: number;
};

export type HostHeartbeat = {
  host_name: string;
  disk_total_bytes: number;
  disk_used_bytes: number;
  disk_used_percent: number;
  mem_total_mb: number;
  mem_available_mb: number;
  mem_used_percent: number;
  swap_total_mb: number;
  swap_used_mb: number;
  load_1m: number;
  load_5m: number;
  uptime_seconds: number;
  containers: ContainerStatus[];
  apple_jwt_days_left: number | null;
  storage_backend: string;
  recorded_at: string;
};

export type HeartbeatPoint = {
  disk_used_percent: number;
  mem_used_percent: number;
  swap_used_mb: number;
  load_1m: number;
  recorded_at: string;
};

export type TopTableStat = {
  table_name: string;
  total_bytes: number;
  approx_rows: number;
};

export type BillingSnapshot = {
  source: "gcp_budget_pubsub" | "gcp_bigquery" | "estimated";
  billing_month: string;
  cost_amount: number;
  budget_amount: number;
  currency_code: string;
  threshold_exceeded: number | null;
  cost_interval_start: string | null;
  raw_payload?: Record<string, unknown>;
  recorded_at: string;
};

export type DbHealthSnapshot = {
  collected_at: string;
  db: {
    size_bytes: number;
    total_connections: number;
    active_connections: number;
    max_connections: number;
    cache_hit_ratio: number;
    top_tables: TopTableStat[];
  };
  storage: {
    object_count: number;
    total_bytes: number;
  };
  activity: {
    signups_1h: number;
    signups_24h: number;
    anonymous_signups_24h: number;
    total_users: number;
    active_pro_users: number;
    purchases_active_24h: number;
    purchases_inactive_24h: number;
    fish_issued_24h: number;
    ad_topup_count_24h: number;
    ad_topup_max_user_24h: number;
    audit_events_24h: number;
  };
  latest_heartbeat: HostHeartbeat | null;
  recent_heartbeats: HeartbeatPoint[];
  latest_billing_snapshot: BillingSnapshot | null;
  recent_billing_snapshots: BillingSnapshot[];
};

export type GcpMetricsSnapshot = {
  available: boolean;
  collectedAt?: string;
  projectId: string;
  region: string;
  zone: string;
  vmName: string;
  vmStatus: string;
  vmMachineType: string;
  vmDiskGb: number;
  vmCreatedAt?: string | null;
  vmEgressMonthBytes: number | null;
  vmCpuPercent1h: number | null;
  cloudRunRequestsMonth: number | null;
  cloudRun5xx24h: number | null;
  pubsubUndelivered: number | null;
  pubsubOldestUnackedSec: number | null;
  backupBucketName: string;
  backupLatestName: string | null;
  backupLatestAt: string | null;
  backupLatestBytes: number | null;
  backupAgeHours: number | null;
  backupTotalCount: number | null;
  backupTotalBytes: number | null;
  artifactRegistryBytes: number | null;
  secretEnabledVersions: number | null;
  bqMonthNetUsd: number | null;
  bqMonthGrossUsd?: number | null;
  bqMonthCreditsUsd?: number | null;
  bqLatestExportAt?: string | null;
  bqTablePending?: boolean;
  bqYesterdayUsd: number | null;
  bqServiceBreakdown: Array<{ service: string; netUsd: number; grossUsd?: number; creditsUsd?: number }>;
  errors: string[];
};

export type CloudflareMetricsSnapshot = {
  configured: boolean;
  r2BucketName: string;
  r2StorageBytes: number | null;
  r2ClassAMonth: number | null;
  r2ClassBMonth: number | null;
  zoneRequests24h: number | null;
  zoneCacheHitPercent: number | null;
  error: string | null;
};

export type EndpointProbeResult = {
  id: string;
  label: string;
  url: string;
  ok: boolean;
  status: number | null;
  latencyMs: number;
  tlsDaysLeft: number | null;
  error: string | null;
};

export type CostLineItem = {
  name: string;
  amountUsd: number;
  note: string;
  asOf: string;
  grossUsd?: number;
  creditsUsd?: number;
};

export type BudgetStatus = {
  billingMonth: string;
  budgetUsd: number;
  officialCostUsd: number | null;
  officialSource: "gcp_bigquery" | "gcp_budget_pubsub" | null;
  officialUpdatedAt: string | null;
  billingAsOf: string;
  billingBasisLabel: string;
  estimatedAsOf: string;
  estimatedHours: number;
  vmCreatedAt: string | null;
  bqGrossCostUsd: number | null;
  bqCreditsUsd: number | null;
  netPayableUsd: number | null;
  bqTablePending: boolean;
  estimatedCostUsd: number;
  effectiveCostUsd: number;
  projectedMonthEndUsd: number;
  usedPercent: number;
  warnUsd: number;
  critUsd: number;
  hardStopUsd: number;
  status: "ok" | "warn" | "crit" | "hard_stop";
  breakdown: CostLineItem[];
};

export type QuotaBar = {
  key: string;
  label: string;
  usedLabel: string;
  limitLabel: string;
  percent: number | null;
  severity: AlertSeverity;
  note: string;
};

export type AlertCheckItem = {
  key: string;
  title: string;
  severity: AlertSeverity;
  metricValue: string;
  message: string;
};

export type AlertStateRow = {
  alert_key: string;
  severity: AlertSeverity;
  title: string;
  message: string;
  metric_value: string;
  last_notified_at: string | null;
  last_changed_at: string;
  updated_at: string;
};

export type AlertEventRow = {
  id: string;
  alert_key: string;
  severity: "ok" | "warn" | "crit" | "action";
  title: string;
  message: string;
  channel: string;
  delivered: boolean;
  metadata?: Record<string, unknown>;
  created_at: string;
};

export type CircuitActionDecision = {
  nextConfigPatch: Partial<MonitorConfig>;
  action: "none" | "start_countdown" | "execute_stop" | "reset_new_month";
  eventTitle?: string;
  eventMessage?: string;
};

export type MonitorDashboardData = {
  generatedAt: string;
  remoteMode: boolean;
  dbReachable: boolean;
  dbError?: string | null;
  config: MonitorConfig;
  budget: BudgetStatus;
  quotas: QuotaBar[];
  gcp: GcpMetricsSnapshot;
  cloudflare: CloudflareMetricsSnapshot;
  dbHealth: DbHealthSnapshot | null;
  probes: EndpointProbeResult[];
  checks: AlertCheckItem[];
  recentEvents: AlertEventRow[];
};
