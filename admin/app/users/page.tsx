import { adjustFishAction, grantPackAction, grantProAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { listPacks, searchUser } from "@/lib/backend";

export default async function UsersPage({
  searchParams,
}: {
  searchParams: Promise<{ q?: string; error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const query = params.q || "";
  const found = query ? await searchUser(query) : null;
  const packs = await listPacks();
  return (
    <Shell>
      <h1 className="text-3xl font-semibold">用户与资产</h1>
      <p className="mt-1 text-sm text-mute">用客服短码或 RevenueCat 用户号查找。看不到日记正文。</p>
      <form className="row-form mt-4 flex flex-col gap-2 sm:flex-row" action="/users">
        <input name="q" defaultValue={query} placeholder="PG-8492A1" aria-label="客服短码" />
        <button type="submit">查找</button>
      </form>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      {query && !found ? <p className="text-sm">没有找到 {query}</p> : null}
      {found ? (
        <section className="mt-4 space-y-4 rounded-card border border-line bg-surface p-4">
          <div>
            <h2 className="text-xl font-semibold">{found.user.display_code}</h2>
            <p className="text-sm text-mute">
              小鱼干 {found.user.fish_balance} · {membership(found.user)}
            </p>
            <p className="text-xs text-faint">{found.user.revenuecat_app_user_id}</p>
          </div>
          <p className="text-sm">已有贴纸包：{ownedNames(found.user.owned_pack_ids, packs)}</p>
          <form action={adjustFishAction} className="grid gap-2 sm:grid-cols-[120px_1fr_auto]">
            <input type="hidden" name="userId" value={found.user.id} />
            <input type="hidden" name="code" value={found.user.display_code} />
            <input name="delta" type="number" step={1} required placeholder="±鱼干" aria-label="鱼干变动" />
            <input name="reason" required minLength={2} placeholder="原因，至少两个字" aria-label="调整原因" />
            <button type="submit">调整小鱼干</button>
          </form>
          <form action={grantPackAction} className="grid gap-2 sm:grid-cols-[1fr_1fr_auto]">
            <input type="hidden" name="userId" value={found.user.id} />
            <input type="hidden" name="code" value={found.user.display_code} />
            <select name="packId" defaultValue={packs[0]?.id} aria-label="贴纸包">
              {packs.map((pack) => (
                <option key={pack.id} value={pack.id}>
                  {pack.title_i18n.zh || pack.slug}
                </option>
              ))}
            </select>
            <input name="reason" required minLength={2} placeholder="赠送原因" aria-label="赠送原因" />
            <button type="submit">赠予贴纸包</button>
          </form>
          <form action={grantProAction} className="grid gap-2 sm:grid-cols-[120px_1fr_auto]">
            <input type="hidden" name="userId" value={found.user.id} />
            <input type="hidden" name="code" value={found.user.display_code} />
            <input name="days" type="number" min={1} max={366} required placeholder="天数" aria-label="Pro 天数" />
            <input name="reason" required minLength={2} placeholder="发放原因" aria-label="Pro 原因" />
            <button type="submit">发放临时 Pro</button>
          </form>
          <div>
            <h3 className="font-semibold">流水</h3>
            {found.ledger.length === 0 ? <p className="text-sm text-mute">还没有流水</p> : null}
            <ul className="mt-2 space-y-1 text-sm">
              {found.ledger.map((row) => (
                <li key={row.id} className="flex justify-between gap-3 border-b border-line py-2">
                  <span>
                    {reasonLabel(row.reason_type)}
                    {row.note ? ` · ${row.note}` : ""}
                  </span>
                  <span>
                    {row.delta > 0 ? `+${row.delta}` : row.delta} → {row.balance_after}
                  </span>
                </li>
              ))}
            </ul>
          </div>
        </section>
      ) : null}
    </Shell>
  );
}

function membership(user: { is_pro: boolean; pro_source: string; pro_expires_at: string | null }) {
  if (!user.is_pro) return "不是 Pro";
  if (user.pro_source === "lifetime") return "永久 Pro";
  if (user.pro_expires_at) {
    return `Pro 到 ${new Date(user.pro_expires_at).toLocaleDateString("zh-Hans")}`;
  }
  return "Pro";
}

function reasonLabel(reason: string) {
  switch (reason) {
    case "welcome_gift":
      return "新手赠送";
    case "journal_reward":
      return "写日记";
    case "streak_bonus":
      return "连续 7 天";
    case "shop_purchase":
      return "贴纸商店";
    case "item_purchase":
      return "道具商店";
    case "quest":
      return "每日任务";
    case "friend_greeting":
      return "好友问候";
    case "adventure_return":
      return "企鹅探险";
    case "mood_jar":
      return "心情罐";
    case "return_gift":
      return "回归礼物";
    case "announcement_gift":
      return "企鹅来信赠礼";
    case "admin_adjust":
      return "客服调整";
    default:
      return reason || "其他";
  }
}

function ownedNames(ids: string[], packs: { id: string; title_i18n: Record<string, string>; slug: string }[]) {
  if (ids.length === 0) return "无";
  return ids
    .map((id) => packs.find((pack) => pack.id === id)?.title_i18n.zh || id)
    .join("、");
}
