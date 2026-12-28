import Link from "next/link";
import { Shell } from "@/components/Shell";
import { Badge, PageHeader, StatCard } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import {
  listAnnouncements,
  listEvents,
  listPacks,
  listShopItems,
  listTemplates,
  loadAchievements,
  loadAnalyticsOverview,
  loadQuests,
} from "@/lib/backend";
import { formatBillingTime, formatUsd, loadMonitorDashboardData } from "@/lib/monitor";
import type { MonitorDashboardData } from "@/lib/monitor-types";
import { isSaleActive, relativeTime, startsWithin, windowStatus } from "@/lib/status";
import { countFilledLocales, displayTitle, formatNumber, LOCALES, type AnalyticsOverview } from "@/lib/types";

export const dynamic = "force-dynamic";

type Entry = { key: string; label: string; meta: string; href: string; tag: string };

export default async function OverviewPage() {
  await requireAdminSession();
  const now = Date.now();
  const [events, announcements, items, packs, quests, achievements, templates, analytics, monitor] = await Promise.all([
    listEvents(),
    listAnnouncements(),
    listShopItems(),
    listPacks(),
    loadQuests(),
    loadAchievements(),
    listTemplates(),
    loadAnalyticsOverview().catch((): AnalyticsOverview | null => null),
    loadMonitorDashboardData().catch((): MonitorDashboardData | null => null),
  ]);

  const live: Entry[] = [
    ...events
      .filter((e) => windowStatus(e.is_active, e.available_from, e.available_until, now) === "live")
      .map((e) => ({
        key: `ev-${e.id}`,
        label: displayTitle(e.title_i18n, e.id),
        meta: `${relativeTime(e.available_until, now)}结束`,
        href: `/events?edit=${encodeURIComponent(e.id)}`,
        tag: "活动",
      })),
    ...announcements
      .filter((a) => windowStatus(a.is_active, a.starts_at, a.ends_at, now) === "live")
      .map((a) => ({
        key: `an-${a.id}`,
        label: displayTitle(a.title_i18n, "公告"),
        meta: a.ends_at ? `${relativeTime(a.ends_at, now)}结束` : "长期",
        href: `/announcements?edit=${encodeURIComponent(a.id)}`,
        tag: "公告",
      })),
    ...items
      .filter((i) => i.is_available && isSaleActive(i, now))
      .map((i) => ({
        key: `it-${i.id}`,
        label: displayTitle(i.title_i18n, i.id),
        meta: `促销价 ${formatNumber(i.sale_price_fish ?? 0)}${i.sale_until ? ` · ${relativeTime(i.sale_until, now)}结束` : ""}`,
        href: `/items?edit=${encodeURIComponent(i.id)}`,
        tag: "促销",
      })),
  ];

  const upcoming: Entry[] = [
    ...events
      .filter((e) => e.is_active && startsWithin(e.available_from, now, 7))
      .map((e) => ({
        key: `ev-${e.id}`,
        label: displayTitle(e.title_i18n, e.id),
        meta: `${relativeTime(e.available_from, now)}开始`,
        href: `/events?edit=${encodeURIComponent(e.id)}`,
        tag: "活动",
      })),
    ...announcements
      .filter((a) => a.is_active && startsWithin(a.starts_at, now, 7))
      .map((a) => ({
        key: `an-${a.id}`,
        label: displayTitle(a.title_i18n, "公告"),
        meta: `${relativeTime(a.starts_at, now)}开始`,
        href: `/announcements?edit=${encodeURIComponent(a.id)}`,
        tag: "公告",
      })),
    ...packs
      .filter((p) => p.status === "published" && startsWithin(p.available_from, now, 7))
      .map((p) => ({
        key: `pk-${p.id}`,
        label: displayTitle(p.title_i18n, p.slug),
        meta: `${relativeTime(p.available_from, now)}上架`,
        href: `/packs?edit=${encodeURIComponent(p.id)}`,
        tag: "贴纸包",
      })),
  ];

  const incomplete = (list: Array<{ title_i18n: Record<string, string> }>) =>
    list.filter((x) => countFilledLocales(x.title_i18n) < LOCALES.length).length;
  const todos = [
    { label: "贴纸包多语言未补全", count: incomplete(packs), href: "/packs" },
    { label: "商品多语言未补全", count: incomplete(items), href: "/items" },
    { label: "任务与成就多语言未补全", count: incomplete([...quests, ...achievements]), href: "/quests" },
    { label: "活动多语言未补全", count: incomplete(events), href: "/events" },
    { label: "公告多语言未补全", count: incomplete(announcements), href: "/announcements" },
    { label: "模板多语言未补全", count: incomplete(templates), href: "/templates" },
    {
      label: "促销已过期但仍保留促销价",
      count: items.filter((i) => i.sale_price_fish !== null && !isSaleActive(i, now)).length,
      href: "/items?status=on",
    },
  ].filter((t) => t.count > 0);

  const proRate = analytics && analytics.totalUsers > 0 ? Math.round((analytics.proUsers / analytics.totalUsers) * 100) : 0;
  const monitorCrit = monitor ? monitor.checks.filter((c) => c.severity === "crit").length : 0;
  const monitorWarn = monitor ? monitor.checks.filter((c) => c.severity === "warn").length : 0;

  return (
    <Shell>
      <PageHeader
        title="运营概览"
        actions={
          <>
            <Link href="/monitor" className="btn btn-secondary">
              运维监控
            </Link>
            <Link href="/events?new=1" className="btn btn-secondary">
              新建活动
            </Link>
            <Link href="/announcements?new=1" className="btn btn-primary">
              发布公告
            </Link>
          </>
        }
      />

      {monitor ? (
        <Link
          href="/monitor"
          className={`mb-4 flex flex-wrap items-center justify-between gap-2 rounded-2xl border px-4 py-3 text-sm transition-colors ${
            monitorCrit > 0 || monitor.config.circuit_state === "countdown" || monitor.config.circuit_state === "stopped"
              ? "border-[#c95240]/60 bg-[#f7e0dc]/50 text-[#7c2317]"
              : monitorWarn > 0
                ? "border-[#d39a3a]/60 bg-[#f8ead2]/50 text-[#7a4e10]"
                : "border-line bg-surface text-ink hover:border-lavender/60"
          }`}
        >
          <span className="flex flex-wrap items-center gap-2 font-medium">
            <Badge tone={monitorCrit > 0 ? "red" : monitorWarn > 0 ? "amber" : "green"} dot>
              {monitorCrit > 0 ? `严重 ${monitorCrit}` : monitorWarn > 0 ? `预警 ${monitorWarn}` : "运维正常"}
            </Badge>
            <span>
              本月云费用 {formatUsd(monitor.budget.effectiveCostUsd)} / {formatUsd(monitor.budget.budgetUsd)}（{monitor.budget.usedPercent}%）
              <span className="ml-2 text-xs font-normal text-mute">
                {monitor.budget.billingBasisLabel} · 基于 {formatBillingTime(monitor.budget.billingAsOf)} 获取的账单
              </span>
            </span>
          </span>
          <span className="text-xs text-mute">查看费用、用量与熔断详情 ›</span>
        </Link>
      ) : null}

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        <StatCard
          label="注册用户"
          value={analytics ? formatNumber(analytics.totalUsers) : "—"}
          sub={analytics ? `Pro ${formatNumber(analytics.proUsers)}（${proRate}%）` : "数据暂不可用"}
          href="/analytics"
        />
        <StatCard label="流通小鱼干" value={analytics ? formatNumber(analytics.totalFishCirculation) : "—"} href="/analytics" />
        <StatCard
          label="贴纸包与道具获取"
          value={analytics ? formatNumber(analytics.totalPackPurchases + analytics.totalItemPurchases) : "—"}
          href="/analytics"
        />
        <StatCard label="近 7 天行为事件" value={analytics ? formatNumber(analytics.totalEvents7d) : "—"} href="/analytics" />
      </div>

      <div className="mt-6 grid gap-5 lg:grid-cols-2">
        <EntryList title="正在生效" count={live.length} entries={live} empty="当前没有进行中的活动、公告或促销" />
        <EntryList title="7 天内开始" count={upcoming.length} entries={upcoming} empty="7 天内没有排期" />
      </div>

      <section className="mt-5 rounded-2xl border border-line bg-surface">
        <h2 className="flex items-center gap-2 border-b border-line px-4 py-3 text-sm font-semibold">
          待处理
          {todos.length ? <Badge tone="red">{todos.length}</Badge> : null}
        </h2>
        {todos.length === 0 ? (
          <p className="px-4 py-6 text-sm text-mute">暂无待处理事项</p>
        ) : (
          <ul className="divide-y divide-line">
            {todos.map((t) => (
              <li key={t.label}>
                <Link href={t.href} className="flex items-center justify-between gap-3 px-4 py-3 text-sm hover:bg-elevated/40">
                  <span>{t.label}</span>
                  <span className="flex items-center gap-2 font-semibold tabular-nums text-[#9b3426]">
                    {t.count}
                    <span className="text-faint">›</span>
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        )}
      </section>
    </Shell>
  );
}

function EntryList({ title, count, entries, empty }: { title: string; count: number; entries: Entry[]; empty: string }) {
  return (
    <section className="rounded-2xl border border-line bg-surface">
      <h2 className="flex items-center gap-2 border-b border-line px-4 py-3 text-sm font-semibold">
        {title}
        <span className="rounded-full bg-elevated px-1.5 text-xs text-mute">{count}</span>
      </h2>
      {entries.length === 0 ? (
        <p className="px-4 py-6 text-sm text-mute">{empty}</p>
      ) : (
        <ul className="divide-y divide-line">
          {entries.map((e) => (
            <li key={e.key}>
              <Link href={e.href} className="flex items-center gap-3 px-4 py-3 hover:bg-elevated/40">
                <Badge tone={e.tag === "促销" ? "red" : e.tag === "公告" ? "purple" : e.tag === "贴纸包" ? "amber" : "green"}>
                  {e.tag}
                </Badge>
                <span className="min-w-0 flex-1 truncate text-sm font-medium">{e.label}</span>
                <span className="shrink-0 text-xs text-mute">{e.meta}</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
