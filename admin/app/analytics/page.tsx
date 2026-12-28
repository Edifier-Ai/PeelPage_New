import { Shell } from "@/components/Shell";
import { Badge, PageHeader, StatCard } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { loadAnalyticsOverview } from "@/lib/backend";
import { formatNumber, reasonLabel, SHOP_ITEM_KIND_LABELS } from "@/lib/types";

export const dynamic = "force-dynamic";

export default async function AnalyticsPage() {
  await requireAdminSession();
  const data = await loadAnalyticsOverview();
  const proRate = data.totalUsers > 0 ? Math.round((data.proUsers / data.totalUsers) * 100) : 0;
  const maxLedger = Math.max(1, ...data.ledgerByReason.map((r) => Math.abs(r.total_delta)));
  const maxEvents = Math.max(1, ...data.eventCounts.map((r) => r.count));
  const maxPack = Math.max(1, ...data.packSales.map((r) => r.count));

  return (
    <Shell>
      <PageHeader title="数据分析" />

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
        <StatCard label="注册用户" value={formatNumber(data.totalUsers)} sub={`Pro ${formatNumber(data.proUsers)}（${proRate}%）`} />
        <StatCard label="流通小鱼干" value={formatNumber(data.totalFishCirculation)} />
        <StatCard
          label="贴纸包与道具获取"
          value={formatNumber(data.totalPackPurchases + data.totalItemPurchases)}
          sub={`贴纸包 ${formatNumber(data.totalPackPurchases)} · 道具 ${formatNumber(data.totalItemPurchases)}`}
        />
        <StatCard
          label="扭蛋抽取"
          value={formatNumber(data.gachaStats.pullCount)}
          sub={`净消耗 ${formatNumber(data.gachaStats.netFishSpent)} 小鱼干`}
        />
        <StatCard label="近 7 天行为事件" value={formatNumber(data.totalEvents7d)} />
      </div>

      <div className="mt-5 grid gap-5 lg:grid-cols-2">
        <Panel title="小鱼干产出与消耗">
          {data.ledgerByReason.length === 0 ? (
            <Empty>暂无流水数据</Empty>
          ) : (
            <ul className="space-y-2.5">
              {data.ledgerByReason.map((row) => (
                <BarRow
                  key={row.reason_type}
                  label={reasonLabel(row.reason_type)}
                  sub={`${formatNumber(row.tx_count)} 笔`}
                  value={row.total_delta > 0 ? `+${formatNumber(row.total_delta)}` : formatNumber(row.total_delta)}
                  ratio={Math.abs(row.total_delta) / maxLedger}
                  color={row.total_delta >= 0 ? "bg-sage" : "bg-coral"}
                />
              ))}
            </ul>
          )}
        </Panel>

        <Panel title="近 7 天行为事件" extra="主埋点在 Firebase / Adjust">
          {data.eventCounts.length === 0 ? (
            <Empty>客户端行为、广告 ILRD 与内购转化直接上报至 Firebase Analytics（GA4）与 Adjust，此处仅展示历史入库事件</Empty>
          ) : (
            <ul className="space-y-2.5">
              {data.eventCounts.map((row) => (
                <BarRow
                  key={row.event_name}
                  label={row.event_name}
                  mono
                  value={formatNumber(row.count)}
                  ratio={row.count / maxEvents}
                  color="bg-lavender"
                />
              ))}
            </ul>
          )}
        </Panel>
      </div>

      <Panel title="扭蛋经济" className="mt-5" extra={`已发放奖品 ${formatNumber(data.gachaStats.totalPrizesIssued)} 件`}>
        <div className="grid gap-3 sm:grid-cols-4">
          <MiniStat label="总抽取次数" value={`${formatNumber(data.gachaStats.pullCount)} 次`} />
          <MiniStat label="抽取总消耗" value={`${formatNumber(data.gachaStats.grossFishSpent)} 小鱼干`} />
          <MiniStat
            label={`重复返还（${formatNumber(data.gachaStats.refundCount)} 次）`}
            value={`+${formatNumber(data.gachaStats.refundFish)} 小鱼干`}
          />
          <MiniStat label="净消耗" value={`${formatNumber(data.gachaStats.netFishSpent)} 小鱼干`} />
        </div>
      </Panel>

      <div className="mt-5 grid gap-5 lg:grid-cols-2">
        <Panel title="贴纸包销量排行">
          {data.packSales.length === 0 ? (
            <Empty>暂无贴纸包销量数据</Empty>
          ) : (
            <ul className="space-y-2.5">
              {data.packSales.map((row) => (
                <BarRow
                  key={row.pack_id}
                  label={row.title}
                  sub={`${formatNumber(row.total_fish)} 小鱼干`}
                  value={`${formatNumber(row.count)} 次`}
                  ratio={row.count / maxPack}
                  color="bg-[#d9b48b]"
                />
              ))}
            </ul>
          )}
        </Panel>

        <Panel title="市集道具与扭蛋奖品" extra={`直购消耗 ${formatNumber(data.totalItemFishSpent)} 小鱼干`}>
          {data.itemSales.length === 0 ? (
            <Empty>暂无市集道具与扭蛋持有数据</Empty>
          ) : (
            <div className="-mx-4 overflow-x-auto">
              <table className="data-table min-w-[480px]">
                <thead>
                  <tr>
                    <th>道具</th>
                    <th className="text-right">直购</th>
                    <th className="text-right">持有人数</th>
                    <th className="text-right">持有件数</th>
                  </tr>
                </thead>
                <tbody>
                  {data.itemSales.map((row) => (
                    <tr key={row.item_id}>
                      <td>
                        <span className="flex items-center gap-1.5 font-medium">
                          {row.title}
                          {row.is_gacha_prize ? <Badge tone="purple">扭蛋</Badge> : null}
                        </span>
                        <span className="text-xs text-mute">{SHOP_ITEM_KIND_LABELS[row.kind] || row.kind}</span>
                      </td>
                      <td className="text-right tabular-nums">
                        {row.purchase_count > 0 ? formatNumber(row.purchase_count) : "—"}
                      </td>
                      <td className="text-right tabular-nums">{formatNumber(row.owned_users)}</td>
                      <td className="text-right tabular-nums">{formatNumber(row.total_quantity)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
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
  extra?: string;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <section className={`rounded-2xl border border-line bg-surface ${className}`}>
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line px-4 py-3">
        <h2 className="text-sm font-semibold">{title}</h2>
        {extra ? <span className="text-xs text-mute">{extra}</span> : null}
      </div>
      <div className="p-4">{children}</div>
    </section>
  );
}

function BarRow({
  label,
  sub,
  value,
  ratio,
  color,
  mono = false,
}: {
  label: string;
  sub?: string;
  value: string;
  ratio: number;
  color: string;
  mono?: boolean;
}) {
  return (
    <li>
      <div className="flex items-baseline justify-between gap-3 text-sm">
        <span className={`min-w-0 truncate ${mono ? "font-mono text-xs" : "font-medium"}`}>
          {label}
          {sub ? <span className="ml-1.5 text-xs font-normal text-mute">{sub}</span> : null}
        </span>
        <span className="shrink-0 font-semibold tabular-nums">{value}</span>
      </div>
      <div className="mt-1 h-1.5 overflow-hidden rounded-full bg-elevated">
        <div className={`h-full rounded-full ${color}`} style={{ width: `${Math.max(2, Math.round(ratio * 100))}%` }} />
      </div>
    </li>
  );
}

function MiniStat({ label, value }: { label: string; value: string }) {
  return (
    <div className="rounded-xl bg-elevated/60 p-3">
      <p className="text-xs text-mute">{label}</p>
      <p className="mt-1 text-base font-semibold tabular-nums">{value}</p>
    </div>
  );
}

function Empty({ children }: { children: React.ReactNode }) {
  return <p className="py-4 text-center text-sm text-mute">{children}</p>;
}
