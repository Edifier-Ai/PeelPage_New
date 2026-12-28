import Link from "next/link";
import { saveMonitorConfigAction } from "@/app/actions";
import { EntityForm } from "@/components/EntityForm";
import { CircuitBreakerControls, MonitorHeaderActions } from "@/components/MonitorControls";
import { Shell } from "@/components/Shell";
import { Badge, PageHeader, StatCard } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { formatBillingTime, formatBytes, formatSignedUsd, formatUsd, loadMonitorDashboardData } from "@/lib/monitor";
import type { AlertSeverity, CircuitState } from "@/lib/monitor-types";
import type { Tone } from "@/lib/status";
import { formatNumber } from "@/lib/types";

export const dynamic = "force-dynamic";

const SEVERITY_TONE: Record<AlertSeverity, Tone> = {
  ok: "green",
  warn: "amber",
  crit: "red",
};

const SEVERITY_LABEL: Record<AlertSeverity, string> = {
  ok: "正常",
  warn: "预警",
  crit: "严重",
};

const CIRCUIT_META: Record<CircuitState, { label: string; tone: Tone }> = {
  normal: { label: "待命保护中", tone: "green" },
  countdown: { label: "停机倒计时中", tone: "red" },
  stopped: { label: "已自动停机止损", tone: "red" },
  overridden: { label: "本月已手动放行", tone: "amber" },
};

function formatTime(iso: string | null | undefined): string {
  if (!iso) return "—";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "—";
  return new Intl.DateTimeFormat("zh-Hans", {
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
    timeZone: "Asia/Shanghai",
  }).format(d);
}

function formatCountdown(scheduledIso: string | null): string {
  if (!scheduledIso) return "—";
  const ms = new Date(scheduledIso).getTime() - Date.now();
  if (!Number.isFinite(ms)) return "—";
  if (ms <= 0) return "即将于下次巡检执行";
  const totalMin = Math.ceil(ms / 60_000);
  const hours = Math.floor(totalMin / 60);
  const mins = totalMin % 60;
  return `剩余 ${hours} 小时 ${mins} 分钟`;
}

export default async function MonitorPage() {
  await requireAdminSession();
  const data = await loadMonitorDashboardData();
  const { config, budget, quotas, gcp, dbHealth, probes, checks, recentEvents } = data;
  const hb = dbHealth?.latest_heartbeat ?? null;

  const critCount = checks.filter((c) => c.severity === "crit").length;
  const warnCount = checks.filter((c) => c.severity === "warn").length;
  const healthyContainers = (hb?.containers ?? []).filter((c) => c.state === "running").length;
  const totalContainers = (hb?.containers ?? []).length;

  const barScaleMax = Math.max(config.hard_stop_percent, Math.ceil(budget.usedPercent));
  const usedWidth = Math.min(100, Math.max(2, Math.round((budget.usedPercent / barScaleMax) * 100)));
  const warnMark = Math.round((config.warn_percent / barScaleMax) * 100);
  const critMark = Math.round((config.crit_percent / barScaleMax) * 100);
  const budgetMark = Math.round((100 / barScaleMax) * 100);

  const circuitMeta = CIRCUIT_META[config.circuit_state];
  const billingTimeLabel = formatBillingTime(budget.billingAsOf);
  const estimatedTimeLabel = formatBillingTime(budget.estimatedAsOf);
  const isOfficialBilling = budget.officialSource !== null;
  const breakdownIsBigQuery = budget.officialSource === "gcp_bigquery";
  const breakdownTimeLabel = breakdownIsBigQuery ? billingTimeLabel : estimatedTimeLabel;

  return (
    <Shell>
      <PageHeader
        title="运维监控"
        actions={
          <>
            <Link href="/ops" className="btn btn-secondary">
              远程热控开关
            </Link>
            <MonitorHeaderActions />
          </>
        }
      />

      {config.circuit_state === "countdown" || config.circuit_state === "stopped" ? (
        <section
          role="alert"
          className="mb-5 rounded-2xl border border-[#c95240] bg-[#f7e0dc]/70 p-4 text-[#7c2317]"
        >
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              <Badge tone="red" dot>
                {circuitMeta.label}
              </Badge>
              <p className="text-sm font-semibold">
                {config.circuit_state === "countdown"
                  ? `费用达到 ${formatUsd(budget.effectiveCostUsd)}（基于 ${billingTimeLabel} 获取的账单），${formatCountdown(config.circuit_stop_scheduled_at)}自动停止 ${gcp.vmName}`
                  : `${gcp.vmName} 已执行停机保护，数据库磁盘与云端备份完整保留`}
              </p>
            </div>
            <span className="text-xs">
              {config.circuit_state === "countdown"
                ? `计划停机：${formatTime(config.circuit_stop_scheduled_at)}`
                : `停机时间：${formatTime(config.circuit_stopped_at)}`}
            </span>
          </div>
        </section>
      ) : null}

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <StatCard
          label={`本月云原价消耗（${budget.billingMonth}）`}
          value={formatUsd(budget.effectiveCostUsd)}
          sub={`预算 ${formatUsd(budget.budgetUsd)}（已用 ${budget.usedPercent}%）· ${
            budget.netPayableUsd !== null ? `扣赠金实付 ${formatUsd(budget.netPayableUsd)} · ` : ""
          }${budget.billingBasisLabel}`}
        />
        <StatCard
          label="预计月底原价支出"
          value={formatUsd(budget.projectedMonthEndUsd)}
          sub={`基于 ${billingTimeLabel} 账单推算 · 预警 ${formatUsd(budget.warnUsd)} · 严重 ${formatUsd(budget.critUsd)} · 停机 ${formatUsd(budget.hardStopUsd)}`}
        />
        <StatCard
          label={`后端主机（${gcp.vmName}）`}
          value={
            gcp.vmStatus === "RUNNING"
              ? "运行中"
              : gcp.vmStatus === "TERMINATED" || gcp.vmStatus === "STOPPED"
                ? "已停机"
                : gcp.vmStatus === "STAGING" || gcp.vmStatus === "PROVISIONING"
                  ? "启动中"
                  : gcp.vmStatus === "STOPPING"
                    ? "停机中"
                    : hb
                      ? "心跳正常"
                      : "待接入"
          }
          sub={
            hb
              ? `容器 ${healthyContainers}/${totalContainers} · 磁盘 ${hb.disk_used_percent.toFixed(1)}% · 内存可用 ${hb.mem_available_mb} MB`
              : `${gcp.vmMachineType} · ${gcp.vmDiskGb} GB`
          }
        />
        <StatCard
          label="巡检告警状态"
          value={critCount > 0 ? `${critCount} 项严重` : warnCount > 0 ? `${warnCount} 项预警` : "全部正常"}
          sub={`共检查 ${checks.length} 项 · 邮箱 ${config.alert_email}`}
        />
      </div>

      {/* Section 1: Budget + Circuit Breaker & Free Tier Quotas */}
      <div className="mt-5 grid gap-5 xl:grid-cols-2">
        <Panel
          title="费用预算与自动停机熔断"
          extra={
            <Badge tone={circuitMeta.tone} dot>
              {circuitMeta.label}
            </Badge>
          }
        >
          <div className="flex flex-wrap items-baseline justify-between gap-2">
            <div className="flex flex-wrap items-baseline gap-2">
              <span className="text-2xl font-semibold tabular-nums">{formatUsd(budget.effectiveCostUsd)}</span>
              <span className="text-xs text-mute">
                / 预算 {formatUsd(budget.budgetUsd)} · 熔断线 {formatUsd(budget.hardStopUsd)}（{config.hard_stop_percent}%）
              </span>
              <Badge tone={isOfficialBilling ? "green" : "amber"}>
                {isOfficialBilling ? "官方实账" : "目录价估算"}
              </Badge>
            </div>
            <span className="text-xs text-mute">
              基于 {billingTimeLabel} 获取的账单
            </span>
          </div>

          <div className="mt-2 flex flex-wrap items-center justify-between gap-2 rounded-xl bg-elevated/60 px-3 py-2 text-xs text-mute">
            <span>
              口径：{budget.billingBasisLabel}
              {budget.bqGrossCostUsd !== null
                ? ` · 原价 ${formatUsd(budget.bqGrossCostUsd)} / 赠金抵扣 ${formatSignedUsd(budget.bqCreditsUsd ?? 0)} / 实付 ${formatUsd(budget.netPayableUsd ?? 0)}`
                : " · 按未扣赠金原价监控异常突增"}
            </span>
            <span>
              目录价参考（含固定 IP）：{formatUsd(budget.estimatedCostUsd)}（计费 {budget.estimatedHours}h · 整月固定基线约 $33.11）
            </span>
          </div>

          <div className="relative mt-3 h-3 overflow-hidden rounded-full bg-elevated">
            <div
              className={`h-full rounded-full transition-all ${
                budget.status === "hard_stop" || budget.status === "crit"
                  ? "bg-coral"
                  : budget.status === "warn"
                    ? "bg-[#d39a3a]"
                    : "bg-sage"
              }`}
              style={{ width: `${usedWidth}%` }}
            />
            <span className="absolute top-0 bottom-0 w-0.5 bg-[#8a5a14]/70" style={{ left: `${warnMark}%` }} title={`预警 ${config.warn_percent}%`} />
            <span className="absolute top-0 bottom-0 w-0.5 bg-[#9b3426]/80" style={{ left: `${critMark}%` }} title={`严重 ${config.crit_percent}%`} />
            <span className="absolute top-0 bottom-0 w-0.5 bg-ink/70" style={{ left: `${budgetMark}%` }} title="预算 100%" />
          </div>

          <div className="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-xs text-mute">
            <span>{config.warn_percent}% 预警：{formatUsd(budget.warnUsd)}</span>
            <span>{config.crit_percent}% 严重：{formatUsd(budget.critUsd)}</span>
            <span>100% 预算：{formatUsd(budget.budgetUsd)}</span>
            <span className="font-medium text-[#9b3426]">
              {config.hard_stop_percent}% 停机：{formatUsd(budget.hardStopUsd)}（{config.hard_stop_grace_hours}h 缓冲）
            </span>
          </div>

          <div className="mt-4 overflow-x-auto">
            <div className="mb-1.5 flex flex-wrap items-center justify-between gap-2 text-xs text-mute">
              <span className="font-medium text-ink">
                {breakdownIsBigQuery ? "当月费用构成（BigQuery 官方实账）" : "当月费用构成（目录价估算参考，未扣赠金）"}
              </span>
              <span>
                {breakdownIsBigQuery
                  ? `基于 ${breakdownTimeLabel} 获取的账单`
                  : `基于 ${breakdownTimeLabel} 获取`}
              </span>
            </div>
            <table className="data-table">
              <thead>
                <tr>
                  <th>费用项</th>
                  <th className="whitespace-nowrap text-right">金额</th>
                  <th>说明</th>
                </tr>
              </thead>
              <tbody>
                {budget.breakdown.map((item) => (
                  <tr key={item.name}>
                    <td className="font-medium">{item.name}</td>
                    <td className="whitespace-nowrap text-right tabular-nums">
                      <span className="font-semibold">{formatUsd(item.amountUsd)}</span>
                      <span className="block text-[11px] font-normal text-mute">
                        基于 {formatBillingTime(item.asOf)}
                      </span>
                    </td>
                    <td className="text-xs text-mute">{item.note}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <CircuitBreakerControls
            circuitState={config.circuit_state}
            vmStatus={gcp.vmStatus}
            vmName={gcp.vmName}
          />
        </Panel>

        <Panel title="免费额度与云用量水位" extra={`项目 ${gcp.projectId}`}>
          <ul className="space-y-3.5">
            {quotas.map((q) => (
              <li key={q.key}>
                <div className="flex flex-wrap items-baseline justify-between gap-x-2 gap-y-0.5 text-sm">
                  <span className="font-medium">{q.label}</span>
                  <span className="shrink-0 font-semibold tabular-nums">
                    {q.usedLabel}
                    <span className="ml-1 text-xs font-normal text-mute">/ {q.limitLabel}</span>
                  </span>
                </div>
                <div className="mt-1.5 h-2 overflow-hidden rounded-full bg-elevated">
                  <div
                    className={`h-full rounded-full ${
                      q.severity === "crit"
                        ? "bg-coral"
                        : q.severity === "warn"
                          ? "bg-[#d39a3a]"
                          : q.percent === null
                            ? "bg-line"
                            : "bg-sage"
                    }`}
                    style={{ width: `${q.percent !== null ? Math.max(2, Math.round(q.percent)) : 0}%` }}
                  />
                </div>
                <p className="mt-1 text-xs text-mute">{q.note}</p>
              </li>
            ))}
          </ul>
          {gcp.errors.length > 0 ? (
            <div className="mt-4 rounded-xl bg-elevated/60 px-3 py-2 text-xs text-mute">
              部分云端接口提示：{gcp.errors.slice(0, 3).join("；")}
            </div>
          ) : null}
        </Panel>
      </div>

      {/* Section 2: Host / Containers / Database */}
      <div className="mt-5 grid gap-5 xl:grid-cols-2">
        <Panel
          title="主机资源与容器状态"
          extra={hb ? `心跳 ${formatTime(hb.recorded_at)} · 存储后端 ${hb.storage_backend}` : "等待主机心跳上报"}
        >
          {hb ? (
            <>
              <div className="grid gap-3 sm:grid-cols-3">
                <MiniMetric
                  label="磁盘已用（50 GB）"
                  value={`${hb.disk_used_percent.toFixed(1)}%`}
                  sub={`${formatBytes(hb.disk_used_bytes)} / ${formatBytes(hb.disk_total_bytes)}`}
                />
                <MiniMetric
                  label="物理内存可用"
                  value={`${hb.mem_available_mb} MB`}
                  sub={`共 ${hb.mem_total_mb} MB · Swap ${hb.swap_used_mb} MB`}
                />
                <MiniMetric
                  label="CPU 负载 / 1h 峰值"
                  value={`${hb.load_1m.toFixed(2)}`}
                  sub={gcp.vmCpuPercent1h !== null ? `GCP CPU ${gcp.vmCpuPercent1h}%` : `5m 负载 ${hb.load_5m.toFixed(2)}`}
                />
              </div>

              <div className="mt-4">
                <p className="mb-2 text-xs font-semibold text-mute">Docker 服务容器</p>
                <div className="flex flex-wrap gap-2">
                  {hb.containers.map((c) => {
                    const ok = c.state === "running" && (!c.health || c.health === "healthy" || c.health === "none" || c.health === "running");
                    return (
                      <Badge key={c.name} tone={ok ? (c.restarts >= 3 ? "amber" : "green") : "red"} dot>
                        {c.name}
                        {c.restarts > 0 ? ` · 重启 ${c.restarts}` : ""}
                      </Badge>
                    );
                  })}
                </div>
              </div>
            </>
          ) : (
            <p className="py-4 text-sm text-mute">尚未收到主机心跳，请在 VM 运行 report-host-metrics.sh 定时任务。</p>
          )}
        </Panel>

        <Panel
          title="PostgreSQL 数据库与存储"
          extra={dbHealth ? `总库体积 ${formatBytes(dbHealth.db.size_bytes)}` : "数据暂不可用"}
        >
          {dbHealth ? (
            <>
              <div className="grid gap-3 sm:grid-cols-3">
                <MiniMetric
                  label="数据库连接数"
                  value={`${dbHealth.db.total_connections} / ${dbHealth.db.max_connections}`}
                  sub={`活跃 ${dbHealth.db.active_connections} · 缓存命中 ${dbHealth.db.cache_hit_ratio}%`}
                />
                <MiniMetric
                  label="对象存储记录"
                  value={`${formatNumber(dbHealth.storage.object_count)} 个`}
                  sub={formatBytes(dbHealth.storage.total_bytes)}
                />
                <MiniMetric
                  label="活跃 Pro / 总用户"
                  value={`${formatNumber(dbHealth.activity.active_pro_users)} / ${formatNumber(dbHealth.activity.total_users)}`}
                  sub={`24h 后台审计 ${formatNumber(dbHealth.activity.audit_events_24h)} 条`}
                />
              </div>

              {dbHealth.db.top_tables.length > 0 ? (
                <div className="mt-4 overflow-x-auto">
                  <table className="data-table">
                    <thead>
                      <tr>
                        <th>主要数据表</th>
                        <th className="text-right">估算行数</th>
                        <th className="text-right">占用体积</th>
                      </tr>
                    </thead>
                    <tbody>
                      {dbHealth.db.top_tables.map((t) => (
                        <tr key={t.table_name}>
                          <td className="font-mono text-xs">{t.table_name}</td>
                          <td className="text-right tabular-nums">{formatNumber(t.approx_rows)}</td>
                          <td className="text-right font-semibold tabular-nums">{formatBytes(t.total_bytes)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : null}
            </>
          ) : (
            <p className="py-4 text-sm text-mute">数据库监控快照不可用，请确认已应用最新数据库迁移。</p>
          )}
        </Panel>
      </div>

      {/* Section 3: Endpoints, Backups, Pub/Sub & Security Anti-Abuse */}
      <div className="mt-5 grid gap-5 xl:grid-cols-2">
        <Panel title="线上端点探活与证书寿命">
          <div className="-mx-4 overflow-x-auto">
            <table className="data-table min-w-[460px]">
              <thead>
                <tr>
                  <th>端点</th>
                  <th className="whitespace-nowrap">状态</th>
                  <th className="whitespace-nowrap text-right">延迟</th>
                  <th className="whitespace-nowrap text-right">证书</th>
                </tr>
              </thead>
              <tbody>
                {probes.map((p) => (
                  <tr key={p.id}>
                    <td className="max-w-[230px]">
                      <p className="font-medium">{p.label}</p>
                      <p className="truncate font-mono text-xs text-mute" title={p.url}>
                        {p.url.replace(/^https?:\/\//, "")}
                      </p>
                    </td>
                    <td className="whitespace-nowrap">
                      <Badge tone={p.ok ? "green" : "red"} dot>
                        {p.ok ? `HTTP ${p.status}` : p.error || "失败"}
                      </Badge>
                    </td>
                    <td className="whitespace-nowrap text-right tabular-nums">{p.latencyMs} ms</td>
                    <td className="whitespace-nowrap text-right tabular-nums">
                      {p.tlsDaysLeft !== null ? `余 ${p.tlsDaysLeft} 天` : "—"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>

        <Panel title="云端备份、订阅队列与防刷水位">
          <div className="grid gap-3 sm:grid-cols-2">
            <MiniMetric
              label="GCS 每日数据库备份"
              value={gcp.backupAgeHours !== null ? `${gcp.backupAgeHours} 小时前` : "待接入 / 无记录"}
              sub={
                gcp.backupLatestBytes !== null
                  ? `最新 ${formatBytes(gcp.backupLatestBytes)} · 共 ${gcp.backupTotalCount ?? 0} 份（${formatBytes(gcp.backupTotalBytes)}）`
                  : gcp.backupBucketName
              }
            />
            <MiniMetric
              label="Google Play RTDN 队列"
              value={gcp.pubsubUndelivered !== null ? `积压 ${gcp.pubsubUndelivered} 条` : "待接入 GCP 指标"}
              sub={
                gcp.pubsubOldestUnackedSec !== null
                  ? `最老等待 ${gcp.pubsubOldestUnackedSec} 秒`
                  : "peelpage-play-rtdn-push"
              }
            />
            <MiniMetric
              label="新增注册防刷（1h / 24h）"
              value={dbHealth ? `${dbHealth.activity.signups_1h} / ${dbHealth.activity.signups_24h}` : "—"}
              sub={dbHealth ? `24h 匿名账号 ${dbHealth.activity.anonymous_signups_24h} 人` : "—"}
            />
            <MiniMetric
              label="24h 内购验单与激励补给"
              value={
                dbHealth
                  ? `生效 ${dbHealth.activity.purchases_active_24h} · 失活 ${dbHealth.activity.purchases_inactive_24h}`
                  : "—"
              }
              sub={
                dbHealth
                  ? `小鱼干产出 ${formatNumber(dbHealth.activity.fish_issued_24h)} · 补给 ${dbHealth.activity.ad_topup_count_24h} 笔（单人最高 ${dbHealth.activity.ad_topup_max_user_24h}）`
                  : "—"
              }
            />
          </div>
        </Panel>
      </div>

      {/* Section 4: All Alert Checks */}
      <Panel title="全量巡检明细" extra={`共 ${checks.length} 项`} className="mt-5">
        <div className="-mx-4 overflow-x-auto">
          <table className="data-table min-w-[680px]">
            <thead>
              <tr>
                <th className="whitespace-nowrap">监控项</th>
                <th className="whitespace-nowrap">状态</th>
                <th className="whitespace-nowrap">当前值</th>
                <th>说明</th>
              </tr>
            </thead>
            <tbody>
              {checks.map((c) => (
                <tr key={c.key}>
                  <td className="whitespace-nowrap font-medium">{c.title}</td>
                  <td className="whitespace-nowrap">
                    <Badge tone={SEVERITY_TONE[c.severity]} dot>
                      {SEVERITY_LABEL[c.severity]}
                    </Badge>
                  </td>
                  <td className="whitespace-nowrap font-mono text-xs tabular-nums">{c.metricValue}</td>
                  <td className="text-xs text-mute">{c.message}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Panel>

      {/* Section 5: Editable Thresholds & Recent Alert Events */}
      <div className="mt-5 grid gap-5 xl:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)]">
        <EntityForm
          mode="page"
          action={saveMonitorConfigAction}
          submitLabel="保存监控与熔断规则"
          successMessage="监控与预算规则已保存"
        >
          <section className="rounded-2xl border border-line bg-surface">
            <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">预算、告警与熔断规则配置</h2>
            <div className="divide-y divide-line">
              <TextRow name="alert_email" label="告警收件邮箱" defaultValue={config.alert_email} type="email" />
              <NumberRow name="monthly_budget_usd" label="月度预算上限" unit="美元 ($)" min={1} max={100000} step={1} defaultValue={config.monthly_budget_usd} />
              <NumberRow name="warn_percent" label="预警比例" unit="%" min={10} max={99} step={1} defaultValue={config.warn_percent} />
              <NumberRow name="crit_percent" label="严重告警比例" unit="%" min={20} max={150} step={1} defaultValue={config.crit_percent} />
              <NumberRow name="hard_stop_percent" label="自动停机熔断比例" unit="% (150=超50%)" min={100} max={500} step={1} defaultValue={config.hard_stop_percent} />
              <NumberRow name="hard_stop_grace_hours" label="未手动解除停机缓冲" unit="小时" min={0} max={168} step={1} defaultValue={config.hard_stop_grace_hours} />
              <ToggleRow name="auto_stop_enabled" label="启用超额自动停机保护" defaultChecked={config.auto_stop_enabled} />
              <NumberRow name="alert_cooldown_minutes" label="同项重复提醒冷却" unit="分钟" min={5} max={10080} step={5} defaultValue={config.alert_cooldown_minutes} />
              <NumberRow name="egress_warn_gb" label="公网出站预警线" unit="GB" min={1} max={199} step={1} defaultValue={config.egress_warn_gb} />
              <NumberRow name="egress_crit_gb" label="公网出站严重线" unit="GB" min={2} max={10000} step={1} defaultValue={config.egress_crit_gb} />
              <NumberRow name="disk_warn_percent" label="磁盘预警线" unit="%" min={30} max={94} step={1} defaultValue={config.disk_warn_percent} />
              <NumberRow name="disk_crit_percent" label="磁盘严重线" unit="%" min={40} max={99} step={1} defaultValue={config.disk_crit_percent} />
              <NumberRow name="db_conn_warn_percent" label="数据库连接预警线" unit="%" min={20} max={94} step={1} defaultValue={config.db_conn_warn_percent} />
              <NumberRow name="db_conn_crit_percent" label="数据库连接严重线" unit="%" min={30} max={99} step={1} defaultValue={config.db_conn_crit_percent} />
              <NumberRow name="backup_max_age_hours" label="备份最大间隔" unit="小时" min={1} max={168} step={1} defaultValue={config.backup_max_age_hours} />
              <NumberRow name="signup_1h_warn" label="每小时注册预警" unit="人" min={1} max={100000} step={1} defaultValue={config.signup_1h_warn} />
              <NumberRow name="signup_1h_crit" label="每小时注册严重" unit="人" min={2} max={500000} step={1} defaultValue={config.signup_1h_crit} />
            </div>
          </section>
        </EntityForm>

        <Panel title="近期告警与熔断记录" extra={`最近 ${recentEvents.length} 条`}>
          {recentEvents.length === 0 ? (
            <p className="py-8 text-center text-sm text-mute">暂无告警或熔断记录</p>
          ) : (
            <ul className="divide-y divide-line">
              {recentEvents.map((ev) => (
                <li key={ev.id} className="py-3 first:pt-0 last:pb-0">
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <Badge
                        tone={
                          ev.severity === "crit"
                            ? "red"
                            : ev.severity === "warn"
                              ? "amber"
                              : ev.severity === "action"
                                ? "purple"
                                : "green"
                        }
                      >
                        {ev.severity === "crit"
                          ? "严重"
                          : ev.severity === "warn"
                            ? "预警"
                            : ev.severity === "action"
                              ? "动作"
                              : "恢复"}
                      </Badge>
                      <span className="text-sm font-semibold">{ev.title}</span>
                    </div>
                    <span className="text-xs text-mute">{formatTime(ev.created_at)}</span>
                  </div>
                  <p className="mt-1 text-xs text-mute">{ev.message}</p>
                </li>
              ))}
            </ul>
          )}
        </Panel>
      </div>
    </Shell>
  );
}

function Panel({
  title,
  extra,
  className = "",
  children,
}: {
  title: string;
  extra?: React.ReactNode;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <section className={`rounded-2xl border border-line bg-surface ${className}`}>
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line px-4 py-3">
        <h2 className="text-sm font-semibold">{title}</h2>
        {extra ? <div className="text-xs text-mute">{extra}</div> : null}
      </div>
      <div className="p-4">{children}</div>
    </section>
  );
}

function MiniMetric({ label, value, sub }: { label: string; value: string; sub?: string }) {
  return (
    <div className="rounded-xl bg-elevated/60 p-3">
      <p className="text-xs text-mute">{label}</p>
      <p className="mt-1 text-base font-semibold tabular-nums">{value}</p>
      {sub ? <p className="mt-0.5 text-xs text-mute">{sub}</p> : null}
    </div>
  );
}

function ToggleRow({ name, label, defaultChecked }: { name: string; label: string; defaultChecked: boolean }) {
  return (
    <label className="flex items-center justify-between gap-4 px-4 py-2.5">
      <span className="text-sm font-medium">{label}</span>
      <input name={name} type="checkbox" defaultChecked={defaultChecked} className="h-4 w-4 accent-lavender" />
    </label>
  );
}

function TextRow({
  name,
  label,
  defaultValue,
  type = "text",
}: {
  name: string;
  label: string;
  defaultValue: string;
  type?: string;
}) {
  return (
    <label className="flex items-center gap-4 px-4 py-2.5">
      <span className="w-36 shrink-0 text-sm font-medium">{label}</span>
      <input name={name} type={type} required defaultValue={defaultValue} className="input-sm flex-1" />
    </label>
  );
}

function NumberRow({
  name,
  label,
  unit,
  min,
  max,
  step,
  defaultValue,
}: {
  name: string;
  label: string;
  unit: string;
  min: number;
  max: number;
  step: number;
  defaultValue: number;
}) {
  return (
    <label className="flex items-center gap-4 px-4 py-2.5">
      <span className="min-w-0 flex-1 text-sm font-medium">{label}</span>
      <span className="flex shrink-0 items-center gap-2">
        <input
          name={name}
          type="number"
          min={min}
          max={max}
          step={step}
          required
          defaultValue={defaultValue}
          className="input-sm !w-24 text-right tabular-nums"
        />
        <span className="w-28 text-xs text-mute">{unit}</span>
      </span>
    </label>
  );
}
