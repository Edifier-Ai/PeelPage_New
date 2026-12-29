import { adjustFishAction, deleteUserAccountAction, grantPackAction, grantProAction, revokeProAction } from "@/app/actions";
import { Shell } from "@/components/Shell";
import { UserActionsPanel } from "@/components/UserActionsPanel";
import { Badge, PageHeader } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { isActiveProUser, isLifetimeProUser, listPacks, listShopItems, searchUser } from "@/lib/backend";
import { formatDateTime } from "@/lib/status";
import type { Tone } from "@/lib/status";
import {
  auditActionLabel,
  displayTitle,
  formatLedgerNote,
  formatNumber,
  isGachaPoolPrize,
  reasonLabel,
  SHOP_ITEM_KIND_LABELS,
  type Profile,
  type ShopItem,
} from "@/lib/types";

export default async function UsersPage({ searchParams }: { searchParams: Promise<{ q?: string }> }) {
  await requireAdminSession();
  const params = await searchParams;
  const query = (params.q || "").trim();
  const [found, packs, shopItems] = await Promise.all([
    query ? searchUser(query) : Promise.resolve(null),
    listPacks(),
    listShopItems(),
  ]);
  const itemMap = new Map<string, ShopItem>(shopItems.map((i) => [i.id, i]));

  return (
    <Shell>
      <PageHeader title="用户与资产" />
      <form action="/users" className="mb-6 flex max-w-2xl gap-2">
        <input
          name="q"
          type="search"
          defaultValue={query}
          autoFocus={!query}
          placeholder="客服短码（PG-…）、用户 UUID 或 RevenueCat ID"
          aria-label="查找用户"
        />
        <button type="submit" className="btn btn-primary min-h-[40px] px-5">
          查找
        </button>
      </form>

      {query && !found ? (
        <div className="rounded-2xl border border-dashed border-line bg-surface px-6 py-12 text-center text-sm text-mute">
          未找到匹配「{query}」的用户
        </div>
      ) : null}

      {!query ? (
        <div className="rounded-2xl border border-dashed border-line bg-surface px-6 py-12 text-center text-sm text-mute">
          输入短码、UUID 或 RevenueCat ID 后查询
        </div>
      ) : null}

      {found ? (
        <div className="space-y-5">
          <section className="flex flex-wrap items-center gap-x-8 gap-y-4 rounded-2xl border border-line bg-surface px-5 py-4">
            <div className="min-w-0">
              <div className="flex items-center gap-2">
                <h2 className="font-mono text-xl font-semibold">{found.user.display_code}</h2>
                <MembershipBadge user={found.user} />
              </div>
              <p className="mt-1 font-mono text-xs text-mute">{found.user.id}</p>
            </div>
            <Metric label="小鱼干余额" value={formatNumber(found.user.fish_balance)} />
            <Metric label="贴纸包" value={String(found.user.owned_pack_ids.length)} />
            <Metric label="道具种类" value={String(found.items.length)} />
          </section>

          <div className="grid gap-5 lg:grid-cols-[minmax(0,1fr)_360px]">
            <div className="min-w-0 space-y-5">
              <section className="overflow-hidden rounded-2xl border border-line bg-surface">
                <h3 className="border-b border-line px-4 py-3 text-sm font-semibold">小鱼干流水（{found.ledger.length}）</h3>
                <div className="overflow-x-auto">
                  <table className="data-table min-w-[560px]">
                    <thead>
                      <tr>
                        <th>时间</th>
                        <th>来源</th>
                        <th className="text-right">变动</th>
                        <th className="text-right">余额</th>
                      </tr>
                    </thead>
                    <tbody>
                      {found.ledger.map((row) => {
                        const note = formatLedgerNote(row.note);
                        return (
                          <tr key={row.id}>
                            <td className="whitespace-nowrap text-mute">{formatDateTime(row.created_at)}</td>
                            <td>
                              <span className="font-medium">{reasonLabel(row.reason_type)}</span>
                              {note ? <span className="ml-1.5 text-xs text-mute">{note}</span> : null}
                            </td>
                            <td
                              className={`text-right font-semibold tabular-nums ${row.delta > 0 ? "text-[#2f6b45]" : "text-[#9b3426]"}`}
                            >
                              {row.delta > 0 ? `+${formatNumber(row.delta)}` : formatNumber(row.delta)}
                            </td>
                            <td className="text-right tabular-nums text-mute">{formatNumber(row.balance_after)}</td>
                          </tr>
                        );
                      })}
                      {found.ledger.length === 0 ? (
                        <tr>
                          <td colSpan={4} className="py-8 text-center text-mute">
                            暂无流水记录
                          </td>
                        </tr>
                      ) : null}
                    </tbody>
                  </table>
                </div>
              </section>

              <section className="overflow-hidden rounded-2xl border border-line bg-surface">
                <h3 className="border-b border-line px-4 py-3 text-sm font-semibold">
                  商店验单记录（{found.receipts.length}）
                </h3>
                <div className="overflow-x-auto">
                  <table className="data-table min-w-[560px]">
                    <thead>
                      <tr>
                        <th>平台</th>
                        <th>商品 ID</th>
                        <th>状态</th>
                        <th>到期时间</th>
                        <th>收据标识</th>
                      </tr>
                    </thead>
                    <tbody>
                      {found.receipts.map((row) => {
                        const platform = row.receipt_key.includes(":")
                          ? row.receipt_key.split(":", 1)[0]
                          : "—";
                        return (
                          <tr key={row.receipt_key}>
                            <td className="uppercase">{platform}</td>
                            <td className="font-mono text-xs">{row.product_id}</td>
                            <td>
                              <Badge tone={row.active ? "green" : "gray"}>
                                {row.active ? "active" : "inactive"}
                              </Badge>
                            </td>
                            <td className="whitespace-nowrap text-mute">
                              {row.expires_at ? formatDateTime(row.expires_at) : "—"}
                            </td>
                            <td className="font-mono text-xs text-mute" title={row.receipt_key}>
                              {row.receipt_key.length > 26 ? `${row.receipt_key.slice(0, 26)}…` : row.receipt_key}
                            </td>
                          </tr>
                        );
                      })}
                      {found.receipts.length === 0 ? (
                        <tr>
                          <td colSpan={5} className="py-6 text-center text-mute">
                            暂无商店验单记录
                          </td>
                        </tr>
                      ) : null}
                    </tbody>
                  </table>
                </div>
              </section>

              <section className="rounded-2xl border border-line bg-surface">
                <h3 className="border-b border-line px-4 py-3 text-sm font-semibold">后台操作记录（{found.audit.length}）</h3>
                {found.audit.length === 0 ? (
                  <p className="px-4 py-8 text-center text-sm text-mute">暂无后台操作记录</p>
                ) : (
                  <ol className="space-y-4 px-4 py-4">
                    {found.audit.map((row) => (
                      <li key={row.id} className="relative pl-5">
                        <span className="absolute left-0 top-1.5 h-2 w-2 rounded-full bg-lavender" />
                        <div className="flex flex-wrap items-baseline justify-between gap-2">
                          <span className="text-sm font-semibold">{auditActionLabel(row.action_type)}</span>
                          <span className="text-xs text-faint">{formatDateTime(row.created_at)}</span>
                        </div>
                        {row.note ? <p className="mt-0.5 text-sm">{row.note}</p> : null}
                        <p className="mt-0.5 text-xs text-mute">{row.admin_email}</p>
                      </li>
                    ))}
                  </ol>
                )}
              </section>
            </div>

            <aside className="space-y-5">
              <UserActionsPanel
                userId={found.user.id}
                displayCode={found.user.display_code}
                balance={found.user.fish_balance}
                isActivePro={isActiveProUser(found.user)}
                lifetimePro={isLifetimeProUser(found.user)}
                packs={packs.map((p) => ({
                  id: p.id,
                  title: displayTitle(p.title_i18n, p.slug),
                  owned: found.user.owned_pack_ids.includes(p.id),
                }))}
                adjustFish={adjustFishAction}
                grantPack={grantPackAction}
                grantPro={grantProAction}
                revokePro={revokeProAction}
                deleteAccount={deleteUserAccountAction}
              />

              <section className="rounded-2xl border border-line bg-surface p-4">
                <h3 className="text-sm font-semibold">账号信息</h3>
                <dl className="mt-3 space-y-2.5 text-sm">
                  <InfoRow label="会员状态" value={membershipText(found.user)} />
                  <InfoRow label="会员来源" value={found.user.pro_source || "—"} />
                  <InfoRow label="RevenueCat ID" value={found.user.revenuecat_app_user_id} mono />
                </dl>
              </section>

              <section className="rounded-2xl border border-line bg-surface p-4">
                <h3 className="text-sm font-semibold">已合并匿名账号（{found.aliases.length}）</h3>
                {found.aliases.length === 0 ? (
                  <p className="mt-3 text-sm text-mute">暂无关联的旧匿名账号</p>
                ) : (
                  <ul className="mt-3 divide-y divide-line text-xs">
                    {found.aliases.map((alias) => (
                      <li key={alias.alias_user_id} className="space-y-0.5 py-2">
                        <p className="break-all font-mono text-ink">{alias.alias_user_id}</p>
                        <p className="text-mute">
                          合并时间：{formatDateTime(alias.linked_at)}
                        </p>
                      </li>
                    ))}
                  </ul>
                )}
              </section>

              <section className="rounded-2xl border border-line bg-surface p-4">
                <h3 className="text-sm font-semibold">已有贴纸包（{found.user.owned_pack_ids.length}）</h3>
                <div className="mt-3 flex flex-wrap gap-1.5">
                  {found.user.owned_pack_ids.length === 0 ? <span className="text-sm text-mute">无</span> : null}
                  {found.user.owned_pack_ids.map((id) => {
                    const pack = packs.find((p) => p.id === id);
                    return (
                      <span key={id} className="rounded-md bg-elevated px-2 py-1 text-xs font-medium">
                        {pack ? displayTitle(pack.title_i18n, pack.slug) : id}
                      </span>
                    );
                  })}
                </div>
              </section>

              <section className="rounded-2xl border border-line bg-surface p-4">
                <h3 className="text-sm font-semibold">道具与扭蛋库存（{found.items.length}）</h3>
                {found.items.length === 0 ? (
                  <p className="mt-3 text-sm text-mute">暂无持有道具</p>
                ) : (
                  <ul className="mt-3 divide-y divide-line text-sm">
                    {found.items.map((owned) => {
                      const def = itemMap.get(owned.item_id);
                      const gacha = def ? isGachaPoolPrize(def) : owned.item_id.startsWith("gacha_");
                      return (
                        <li key={owned.item_id} className="flex items-center gap-2 py-2">
                          <span className="min-w-0 flex-1">
                            <span className="block truncate font-medium">{displayTitle(def?.title_i18n, owned.item_id)}</span>
                            <span className="text-xs text-mute">
                              {def ? SHOP_ITEM_KIND_LABELS[def.kind] : owned.item_id}
                            </span>
                          </span>
                          {gacha ? <Badge tone="purple">扭蛋</Badge> : null}
                          <span className="font-semibold tabular-nums text-lavender">×{formatNumber(owned.quantity)}</span>
                        </li>
                      );
                    })}
                  </ul>
                )}
              </section>
            </aside>
          </div>
        </div>
      ) : null}
    </Shell>
  );
}

function Metric({ label, value }: { label: string; value: string }) {
  return (
    <div>
      <p className="text-xs text-mute">{label}</p>
      <p className="mt-0.5 text-xl font-semibold tabular-nums">{value}</p>
    </div>
  );
}

function InfoRow({ label, value, mono = false }: { label: string; value: string; mono?: boolean }) {
  return (
    <div className="flex items-start justify-between gap-3">
      <dt className="shrink-0 text-mute">{label}</dt>
      <dd className={`min-w-0 break-all text-right ${mono ? "font-mono text-xs" : ""}`}>{value}</dd>
    </div>
  );
}

function membershipState(user: Profile): { text: string; tone: Tone } {
  if (isLifetimeProUser(user)) return { text: "永久 Pro", tone: "purple" };
  if (user.pro_expires_at) {
    const exp = new Date(user.pro_expires_at);
    if (!Number.isNaN(exp.getTime())) {
      const formatted = exp.toLocaleDateString("zh-Hans");
      if (exp.getTime() <= Date.now()) return { text: `Pro 已过期（${formatted}）`, tone: "gray" };
      if (user.is_pro) return { text: `Pro 至 ${formatted}`, tone: "green" };
    }
  }
  if (!user.is_pro) return { text: "免费用户", tone: "gray" };
  return { text: "Pro 会员", tone: "green" };
}

function membershipText(user: Profile): string {
  return membershipState(user).text;
}

function MembershipBadge({ user }: { user: Profile }) {
  const state = membershipState(user);
  return <Badge tone={state.tone}>{state.text}</Badge>;
}
