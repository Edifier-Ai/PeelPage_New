import { Suspense } from "react";
import Link from "next/link";
import { Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { listAuditLogs } from "@/lib/backend";
import { AUDIT_ACTION_LABELS, auditActionLabel, formatNumber } from "@/lib/types";

export const dynamic = "force-dynamic";

function formatAuditTimestamp(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return `${date.toISOString().replace("T", " ").slice(0, 19)} UTC`;
}

function summarizePayload(payload: Record<string, unknown> | undefined): string {
  if (!payload) return "";
  const entries = Object.entries(payload).filter(([key, value]) => {
    if (key === "note") return false;
    return value !== undefined && value !== null && value !== "";
  });
  if (entries.length === 0) return "";
  return JSON.stringify(Object.fromEntries(entries));
}

export default async function AuditPage({
  searchParams,
}: {
  searchParams: Promise<{ action?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const rawAction = (params.action || "").trim();
  const activeAction = Object.hasOwn(AUDIT_ACTION_LABELS, rawAction) ? rawAction : "";
  const actionKeys = Object.keys(AUDIT_ACTION_LABELS);

  return (
    <Shell>
      <div className="flex flex-wrap items-baseline justify-between gap-3">
        <div>
          <h1 className="text-3xl font-semibold">审计日志</h1>
          <p className="mt-1 text-sm text-mute">
            记录所有运营后台数据变更、封面上传与用户资产调账操作，最多显示最近 150 条
          </p>
        </div>
      </div>

      <div className="mt-4 flex flex-wrap gap-1.5">
        <Link
          href="/audit"
          className={`inline-flex h-8 items-center rounded-full border px-3 text-xs font-semibold ${
            !activeAction ? "border-ink bg-elevated text-ink" : "border-line bg-surface text-mute hover:bg-elevated"
          }`}
        >
          全部操作
        </Link>
        {actionKeys.map((actionKey) => (
          <Link
            key={actionKey}
            href={`/audit?action=${encodeURIComponent(actionKey)}`}
            className={`inline-flex h-8 items-center rounded-full border px-3 text-xs font-semibold ${
              activeAction === actionKey
                ? "border-ink bg-elevated text-ink"
                : "border-line bg-surface text-mute hover:bg-elevated"
            }`}
          >
            {AUDIT_ACTION_LABELS[actionKey]}
          </Link>
        ))}
      </div>

      <Suspense key={activeAction} fallback={<p role="status" className="mt-5 text-sm text-mute">正在读取审计记录…</p>}>
        <AuditRows activeAction={activeAction} />
      </Suspense>
    </Shell>
  );
}

async function AuditRows({ activeAction }: { activeAction: string }) {
  const logs = await listAuditLogs({ limit: 150, actionType: activeAction || undefined });
  return (
    <section className="mt-5 rounded-card border border-line bg-surface p-4">
      <p className="mb-2 text-xs text-mute">共显示 {formatNumber(logs.length)} 条记录</p>
      {logs.length === 0 ? (
        <p className="py-6 text-center text-sm text-mute">暂无符合条件的审计日志记录。</p>
      ) : (
        <ul className="divide-y divide-line text-sm">
          {logs.map((row) => {
            const detailJson = summarizePayload(row.payload);
            return (
              <li key={row.id} className="py-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="inline-flex items-center rounded-full bg-lavender/15 px-2.5 py-0.5 text-xs font-semibold text-ink">
                      {auditActionLabel(row.action_type)}
                    </span>
                    <span className="font-mono text-xs text-mute">{row.action_type}</span>
                    {row.target_user_id ? (
                      <Link
                        href={`/users?q=${encodeURIComponent(row.target_user_id)}`}
                        className="rounded-full border border-line bg-elevated px-2.5 py-0.5 font-mono text-xs text-ink hover:underline"
                      >
                        用户 {row.target_user_id}
                      </Link>
                    ) : (
                      <span className="rounded-full bg-elevated/70 px-2.5 py-0.5 text-xs text-mute">
                        全局配置
                      </span>
                    )}
                  </div>
                  <div className="flex flex-wrap items-center gap-3 text-xs text-mute">
                    <span>{row.admin_email}</span>
                    <span className="font-mono text-faint">{formatAuditTimestamp(row.created_at)}</span>
                  </div>
                </div>
                {row.note ? <p className="mt-1.5 text-sm text-ink">{row.note}</p> : null}
                {detailJson ? (
                  <p className="mt-1 break-all font-mono text-xs text-faint">{detailJson}</p>
                ) : null}
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
