import { Shell } from "@/components/Shell";
import { loadAnalyticsOverview } from "@/lib/backend";

export default async function AnalyticsPage() {
  const data = await loadAnalyticsOverview();
  const proRate = data.totalUsers > 0 ? Math.round((data.proUsers / data.totalUsers) * 100) : 0;

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">隐私安全数据概览</h1>
      <p className="mt-1 text-sm text-mute">仅统计匿名行为事件与经济流水汇总，绝不采集或展示任何日记正文、照片与心情。</p>

      <div className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <KpiCard label="注册用户" value={String(data.totalUsers)} sub={`Pro ${data.proUsers} (${proRate}%)`} />
        <KpiCard label="流通小鱼干总量" value={String(data.totalFishCirculation)} sub="全服当前余额合计" />
        <KpiCard label="贴纸包获取次数" value={String(data.totalPackPurchases)} sub="含免费领取与鱼干购买" />
        <KpiCard label="近 7 天行为埋点" value={String(data.totalEvents7d)} sub="analytics_events" />
      </div>

      <div className="mt-6 grid gap-6 lg:grid-cols-2">
        <section className="rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">近 7 天行为事件分布</h2>
          {data.eventCounts.length === 0 ? (
            <p className="mt-2 text-sm text-mute">暂无埋点数据</p>
          ) : (
            <ul className="mt-3 space-y-2 text-sm">
              {data.eventCounts.map((row) => (
                <li key={row.event_name} className="flex items-center justify-between border-b border-line py-2">
                  <span className="font-mono text-xs">{row.event_name}</span>
                  <span className="font-semibold">{row.count}</span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <section className="rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">小鱼干产出与消耗分布</h2>
          {data.ledgerByReason.length === 0 ? (
            <p className="mt-2 text-sm text-mute">暂无流水数据</p>
          ) : (
            <ul className="mt-3 space-y-2 text-sm">
              {data.ledgerByReason.map((row) => (
                <li key={row.reason_type} className="flex items-center justify-between border-b border-line py-2">
                  <span>
                    <span className="font-mono text-xs">{row.reason_type}</span>
                    <span className="ml-2 text-xs text-mute">({row.tx_count} 笔)</span>
                  </span>
                  <span className="font-semibold">
                    {row.total_delta > 0 ? `+${row.total_delta}` : row.total_delta}
                  </span>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>

      <section className="mt-6 rounded-card border border-line bg-surface p-4">
        <h2 className="text-lg font-semibold">贴纸包销量排行</h2>
        {data.packSales.length === 0 ? (
          <p className="mt-2 text-sm text-mute">暂无贴纸包销量数据</p>
        ) : (
          <ul className="mt-3 space-y-2 text-sm">
            {data.packSales.map((row) => (
              <li key={row.pack_id} className="flex items-center justify-between border-b border-line py-2">
                <span>{row.title}</span>
                <span className="text-mute">
                  {row.count} 次 · {row.total_fish} 鱼干
                </span>
              </li>
            ))}
          </ul>
        )}
      </section>
    </Shell>
  );
}

function KpiCard({ label, value, sub }: { label: string; value: string; sub: string }) {
  return (
    <div className="rounded-card border border-line bg-surface p-4">
      <p className="text-xs text-mute">{label}</p>
      <p className="mt-1 text-2xl font-semibold">{value}</p>
      <p className="mt-1 text-xs text-mute">{sub}</p>
    </div>
  );
}
