import Link from "next/link";
import { handleAdReportAction, handleUserReportAction } from "@/app/actions";
import { EntityForm } from "@/components/EntityForm";
import { Shell } from "@/components/Shell";
import { Badge, PageHeader } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { listAdReports, listUserReports, normalizeReportStatusFilter } from "@/lib/backend";
import { formatDateTime } from "@/lib/status";
import type { Tone } from "@/lib/status";
import type { ReportStatus } from "@/lib/types";

export const dynamic = "force-dynamic";

const STATUS_TABS: Array<{ key: ReportStatus | "all"; label: string }> = [
  { key: "open", label: "待处理" },
  { key: "resolved", label: "已处理" },
  { key: "dismissed", label: "已忽略" },
  { key: "all", label: "全部" },
];

function reportTone(status: ReportStatus): Tone {
  if (status === "open") return "amber";
  if (status === "resolved") return "green";
  return "gray";
}

function reportStatusLabel(status: ReportStatus): string {
  if (status === "open") return "待处理";
  if (status === "resolved") return "已处理";
  return "已忽略";
}

export default async function ReportsPage({
  searchParams,
}: {
  searchParams: Promise<{ status?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const activeStatus = normalizeReportStatusFilter(params.status);
  const [userReports, adReports] = await Promise.all([
    listUserReports(activeStatus),
    listAdReports(activeStatus),
  ]);

  return (
    <Shell>
      <PageHeader title="举报审核" />

      <div className="mb-5 flex flex-wrap gap-2">
        {STATUS_TABS.map((tab) => {
          const active = tab.key === activeStatus;
          return (
            <Link
              key={tab.key}
              href={tab.key === "open" ? "/reports" : `/reports?status=${tab.key}`}
              className={`rounded-full border px-3.5 py-1.5 text-sm font-medium transition-colors ${
                active
                  ? "border-lavender bg-lavender/15 text-[#5d4f8c]"
                  : "border-line bg-surface text-mute hover:text-ink"
              }`}
            >
              {tab.label}
            </Link>
          );
        })}
      </div>

      <div className="space-y-6">
        <section className="overflow-hidden rounded-2xl border border-line bg-surface">
          <div className="flex items-center justify-between border-b border-line px-4 py-3">
            <h2 className="text-sm font-semibold">好友与昵称举报（{userReports.length}）</h2>
          </div>

          {userReports.length === 0 ? (
            <p className="px-4 py-10 text-center text-sm text-mute">当前筛选下暂无用户举报记录</p>
          ) : (
            <div className="divide-y divide-line">
              {userReports.map((report) => (
                <div key={report.id} className="space-y-3 p-4">
                  <div className="flex flex-wrap items-center gap-2 text-sm">
                    <Badge tone={reportTone(report.status)}>{reportStatusLabel(report.status)}</Badge>
                    <span className="font-medium">原因：{report.reason}</span>
                    <span className="text-xs text-mute">{formatDateTime(report.created_at)}</span>
                  </div>

                  <div className="grid gap-2 text-xs text-mute sm:grid-cols-3">
                    <div>
                      举报人：
                      {report.reporter_code ? (
                        <Link href={`/users?q=${encodeURIComponent(report.reporter_code)}`} className="font-mono text-ink underline">
                          {report.reporter_code}
                        </Link>
                      ) : (
                        <span className="font-mono">{report.reporter_id || "—"}</span>
                      )}
                    </div>
                    <div>
                      被举报用户：
                      {report.reported_code ? (
                        <Link href={`/users?q=${encodeURIComponent(report.reported_code)}`} className="font-mono text-ink underline">
                          {report.reported_code}
                        </Link>
                      ) : (
                        <span className="font-mono">{report.reported_user_id || "—"}</span>
                      )}
                    </div>
                    <div>
                      当前企鹅昵称：<span className="font-medium text-ink">{report.reported_penguin_name || "—"}</span>
                    </div>
                  </div>

                  {report.status === "open" ? (
                    <EntityForm
                      mode="inline"
                      action={handleUserReportAction}
                      submitLabel="提交处理"
                      pendingLabel="提交中…"
                      successMessage="用户举报已处理"
                      hotkey={false}
                      className="grid gap-3 rounded-xl bg-elevated/60 p-3 md:grid-cols-[140px_1fr_auto]"
                    >
                      <input type="hidden" name="report_id" value={report.id} />
                      <select name="status" defaultValue="resolved" className="input-sm">
                        <option value="resolved">标记已处理</option>
                        <option value="dismissed">忽略举报</option>
                      </select>
                      <div className="space-y-2">
                        <input
                          name="note"
                          required
                          minLength={2}
                          placeholder="处理备注（至少 2 个字，写入审计日志）"
                          className="input-sm w-full"
                        />
                        <label className="inline-flex items-center gap-2 text-xs text-ink">
                          <input type="checkbox" name="reset_penguin_name" className="h-3.5 w-3.5 accent-lavender" />
                          <span>同时将被举报用户的企鹅昵称重置为 Pip</span>
                        </label>
                      </div>
                    </EntityForm>
                  ) : (
                    <p className="text-xs text-mute">
                      处理人：{report.handled_by || "—"} · 时间：{report.handled_at ? formatDateTime(report.handled_at) : "—"} · 备注：
                      {report.resolution_note || "—"}
                    </p>
                  )}
                </div>
              ))}
            </div>
          )}
        </section>

        <section className="overflow-hidden rounded-2xl border border-line bg-surface">
          <div className="flex items-center justify-between border-b border-line px-4 py-3">
            <h2 className="text-sm font-semibold">不当广告举报（{adReports.length}）</h2>
          </div>

          {adReports.length === 0 ? (
            <p className="px-4 py-10 text-center text-sm text-mute">当前筛选下暂无广告举报记录</p>
          ) : (
            <div className="divide-y divide-line">
              {adReports.map((report) => (
                <div key={report.id} className="space-y-3 p-4">
                  <div className="flex flex-wrap items-center gap-2 text-sm">
                    <Badge tone={reportTone(report.status)}>{reportStatusLabel(report.status)}</Badge>
                    <Badge tone="purple">{report.platform.toUpperCase()}</Badge>
                    <span className="font-medium">
                      {report.network_name || "未知广告源"} / {report.ad_format || "未知广告位"}
                    </span>
                    <span className="text-xs text-mute">{formatDateTime(report.created_at)}</span>
                  </div>

                  <div className="grid gap-2 text-xs text-mute sm:grid-cols-3">
                    <div>
                      广告位 ID：<span className="font-mono text-ink">{report.placement_id || "—"}</span>
                    </div>
                    <div>
                      客户端版本：<span className="font-mono text-ink">{report.app_version || "—"}</span>
                    </div>
                    <div>
                      举报人：
                      {report.reporter_code ? (
                        <Link href={`/users?q=${encodeURIComponent(report.reporter_code)}`} className="font-mono text-ink underline">
                          {report.reporter_code}
                        </Link>
                      ) : (
                        <span className="font-mono">{report.reporter_id || "—"}</span>
                      )}
                    </div>
                  </div>

                  {report.details ? (
                    <p className="rounded-lg bg-elevated px-3 py-2 text-sm text-ink">{report.details}</p>
                  ) : null}

                  {report.status === "open" ? (
                    <EntityForm
                      mode="inline"
                      action={handleAdReportAction}
                      submitLabel="提交处理"
                      pendingLabel="提交中…"
                      successMessage="广告举报已处理"
                      hotkey={false}
                      className="grid gap-3 rounded-xl bg-elevated/60 p-3 md:grid-cols-[140px_1fr_auto]"
                    >
                      <input type="hidden" name="report_id" value={report.id} />
                      <select name="status" defaultValue="resolved" className="input-sm">
                        <option value="resolved">标记已处理</option>
                        <option value="dismissed">忽略举报</option>
                      </select>
                      <input
                        name="note"
                        required
                        minLength={2}
                        placeholder="处理备注（如已在 TopOn/AdMob 屏蔽该广告主）"
                        className="input-sm w-full"
                      />
                    </EntityForm>
                  ) : (
                    <p className="text-xs text-mute">
                      处理人：{report.handled_by || "—"} · 时间：{report.handled_at ? formatDateTime(report.handled_at) : "—"} · 备注：
                      {report.resolution_note || "—"}
                    </p>
                  )}
                </div>
              ))}
            </div>
          )}
        </section>
      </div>
    </Shell>
  );
}
