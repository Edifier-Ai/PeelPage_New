import { adjustFishAction, grantPackAction, grantProAction } from "@/app/actions";
import { IdempotencyKeyField, SubmitButton } from "@/components/FormControls";
import { Banner, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { isLifetimeProUser, listPacks, listShopItems, searchUser } from "@/lib/backend";
import {
  auditActionLabel,
  formatLedgerNote,
  formatNumber,
  isGachaPoolPrize,
  reasonLabel,
  SHOP_ITEM_KIND_LABELS,
  type ShopItem,
} from "@/lib/types";

export default async function UsersPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; error?: string; saved?: string }>;
}) {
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
      <h1 className="text-3xl font-semibold">用户与资产</h1>
      <form className="row-form mt-4 flex flex-col gap-2 sm:flex-row" action="/users">
        <input
          name="q"
          defaultValue={query}
          placeholder="输入客服短码 (PG-...)、用户 UUID 或 RevenueCat ID"
          aria-label="查找用户"
        />
        <SubmitButton pendingText="查找中...">查找</SubmitButton>
      </form>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      {query && !found ? <p className="text-sm text-mute">未找到匹配「{query}」的用户</p> : null}
      {found ? (
        <section className="mt-4 space-y-5 rounded-card border border-line bg-surface p-5">
          <div className="flex flex-wrap items-start justify-between gap-3 border-b border-line pb-4">
            <div>
              <h2 className="text-xl font-semibold">{found.user.display_code}</h2>
              <p className="mt-1 text-sm text-ink">
                小鱼干余额 <span className="font-semibold">{formatNumber(found.user.fish_balance)}</span> ·{" "}
                <span className="font-medium">{membership(found.user)}</span>
              </p>
            </div>
            <div className="space-y-0.5 text-xs text-mute sm:text-right">
              <p className="font-mono">UUID: {found.user.id}</p>
              <p className="font-mono">RC: {found.user.revenuecat_app_user_id}</p>
            </div>
          </div>

          <div className="grid gap-4 lg:grid-cols-2">
            <div className="rounded-2xl bg-elevated/50 p-3.5">
              <h3 className="text-sm font-semibold">已有贴纸包 ({found.user.owned_pack_ids.length})</h3>
              <p className="mt-1.5 text-sm text-ink">{ownedNames(found.user.owned_pack_ids, packs)}</p>
            </div>

            <div className="rounded-2xl bg-elevated/50 p-3.5">
              <h3 className="text-sm font-semibold">道具与扭蛋库存 ({found.items.length})</h3>
              {found.items.length === 0 ? (
                <p className="mt-1.5 text-sm text-mute">暂无持有道具</p>
              ) : (
                <ul className="mt-2 flex flex-wrap gap-2">
                  {found.items.map((owned) => {
                    const def = itemMap.get(owned.item_id);
                    const title = def?.title_i18n.zh || def?.title_i18n.en || owned.item_id;
                    const kindLabel = def ? SHOP_ITEM_KIND_LABELS[def.kind] : null;
                    const gacha = def
                      ? isGachaPoolPrize(def)
                      : owned.item_id.startsWith("gacha_") &&
                        owned.item_id !== "gacha_antarctic_box";
                    return (
                      <li
                        key={owned.item_id}
                        className="inline-flex flex-wrap items-center gap-1.5 rounded-full border border-line bg-surface px-3 py-1 text-xs"
                      >
                        <span className="font-semibold">{title}</span>
                        <span className="font-mono text-mute">({owned.item_id})</span>
                        {kindLabel ? <span className="text-mute">· {kindLabel}</span> : null}
                        {gacha ? (
                          <span className="rounded-full bg-coral/20 px-2 py-0.5 text-[11px] font-semibold text-ink">
                            扭蛋专属
                          </span>
                        ) : null}
                        <span className="font-semibold text-lavender">×{formatNumber(owned.quantity)}</span>
                      </li>
                    );
                  })}
                </ul>
              )}
            </div>
          </div>

          <div className="space-y-3 border-t border-line pt-4">
            <h3 className="text-base font-semibold">资产与会员调账</h3>
            <form action={adjustFishAction} className="grid gap-2 sm:grid-cols-[140px_1fr_auto]">
              <input type="hidden" name="userId" value={found.user.id} />
              <input type="hidden" name="code" value={found.user.display_code} />
              <IdempotencyKeyField />
              <input name="delta" type="number" step={1} required placeholder="±小鱼干" aria-label="小鱼干变动" />
              <input name="reason" required minLength={2} placeholder="调账原因（至少 2 个字）" aria-label="调整原因" />
              <SubmitButton pendingText="提交中...">调整小鱼干</SubmitButton>
            </form>

            <form action={grantPackAction} className="grid gap-2 sm:grid-cols-[1fr_1fr_auto]">
              <input type="hidden" name="userId" value={found.user.id} />
              <input type="hidden" name="code" value={found.user.display_code} />
              <IdempotencyKeyField />
              <select name="packId" defaultValue={packs[0]?.id} aria-label="贴纸包">
                {packs.map((pack) => (
                  <option key={pack.id} value={pack.id}>
                    {pack.title_i18n.zh || pack.title_i18n.en || pack.slug}
                  </option>
                ))}
              </select>
              <input name="reason" required minLength={2} placeholder="赠予原因（至少 2 个字）" aria-label="赠予原因" />
              <SubmitButton pendingText="赠予中...">赠予贴纸包</SubmitButton>
            </form>

            {isLifetimeProUser(found.user) ? (
              <p className="rounded-2xl border border-sage bg-sage/15 px-3.5 py-2.5 text-sm font-medium text-ink">
                该用户已是永久 Pro 会员，已锁定限时 Pro 发放以保护永久买断权益。
              </p>
            ) : (
              <form action={grantProAction} className="grid gap-2 sm:grid-cols-[140px_1fr_auto]">
                <input type="hidden" name="userId" value={found.user.id} />
                <input type="hidden" name="code" value={found.user.display_code} />
                <IdempotencyKeyField />
                <input
                  name="days"
                  type="number"
                  min={1}
                  max={366}
                  step={1}
                  required
                  placeholder="天数 (1-366)"
                  aria-label="Pro 天数"
                />
                <input name="reason" required minLength={2} placeholder="发放原因（至少 2 个字）" aria-label="Pro 原因" />
                <SubmitButton pendingText="发放中...">发放限时 Pro</SubmitButton>
              </form>
            )}
          </div>

          <div className="grid gap-6 border-t border-line pt-4 lg:grid-cols-2">
            <div>
              <h3 className="text-base font-semibold">小鱼干流水 ({found.ledger.length})</h3>
              {found.ledger.length === 0 ? (
                <p className="mt-2 text-sm text-mute">暂无流水记录</p>
              ) : (
                <ul className="mt-2 space-y-1 text-sm">
                  {found.ledger.map((row) => {
                    const displayNote = formatLedgerNote(row.note);
                    return (
                      <li key={row.id} className="flex items-start justify-between gap-3 border-b border-line py-2">
                        <div className="min-w-0">
                          <p className="font-medium">
                            {reasonLabel(row.reason_type)}
                            {displayNote ? <span className="font-normal text-mute"> · {displayNote}</span> : null}
                          </p>
                          <p className="text-xs text-faint">{formatTimestamp(row.created_at)}</p>
                        </div>
                        <span className="shrink-0 font-semibold">
                          {row.delta > 0 ? `+${formatNumber(row.delta)}` : formatNumber(row.delta)} →{" "}
                          {formatNumber(row.balance_after)}
                        </span>
                      </li>
                    );
                  })}
                </ul>
              )}
            </div>

            <div>
              <h3 className="text-base font-semibold">操作审计记录 ({found.audit.length})</h3>
              {found.audit.length === 0 ? (
                <p className="mt-2 text-sm text-mute">暂无后台操作记录</p>
              ) : (
                <ul className="mt-2 space-y-1 text-sm">
                  {found.audit.map((row) => (
                    <li key={row.id} className="border-b border-line py-2">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <span className="font-medium">{auditActionLabel(row.action_type)}</span>
                        <span className="text-xs text-mute">{row.admin_email}</span>
                      </div>
                      {row.note ? <p className="mt-0.5 text-xs text-ink">{row.note}</p> : null}
                      <p className="mt-0.5 text-xs text-faint">{formatTimestamp(row.created_at)}</p>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </div>
        </section>
      ) : null}
    </Shell>
  );
}

function membership(user: { is_pro: boolean; pro_source: string; pro_expires_at: string | null }): string {
  if (isLifetimeProUser(user)) {
    return "永久 Pro 会员";
  }
  if (user.pro_expires_at) {
    const exp = new Date(user.pro_expires_at);
    if (!Number.isNaN(exp.getTime())) {
      const formatted = exp.toLocaleDateString("zh-Hans");
      if (exp.getTime() <= Date.now()) {
        return `Pro 已过期（${formatted}）`;
      }
      if (user.is_pro) {
        return `Pro 有效至 ${formatted}`;
      }
    }
  }
  if (!user.is_pro) {
    return "未开通 Pro";
  }
  return "Pro 会员";
}

function formatTimestamp(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return date.toLocaleString("zh-Hans", { hour12: false });
}

function ownedNames(
  ids: string[],
  packs: Array<{ id: string; title_i18n: Record<string, string>; slug: string }>
): string {
  if (ids.length === 0) return "无";
  return ids
    .map((id) => {
      const pack = packs.find((item) => item.id === id);
      return pack?.title_i18n.zh || pack?.title_i18n.en || pack?.slug || id;
    })
    .join("、");
}
