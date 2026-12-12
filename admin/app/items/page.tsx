import Link from "next/link";
import { deleteShopItemAction, saveShopItemAction } from "@/app/actions";
import { LocalDateTimeInput, SubmitButton } from "@/components/FormControls";
import { Banner, LocaleSummary, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { listShopItems } from "@/lib/backend";
import {
  countFilledLocales,
  formatNumber,
  isGachaPoolPrize,
  LOCALES,
  normalizeShopItemKindFilter,
  SHOP_ITEM_KIND_LABELS,
  SHOP_ITEM_KINDS,
  type ShopItem,
  type ShopItemKind,
} from "@/lib/types";

export default async function ItemsPage({
  searchParams,
}: {
  searchParams: Promise<{ kind?: string; error?: string; saved?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const validKind = normalizeShopItemKindFilter(params.kind);
  const activeKind = validKind ?? "all";
  const allItems = await listShopItems();
  const items = activeKind === "all" ? allItems : allItems.filter((item) => item.kind === activeKind);

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">商品目录</h1>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>

      <div className="mb-4 flex flex-wrap gap-2">
        <Link
          href="/items"
          className={`inline-flex h-9 items-center rounded-full border px-4 text-sm font-semibold ${
            activeKind === "all" ? "border-ink bg-elevated" : "border-line bg-surface"
          }`}
        >
          全部 ({allItems.length})
        </Link>
        {SHOP_ITEM_KINDS.map((kind) => (
          <Link
            key={kind}
            href={`/items?kind=${kind}`}
            className={`inline-flex h-9 items-center rounded-full border px-4 text-sm font-semibold ${
              activeKind === kind ? "border-ink bg-elevated" : "border-line bg-surface"
            }`}
          >
            {SHOP_ITEM_KIND_LABELS[kind] || kind}
          </Link>
        ))}
      </div>

      <details className="mb-6 rounded-card border border-line bg-surface p-4">
        <summary className="cursor-pointer text-base font-semibold">+ 新增商品</summary>
        <div className="mt-4">
          <ItemForm activeKind={validKind} />
        </div>
      </details>

      <div className="grid gap-4 lg:grid-cols-2">
        {items.map((item) => {
          const gachaPrize = isGachaPoolPrize(item);
          const displayTitle = item.title_i18n.zh || item.title_i18n.en || item.id;
          return (
            <article key={item.id} className="rounded-card border border-line bg-surface p-4">
              <div className="mb-3 flex items-start justify-between gap-2">
                <div>
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="text-xs text-mute">
                      {SHOP_ITEM_KIND_LABELS[item.kind] || item.kind} · {item.id} · {item.asset_key || "无资源键"}
                    </span>
                    {gachaPrize ? (
                      <span className="inline-flex items-center rounded-full border border-coral bg-coral/20 px-2.5 py-0.5 text-xs font-semibold text-ink">
                        扭蛋奖池专属
                      </span>
                    ) : null}
                  </div>
                  <h2 className="mt-0.5 text-lg font-semibold">{displayTitle}</h2>
                  <p className="text-sm text-mute">
                    普通 {formatNumber(item.regular_price_fish)} · Pro {formatNumber(item.pro_price_fish)}
                    {item.sale_price_fish !== null ? ` · 促销 ${formatNumber(item.sale_price_fish)}` : ""} 小鱼干
                  </p>
                </div>
                <form action={deleteShopItemAction}>
                  <input type="hidden" name="id" value={item.id} />
                  {validKind ? <input type="hidden" name="active_kind" value={validKind} /> : null}
                  <SubmitButton
                    variant="danger"
                    pendingText="删除中..."
                    confirmMessage={`确认删除商品「${displayTitle} (${item.id})」？若已有用户持有该商品将被外键拦截。`}
                  >
                    删除
                  </SubmitButton>
                </form>
              </div>
              <ItemForm item={item} activeKind={validKind} />
            </article>
          );
        })}
      </div>
    </Shell>
  );
}

function ItemForm({
  item,
  activeKind,
}: {
  item?: ShopItem;
  activeKind?: ShopItemKind | null;
}) {
  const isNew = !item;
  const gachaPrize = item ? isGachaPoolPrize(item) : false;
  const filledLocales = countFilledLocales(item?.title_i18n);

  return (
    <form action={saveShopItemAction} className="space-y-3">
      {activeKind ? <input type="hidden" name="active_kind" value={activeKind} /> : null}
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          商品 ID
          <input name="id" defaultValue={item?.id || ""} readOnly={!isNew} required placeholder="food_salmon" />
        </label>
        <label className="text-sm">
          分类
          <select name="kind" defaultValue={item?.kind || activeKind || "food"}>
            {SHOP_ITEM_KINDS.map((kind) => (
              <option key={kind} value={kind}>
                {SHOP_ITEM_KIND_LABELS[kind] || kind} ({kind})
              </option>
            ))}
          </select>
        </label>
      </div>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          资源键 (asset_key)
          <input name="asset_key" defaultValue={item?.asset_key || ""} placeholder="stk_food_salmon" />
        </label>
        <label className="text-sm">
          排序 (sort_order)
          <input name="sort_order" type="number" step={1} defaultValue={item?.sort_order ?? 100} />
        </label>
      </div>
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        <label className="text-sm">
          普通价
          <input name="regular_price_fish" type="number" min={0} step={1} defaultValue={item?.regular_price_fish ?? 20} required />
        </label>
        <label className="text-sm">
          Pro 价
          <input name="pro_price_fish" type="number" min={0} step={1} defaultValue={item?.pro_price_fish ?? 15} required />
        </label>
        <label className="text-sm">
          促销价
          <input name="sale_price_fish" type="number" min={0} step={1} defaultValue={item?.sale_price_fish ?? ""} placeholder="可选" />
        </label>
        <label className="text-sm">
          持有上限
          <input name="max_owned" type="number" min={1} step={1} defaultValue={item?.max_owned ?? ""} placeholder="不限" />
        </label>
      </div>
      <label className="block text-sm">
        促销截止时间（本地时区）
        <LocalDateTimeInput name="sale_until" defaultValue={item?.sale_until ?? null} />
      </label>
      <div className="flex flex-wrap items-center gap-4">
        <label className="flex min-h-10 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="is_available" defaultChecked={item?.is_available ?? true} />
          上架普通商店
        </label>
        <label className="flex min-h-10 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="is_pro_exclusive" defaultChecked={item?.is_pro_exclusive ?? false} />
          仅限 Pro
        </label>
        <label className="flex min-h-10 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="stackable" defaultChecked={item?.stackable ?? false} />
          可堆叠
        </label>
      </div>
      {gachaPrize ? (
        <p className="rounded-xl border border-coral/60 bg-coral/10 px-3 py-2 text-xs text-ink">
          此项为扭蛋奖池专属奖品，不可设为 0 小鱼干直接上架普通商店。
        </p>
      ) : null}
      <label className="block text-sm">
        扩展元数据 JSON 对象 (metadata_json)
        <input name="metadata_json" defaultValue={item?.metadata_json || "{}"} />
      </label>
      <details open={isNew} className="rounded-2xl border border-line p-3">
        <LocaleSummary label={isNew ? "多语言标题与说明（必填 en / zh）" : "多语言标题与说明"} filledCount={filledLocales} />
        <div className="mt-3 space-y-2">
          {LOCALES.map((locale) => {
            const mustFill = isNew && (locale === "en" || locale === "zh");
            return (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 ({locale}){mustFill ? " *" : ""}
                  <input
                    name={`title_${locale}`}
                    defaultValue={item?.title_i18n[locale] || ""}
                    required={mustFill}
                  />
                </label>
                <label className="text-sm">
                  说明 ({locale})
                  <input name={`desc_${locale}`} defaultValue={item?.description_i18n[locale] || ""} />
                </label>
              </div>
            );
          })}
        </div>
      </details>
      <SubmitButton pendingText="保存中...">{item ? "保存商品" : "创建商品"}</SubmitButton>
    </form>
  );
}
