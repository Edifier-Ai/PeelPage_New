import fs from "fs";
import os from "os";
import path from "path";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { POST as budgetWebhookPost } from "@/app/api/monitor/budget-webhook/route";
import { POST as monitorCheckPost } from "@/app/api/monitor/check/route";
import {
  billingMonthKey,
  buildAlertGuidance,
  computeBudgetStatus,
  evaluateAlertChecks,
  evaluateCircuitBreakerDecision,
  evaluateVmMemorySeverity,
  formatBillingTime,
  handleBudgetPubSubPayload,
  listRecentAlertEvents,
  loadMonitorConfig,
  overrideBudgetCircuit,
  runMonitorCheck,
  saveMonitorConfig,
} from "@/lib/monitor";
import { buildBqBillingQuery } from "@/lib/gcp";
import { clampUtf8Bytes } from "@/lib/monitor-notify";
import { DEFAULT_MONITOR_CONFIG, type GcpMetricsSnapshot } from "@/lib/monitor-types";

const ORIGINAL_ENV = { ...process.env };

function makeBaseGcpMetrics(overrides: Partial<GcpMetricsSnapshot> = {}): GcpMetricsSnapshot {
  return {
    available: true,
    projectId: "peelpage-penguinjournal",
    region: "us-central1",
    zone: "us-central1-a",
    vmName: "peelpage-api",
    vmStatus: "RUNNING",
    vmMachineType: "e2-medium",
    vmDiskGb: 50,
    vmEgressMonthBytes: 12 * 1024 * 1024 * 1024,
    vmCpuPercent1h: 8.5,
    cloudRunRequestsMonth: 1200,
    cloudRun5xx24h: 0,
    pubsubUndelivered: 0,
    pubsubOldestUnackedSec: 0,
    backupBucketName: "peelpage-db-backups-peelpage-penguinjournal",
    backupLatestName: "daily/peelpage-db-20261222T030001Z.sql.gz",
    backupLatestAt: "2026-12-22T03:00:05.000Z",
    backupLatestBytes: 85_000,
    backupAgeHours: 3.0,
    backupTotalCount: 2,
    backupTotalBytes: 168_000,
    artifactRegistryBytes: 95 * 1024 * 1024,
    secretEnabledVersions: 3,
    bqMonthNetUsd: null,
    bqYesterdayUsd: null,
    bqServiceBreakdown: [],
    errors: [],
    ...overrides,
  };
}

describe("Operations monitoring, $45 gross budget tiers & 4h auto-stop circuit breaker", () => {
  let tmpDir: string;

  beforeEach(() => {
    process.env = { ...ORIGINAL_ENV };
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "peelpage-monitor-test-"));
    process.env.ADMIN_DATA_DIR = tmpDir;
    process.env.OPS_SKIP_EXTERNAL_PROBES = "1";
    process.env.OPS_CRON_SECRET = "test-cron-secret-123456";
    process.env.OPS_BUDGET_WEBHOOK_TOKEN = "test-budget-token-654321";
    delete process.env.SUPABASE_URL;
    delete process.env.SUPABASE_SERVICE_ROLE_KEY;
    delete process.env.GCP_ACCESS_TOKEN;
    delete process.env.RESEND_API_KEY;
    delete process.env.OPS_ALERT_EMAIL;
    delete process.env.OPS_ALERT_WEBHOOK_URL;
  });

  afterEach(() => {
    process.env = { ...ORIGINAL_ENV };
    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  it("loads default $45 budget, 80%/100%/130% thresholds, 4h grace period, and ops@peelpage.app email with env fallback", async () => {
    const cfg = await loadMonitorConfig();
    expect(cfg.monthly_budget_usd).toBe(45);
    expect(cfg.warn_percent).toBe(80);
    expect(cfg.crit_percent).toBe(100);
    expect(cfg.hard_stop_percent).toBe(130);
    expect(cfg.hard_stop_grace_hours).toBe(4);
    expect(cfg.auto_stop_enabled).toBe(true);
    expect(cfg.alert_email).toBe("ops@peelpage.app");

    process.env.OPS_ALERT_EMAIL = "custom-ops@peelpage.app";
    const envCfg = await loadMonitorConfig();
    expect(envCfg.alert_email).toBe("custom-ops@peelpage.app");
  });

  it("validates threshold ordering and persists updates cleanly", async () => {
    await expect(saveMonitorConfig({ warn_percent: 105, crit_percent: 100 })).rejects.toThrow(/预警比例/);
    await expect(saveMonitorConfig({ alert_email: "not-an-email" })).rejects.toThrow(/邮箱/);

    const updated = await saveMonitorConfig({
      monthly_budget_usd: 50,
      warn_percent: 75,
      crit_percent: 100,
      hard_stop_percent: 130,
      hard_stop_grace_hours: 6,
    });
    expect(updated.monthly_budget_usd).toBe(50);
    expect(updated.hard_stop_grace_hours).toBe(6);
    const reloaded = await loadMonitorConfig();
    expect(reloaded.monthly_budget_usd).toBe(50);
    expect(reloaded.hard_stop_grace_hours).toBe(6);
  });

  it("classifies 80% ($36) warn, 100% ($45) crit, and 130% ($58.50) hard_stop accurately", () => {
    const now = new Date("2026-12-22T06:00:00.000Z");
    const month = billingMonthKey(now);
    const gcp = makeBaseGcpMetrics();

    const okBudget = computeBudgetStatus(
      DEFAULT_MONITOR_CONFIG,
      gcp,
      {
        source: "gcp_budget_pubsub",
        billing_month: month,
        cost_amount: 31.5,
        budget_amount: 45,
        currency_code: "USD",
        threshold_exceeded: null,
        cost_interval_start: "2026-12-01T08:00:00.000Z",
        recorded_at: now.toISOString(),
      },
      now
    );
    expect(okBudget.status).toBe("ok");
    expect(okBudget.warnUsd).toBe(36);
    expect(okBudget.critUsd).toBe(45);
    expect(okBudget.hardStopUsd).toBe(58.5);
    expect(okBudget.breakdown).toHaveLength(1);
    expect(okBudget.breakdown[0].amountUsd).toBe(31.5);

    const warnBudget = computeBudgetStatus(
      DEFAULT_MONITOR_CONFIG,
      gcp,
      {
        source: "gcp_budget_pubsub",
        billing_month: month,
        cost_amount: 36.0,
        budget_amount: 45,
        currency_code: "USD",
        threshold_exceeded: 0.8,
        cost_interval_start: "2026-12-01T08:00:00.000Z",
        recorded_at: now.toISOString(),
      },
      now
    );
    expect(warnBudget.status).toBe("warn");

    const critBudget = computeBudgetStatus(
      DEFAULT_MONITOR_CONFIG,
      gcp,
      {
        source: "gcp_budget_pubsub",
        billing_month: month,
        cost_amount: 45.5,
        budget_amount: 45,
        currency_code: "USD",
        threshold_exceeded: 1.0,
        cost_interval_start: "2026-12-01T08:00:00.000Z",
        recorded_at: now.toISOString(),
      },
      now
    );
    expect(critBudget.status).toBe("crit");

    const hardStopBudget = computeBudgetStatus(
      DEFAULT_MONITOR_CONFIG,
      gcp,
      {
        source: "gcp_budget_pubsub",
        billing_month: month,
        cost_amount: 58.5,
        budget_amount: 45,
        currency_code: "USD",
        threshold_exceeded: 1.3,
        cost_interval_start: "2026-12-01T08:00:00.000Z",
        recorded_at: now.toISOString(),
      },
      now
    );
    expect(hardStopBudget.status).toBe("hard_stop");
  });

  it("runs full 4h auto-stop circuit breaker lifecycle: countdown -> execute_stop -> manual override", () => {
    const t0 = new Date("2026-12-22T06:00:00.000Z");
    const month = billingMonthKey(t0);
    const gcp = makeBaseGcpMetrics();
    const overBudget = computeBudgetStatus(
      DEFAULT_MONITOR_CONFIG,
      gcp,
      {
        source: "gcp_budget_pubsub",
        billing_month: month,
        cost_amount: 60.0,
        budget_amount: 45,
        currency_code: "USD",
        threshold_exceeded: 1.3,
        cost_interval_start: "2026-12-01T08:00:00.000Z",
        recorded_at: t0.toISOString(),
      },
      t0
    );

    const step1 = evaluateCircuitBreakerDecision(DEFAULT_MONITOR_CONFIG, overBudget, t0);
    expect(step1.action).toBe("start_countdown");
    expect(step1.nextConfigPatch.circuit_state).toBe("countdown");
    expect(step1.nextConfigPatch.circuit_stop_scheduled_at).toBe("2026-12-22T10:00:00.000Z");

    const countdownCfg = { ...DEFAULT_MONITOR_CONFIG, ...step1.nextConfigPatch };

    const t2 = new Date("2026-12-22T08:00:00.000Z");
    const step2 = evaluateCircuitBreakerDecision(countdownCfg, overBudget, t2);
    expect(step2.action).toBe("none");

    const t4 = new Date("2026-12-22T10:00:01.000Z");
    const step3 = evaluateCircuitBreakerDecision(countdownCfg, overBudget, t4);
    expect(step3.action).toBe("execute_stop");
    expect(step3.nextConfigPatch.circuit_state).toBe("stopped");

    const overriddenCfg = {
      ...DEFAULT_MONITOR_CONFIG,
      circuit_state: "overridden" as const,
      circuit_month: month,
    };
    const step4 = evaluateCircuitBreakerDecision(overriddenCfg, overBudget, t4);
    expect(step4.action).toBe("none");

    const nextMonthDate = new Date("2027-01-01T09:00:00.000Z");
    const nextMonthBudget = { ...overBudget, billingMonth: "2027-01" };
    const step5 = evaluateCircuitBreakerDecision(overriddenCfg, nextMonthBudget, nextMonthDate);
    expect(step5.action).toBe("reset_new_month");
    expect(step5.nextConfigPatch.circuit_state).toBe("normal");
  });

  it("handles Pub/Sub budget webhook auth, ignores unrelated budgets, deduplicates repeats, and triggers countdown at 130%", async () => {
    const unauthorized = await budgetWebhookPost(
      new Request("https://admin-peelpage.poyocraft.com/api/monitor/budget-webhook", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ costAmount: 60, budgetAmount: 45 }),
      })
    );
    expect(unauthorized.status).toBe(401);

    const ignored = await handleBudgetPubSubPayload({
      budgetDisplayName: "Other Account Budget ($60 USD)",
      costAmount: 55,
      budgetAmount: 60,
      currencyCode: "USD",
      costIntervalStart: new Date().toISOString(),
    });
    expect(ignored.recorded).toBe(false);
    expect(ignored.ignored).toBe(true);

    const payload = {
      budgetDisplayName: "PeelPage Monthly Gross Budget ($45 USD)",
      alertThresholdExceeded: 1.3,
      costAmount: 59.5,
      budgetAmount: 45,
      currencyCode: "USD",
      costIntervalStart: new Date().toISOString(),
    };
    const encoded = Buffer.from(JSON.stringify(payload), "utf8").toString("base64");
    const authorized = await budgetWebhookPost(
      new Request(
        "https://admin-peelpage.poyocraft.com/api/monitor/budget-webhook?token=test-budget-token-654321",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ message: { data: encoded } }),
        }
      )
    );
    expect(authorized.status).toBe(200);
    const body = (await authorized.json()) as { ok: boolean; circuitAction: string; costAmount: number };
    expect(body.ok).toBe(true);
    expect(body.costAmount).toBe(59.5);
    expect(body.circuitAction).toBe("start_countdown");

    const dup = await handleBudgetPubSubPayload(payload);
    expect(dup.recorded).toBe(false);
    expect(dup.deduplicated).toBe(true);

    const cfgAfter = await loadMonitorConfig();
    expect(cfgAfter.circuit_state).toBe("countdown");
    expect(cfgAfter.circuit_stop_scheduled_at).not.toBeNull();

    const overrideRes = await overrideBudgetCircuit("admin@peelpage.app", "已核查账单，本月放行", false);
    expect(overrideRes.config.circuit_state).toBe("overridden");
    const events = await listRecentAlertEvents(20);
    expect(events.some((e) => e.alert_key === "budget_circuit_countdown")).toBe(true);
    expect(events.some((e) => e.alert_key === "budget_circuit_override")).toBe(true);
  });

  it("guards /api/monitor/check with cron secret and deduplicates repeated alerts inside cooldown", async () => {
    const unauth = await monitorCheckPost(
      new Request("https://admin-peelpage.poyocraft.com/api/monitor/check", { method: "POST" })
    );
    expect(unauth.status).toBe(401);

    await handleBudgetPubSubPayload({
      budgetDisplayName: "PeelPage Monthly Gross Budget ($45 USD)",
      costAmount: 37.0,
      budgetAmount: 45,
      currencyCode: "USD",
      alertThresholdExceeded: 0.8,
      costIntervalStart: new Date().toISOString(),
    });

    const res = await monitorCheckPost(
      new Request("https://admin-peelpage.poyocraft.com/api/monitor/check", {
        method: "POST",
        headers: {
          Authorization: "Bearer test-cron-secret-123456",
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ notify: true }),
      })
    );
    expect(res.status).toBe(200);
    const data = (await res.json()) as { ok: boolean; notificationsSent: number };
    expect(data.ok).toBe(true);
    expect(data.notificationsSent).toBe(0);

    const check = await runMonitorCheck({ trigger: "manual", sendNotifications: false });
    expect(check.dashboard.budget.status).toBe("warn");
  });

  it("produces structured Chinese runbooks within GCP 1024-byte extracted label limits for all alert keys", () => {
    const gcp = makeBaseGcpMetrics();
    const keys = [
      "db_unreachable",
      "budget_spend",
      "gcp_egress",
      "gcp_ar_quota",
      "gcp_secret_quota",
      "cf_r2_quota",
      "gcp_vm_status",
      "vm_heartbeat",
      "vm_disk",
      "vm_memory",
      "vm_containers",
      "apple_jwt_expiry",
      "db_connections",
      "abuse_signups",
      "abuse_ad_topup",
      "gcs_backup",
      "pubsub_rtdn",
      "endpoints_tls",
    ];

    for (const key of keys) {
      const guidance = buildAlertGuidance(
        {
          key,
          title: `测试项 ${key}`,
          severity: "crit",
          metricValue: "95%",
          message: `${key} 超过阈值`,
        },
        "https://admin-peelpage.poyocraft.com",
        gcp
      );
      expect(guidance.whatHappened.length).toBeGreaterThan(8);
      expect(guidance.whatToDo).toContain("1.");
      expect(guidance.whereToAct).toMatch(/https:\/\//);
      expect(guidance.whereToAct).not.toContain("~/peelpage/");
      expect(Buffer.byteLength(guidance.whatHappened, "utf8")).toBeLessThanOrEqual(960);
      expect(Buffer.byteLength(guidance.whatToDo, "utf8")).toBeLessThanOrEqual(960);
      expect(Buffer.byteLength(guidance.whereToAct, "utf8")).toBeLessThanOrEqual(960);
    }

    const recovery = buildAlertGuidance(
      {
        key: "vm_disk",
        title: "VM 磁盘使用率",
        severity: "ok",
        metricValue: "22%",
        message: "根目录已使用 22%，空间充足",
      },
      "https://admin-peelpage.poyocraft.com",
      gcp
    );
    expect(recovery.whatHappened).toContain("已恢复正常");
    expect(recovery.whereToAct).toContain("https://admin-peelpage.poyocraft.com/monitor");

    const clamped = clampUtf8Bytes("中".repeat(500), 100);
    expect(Buffer.byteLength(clamped, "utf8")).toBeLessThanOrEqual(100);
    expect(clamped.endsWith("…")).toBe(true);
  });

  it("evaluates VM memory severity without false-alarming on cold swap and applies recovery hysteresis", () => {
    expect(evaluateVmMemorySeverity(2838, 217)).toBe("ok");
    expect(evaluateVmMemorySeverity(2500, 480)).toBe("ok");
    expect(evaluateVmMemorySeverity(900, 260)).toBe("warn");
    expect(evaluateVmMemorySeverity(380, 0)).toBe("warn");
    expect(evaluateVmMemorySeverity(2200, 620)).toBe("warn");
    expect(evaluateVmMemorySeverity(180, 0)).toBe("crit");
    expect(evaluateVmMemorySeverity(480, 520)).toBe("crit");
    expect(evaluateVmMemorySeverity(2000, 1024)).toBe("crit");
    expect(evaluateVmMemorySeverity(500, 100, "ok")).toBe("ok");
    expect(evaluateVmMemorySeverity(500, 100, "warn")).toBe("warn");
    expect(evaluateVmMemorySeverity(600, 200, "warn")).toBe("ok");
    expect(evaluateVmMemorySeverity(1100, 480, "warn")).toBe("warn");
    expect(evaluateVmMemorySeverity(1100, 400, "warn")).toBe("ok");
  });

  it("estimates cost including in-use external IPv4 from max(monthStart, vmCreatedAt) and suppresses budget alarm when DB is unreachable", () => {
    const now = new Date("2026-12-23T17:21:18.000Z"); // 2026-12-24 01:21 UTC+8
    const gcp = makeBaseGcpMetrics({
      collectedAt: now.toISOString(),
      vmCreatedAt: "2026-12-21T15:21:18.000Z", // 50 hours before now
      bqTablePending: true,
    });

    const budget = computeBudgetStatus(DEFAULT_MONITOR_CONFIG, gcp, null, now);
    expect(budget.officialSource).toBeNull();
    expect(budget.estimatedHours).toBe(50);
    // 50h * 0.0335 = 1.675, disk = 5 * (50/744) = 0.336, external IPv4 = 50 * 0.005 = 0.25 => 2.26
    expect(budget.estimatedCostUsd).toBe(2.26);
    expect(budget.effectiveCostUsd).toBe(2.26);
    expect(budget.status).toBe("ok");
    expect(budget.projectedMonthEndUsd).toBeLessThan(13);
    expect(budget.billingAsOf).toBe(now.toISOString());
    expect(budget.billingBasisLabel).toContain("目录价估算（含固定 IP");
    expect(budget.billingBasisLabel).toContain("等待官方账单同步");
    expect(budget.breakdown.some((item) => item.name.includes("静态外部 IPv4"))).toBe(true);
    expect(budget.breakdown[0].asOf).toBe(now.toISOString());
    expect(formatBillingTime(budget.breakdown[0].asOf)).toBe("2026-12-24 01:21");

    const checks = evaluateAlertChecks(
      DEFAULT_MONITOR_CONFIG,
      budget,
      gcp,
      {
        configured: false,
        r2BucketName: "peelpage-assets",
        r2StorageBytes: null,
        r2ClassAMonth: null,
        r2ClassBMonth: null,
        zoneRequests24h: null,
        zoneCacheHitPercent: null,
        error: null,
      },
      null,
      [],
      now
    );
    const budgetCheck = checks.find((c) => c.key === "budget_spend");
    expect(budgetCheck?.severity).toBe("ok");
    expect(budgetCheck?.metricValue).toContain("2026-12-24 01:21");
    expect(budgetCheck?.message).toContain("基于 2026-12-24 01:21 获取的账单");

    const highEstimatedBudget = { ...budget, status: "warn" as const, effectiveCostUsd: 38 };
    const dbDownChecks = evaluateAlertChecks(
      DEFAULT_MONITOR_CONFIG,
      highEstimatedBudget,
      gcp,
      {
        configured: false,
        r2BucketName: "peelpage-assets",
        r2StorageBytes: null,
        r2ClassAMonth: null,
        r2ClassBMonth: null,
        zoneRequests24h: null,
        zoneCacheHitPercent: null,
        error: null,
      },
      null,
      [],
      now,
      { dbReachable: false, dbError: "fetch timeout" }
    );
    expect(dbDownChecks.find((c) => c.key === "db_unreachable")?.severity).toBe("crit");
    expect(dbDownChecks.find((c) => c.key === "budget_spend")?.severity).toBe("ok");
  });

  it("evaluates BigQuery official spend on gross cost while preserving credits and net payable", () => {
    const now = new Date("2026-12-23T17:30:00.000Z");
    const exportAt = "2026-12-23T16:05:00.000Z"; // 2026-12-24 00:05 UTC+8
    const gcp = makeBaseGcpMetrics({
      collectedAt: now.toISOString(),
      vmCreatedAt: "2026-12-21T15:21:18.000Z",
      bqMonthGrossUsd: 1.75,
      bqMonthCreditsUsd: -1.75,
      bqMonthNetUsd: 0,
      bqLatestExportAt: exportAt,
      bqServiceBreakdown: [
        { service: "Compute Engine", grossUsd: 1.74, creditsUsd: -1.74, netUsd: 0 },
        { service: "Cloud Run", grossUsd: 0.01, creditsUsd: -0.01, netUsd: 0 },
      ],
    });

    const budget = computeBudgetStatus(DEFAULT_MONITOR_CONFIG, gcp, null, now);
    expect(budget.officialSource).toBe("gcp_bigquery");
    expect(budget.effectiveCostUsd).toBe(1.75);
    expect(budget.netPayableUsd).toBe(0);
    expect(budget.projectedMonthEndUsd).toBeGreaterThan(1.75);
    expect(budget.status).toBe("ok");
    expect(budget.billingAsOf).toBe(exportAt);
    expect(formatBillingTime(budget.billingAsOf)).toBe("2026-12-24 00:05");
    expect(budget.billingBasisLabel).toBe("BigQuery 官方原价实账");
    expect(budget.bqGrossCostUsd).toBe(1.75);
    expect(budget.bqCreditsUsd).toBe(-1.75);
    expect(budget.breakdown).toHaveLength(2);
    expect(budget.breakdown[0].name).toBe("Compute Engine");
    expect(budget.breakdown[0].amountUsd).toBe(1.74);
    expect(budget.breakdown[0].note).toContain("赠金抵扣 -$1.74");
    expect(budget.breakdown[0].note).toContain("实付 $0.00");
    expect(budget.breakdown[0].asOf).toBe(exportAt);
    expect(formatBillingTime(budget.breakdown[0].asOf)).toBe("2026-12-24 00:05");
  });

  it("scopes BigQuery billing SQL strictly to project.id and excludes account-level NULL rows", () => {
    const sql = buildBqBillingQuery({
      bqBillingTable: "peelpage-penguinjournal.billing_export.gcp_billing_export_v1_000000_000000_000000",
      partitionStartDate: "2026-11-30",
      invoiceMonth: "202612",
      projectId: "peelpage-penguinjournal",
    });

    expect(sql).toContain("AND project.id = 'peelpage-penguinjournal'");
    expect(sql).not.toContain("project.id IS NULL");
    expect(sql).not.toContain("账户级费用");
  });
});
