import { Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { loadAnalyticsOverview } from "@/lib/backend";
import { formatNumber, reasonLabel, SHOP_ITEM_KIND_LABELS } from "@/lib/types";

export const dynamic = "force-dynamic";

export default async function AnalyticsPage() {
  await requireAdminSession();
  const data = await loadAnalyticsOverview();
  const proRate = data.totalUsers > 0 ? Math.round((data.proUsers / data.totalUsers) * 100) : 0;

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">数据概览</h1>

      <div className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
        <KpiCard
          label="注册用户"
          value={formatNumber(data.totalUsers)}
          metric={`Pro ${formatNumber(data.proUsers)} (${proRate}%)`}
        />
        <KpiCard label="流通小鱼干总量" value={formatNumber(data.totalFishCirculation)} />
        <KpiCard
          label="贴纸包与道具获取"
          value={formatNumber(data.totalPackPurchases + data.totalItemPurchases)}
          metric={`包 ${formatNumber(data.totalPackPurchases)} · 道具 ${formatNumber(data.totalItemPurchases)}`}
        />
        <KpiCard
          label="扭蛋抽取次数"
          value={formatNumber(data.gachaStats.pullCount)}
          metric={`净消耗 ${formatNumber(data.gachaStats.netFishSpent)} 小鱼干`}
        />
        <KpiCard label="近 7 天行为事件" value={formatNumber(data.totalEvents7d)} />
      </div>

      <div className="mt-6 grid gap-6 lg:grid-cols-2">
        <section className="rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">小鱼干产出与消耗分布</h2>
          {data.ledgerByReason.length === 0 ? (
            <p className="mt-2 text-sm text-mute">暂无流水数据</p>
          ) : (
            <ul className="mt-3 space-y-2 text-sm">
              {data.ledgerByReason.map((row) => (
                <li key={row.reason_type} className="flex items-center justify-between gap-2 border-b border-line py-2">
                  <span>
                    <span className="font-medium">{reasonLabel(row.reason_type)}</span>
                    <span className="ml-2 text-xs text-mute">({formatNumber(row.tx_count)} 笔)</span>
                  </span>
                  <span className="font-semibold">
                    {row.total_delta > 0
                      ? `+${formatNumber(row.total_delta)}`
                      : formatNumber(row.total_delta)}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <section className="rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">近 7 天行为事件分布</h2>
          {data.eventCounts.length === 0 ? (
            <p className="mt-2 text-sm text-mute">暂无埋点数据</p>
          ) : (
            <ul className="mt-3 space-y-2 text-sm">
              {data.eventCounts.map((row) => (
                <li key={row.event_name} className="flex items-center justify-between border-b border-line py-2">
                  <span className="font-mono text-xs">{row.event_name}</span>
                  <span className="font-semibold">{formatNumber(row.count)}</span>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>

      <section className="mt-6 rounded-card border border-line bg-surface p-4">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="text-lg font-semibold">神秘扭蛋经济汇总</h2>
          <span className="text-xs text-mute">
            已发放奖品 {formatNumber(data.gachaStats.totalPrizesIssued)} 件
          </span>
        </div>
        <div className="mt-3 grid gap-3 sm:grid-cols-4">
          <div className="rounded-2xl bg-elevated/60 p-3">
            <p className="text-xs text-mute">总抽取次数</p>
            <p className="mt-1 text-lg font-semibold">{formatNumber(data.gachaStats.pullCount)} 次</p>
          </div>
          <div className="rounded-2xl bg-elevated/60 p-3">
            <p className="text-xs text-mute">抽取总消耗</p>
            <p className="mt-1 text-lg font-semibold">{formatNumber(data.gachaStats.grossFishSpent)} 小鱼干</p>
          </div>
          <div className="rounded-2xl bg-elevated/60 p-3">
            <p className="text-xs text-mute">重复返还（{formatNumber(data.gachaStats.refundCount)} 次）</p>
            <p className="mt-1 text-lg font-semibold">+{formatNumber(data.gachaStats.refundFish)} 小鱼干</p>
          </div>
          <div className="rounded-2xl bg-elevated/60 p-3">
            <p className="text-xs text-mute">扭蛋净消耗</p>
            <p className="mt-1 text-lg font-semibold">{formatNumber(data.gachaStats.netFishSpent)} 小鱼干</p>
          </div>
        </div>
      </section>

      <div className="mt-6 grid gap-6 lg:grid-cols-2">
        <section className="rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">贴纸包销量排行</h2>
          {data.packSales.length === 0 ? (
            <p className="mt-2 text-sm text-mute">暂无贴纸包销量数据</p>
          ) : (
            <ul className="mt-3 space-y-2 text-sm">
              {data.packSales.map((row) => (
                <li key={row.pack_id} className="flex items-center justify-between gap-2 border-b border-line py-2">
                  <span>{row.title}</span>
                  <span className="text-mute">
                    {formatNumber(row.count)} 次 · {formatNumber(row.total_fish)} 小鱼干
                  </span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <section className="rounded-card border border-line bg-surface p-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-lg font-semibold">市集道具与扭蛋奖品销量</h2>
            <span className="text-xs text-mute">
              市集直购消耗 {formatNumber(data.totalItemFishSpent)} 小鱼干
            </span>
          </div>
          {data.itemSales.length === 0 ? (
            <p className="mt-2 text-sm text-mute">暂无市集道具与扭蛋持有数据</p>
          ) : (
            <ul className="mt-3 space-y-2 text-sm">
              {data.itemSales.map((row) => (
                <li key={row.item_id} className="flex items-center justify-between gap-2 border-b border-line py-2">
                  <div className="min-w-0">
                    <span className="font-medium">{row.title}</span>
                    <span className="ml-1.5 text-xs text-mute">
                      ({SHOP_ITEM_KIND_LABELS[row.kind] || row.kind})
                    </span>
                    {row.is_gacha_prize ? (
                      <span className="ml-1.5 inline-flex items-center rounded-full bg-coral/20 px-2 py-0.5 text-[11px] font-semibold text-ink">
                        扭蛋专属
                      </span>
                    ) : null}
                  </div>
                  <span className="shrink-0 text-right text-xs text-mute">
                    {row.purchase_count > 0
                      ? `直购 ${formatNumber(row.purchase_count)} 次 (${formatNumber(row.total_fish)} 小鱼干) · `
                      : ""}
                    持有 {formatNumber(row.owned_users)} 人 / {formatNumber(row.total_quantity)} 件
                  </span>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>
    </Shell>
  );
}

function KpiCard({ label, value, metric }: { label: string; value: string; metric?: string }) {
  return (
    <div className="rounded-card border border-line bg-surface p-4">
      <p className="text-xs text-mute">{label}</p>
      <p className="mt-1 text-2xl font-semibold">{value}</p>
      {metric ? <p className="mt-1 text-xs font-medium text-mute">{metric}</p> : null}
    </div>
  );
}
