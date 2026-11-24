import Link from "next/link";
import { deleteShopItemAction, saveShopItemAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { listShopItems } from "@/lib/backend";
import { LOCALES, SHOP_ITEM_KINDS, type ShopItem } from "@/lib/types";

const kindLabels: Record<string, string> = {
  food: "食物",
  consumable: "消耗品",
  decor: "小屋家具",
  outfit: "企鹅服饰",
  gacha: "扭蛋盲盒",
  bundle: "主题套装",
};

export default async function ItemsPage({
  searchParams,
}: {
  searchParams: Promise<{ kind?: string; error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const activeKind = params.kind || "all";
  const allItems = await listShopItems();
  const items = activeKind === "all" ? allItems : allItems.filter((item) => item.kind === activeKind);

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">商品目录 (shop_items)</h1>
      <p className="mt-1 text-sm text-mute">管理食物、冻结卡、小屋家具、企鹅服饰、扭蛋与套装的价格、促销与上下架。</p>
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
            {kindLabels[kind] || kind}
          </Link>
        ))}
      </div>

      <details className="mb-6 rounded-card border border-line bg-surface p-4">
        <summary className="cursor-pointer text-base font-semibold">+ 新增商品</summary>
        <div className="mt-4">
          <ItemForm />
        </div>
      </details>

      <div className="grid gap-4 lg:grid-cols-2">
        {items.map((item) => (
          <article key={item.id} className="rounded-card border border-line bg-surface p-4">
            <div className="mb-3 flex items-start justify-between gap-2">
              <div>
                <p className="text-xs text-mute">
                  {kindLabels[item.kind] || item.kind} · {item.id} · {item.asset_key || "无资源键"}
                </p>
                <h2 className="text-lg font-semibold">{item.title_i18n.zh || item.title_i18n.en || item.id}</h2>
                <p className="text-sm text-mute">
                  普通 {item.regular_price_fish} · Pro {item.pro_price_fish}
                  {item.sale_price_fish !== null ? ` · 促销 ${item.sale_price_fish}` : ""}
                </p>
              </div>
              <form action={deleteShopItemAction}>
                <input type="hidden" name="id" value={item.id} />
                <button className="text-xs text-mute underline" type="submit">
                  删除
                </button>
              </form>
            </div>
            <ItemForm item={item} />
          </article>
        ))}
      </div>
    </Shell>
  );
}

function ItemForm({ item }: { item?: ShopItem }) {
  return (
    <form action={saveShopItemAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          商品 ID
          <input name="id" defaultValue={item?.id || ""} readOnly={Boolean(item)} required placeholder="food_salmon" />
        </label>
        <label className="text-sm">
          分类
          <select name="kind" defaultValue={item?.kind || "food"}>
            {SHOP_ITEM_KINDS.map((kind) => (
              <option key={kind} value={kind}>
                {kindLabels[kind] || kind} ({kind})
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
        促销截止时间
        <input name="sale_until" type="datetime-local" defaultValue={localValue(item?.sale_until ?? null)} />
      </label>
      <div className="flex flex-wrap gap-4">
        <label className="flex min-h-10 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="is_available" defaultChecked={item?.is_available ?? true} />
          上架中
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
      <label className="block text-sm">
        metadata_json
        <input name="metadata_json" defaultValue={item?.metadata_json || "{}"} />
      </label>
      <details>
        <summary className="cursor-pointer text-sm font-semibold">多语言标题与说明</summary>
        <div className="mt-3 space-y-2">
          {LOCALES.map((locale) => (
            <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              <label className="text-sm">
                标题 {locale}
                <input name={`title_${locale}`} defaultValue={item?.title_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                说明 {locale}
                <input name={`desc_${locale}`} defaultValue={item?.description_i18n[locale] || ""} />
              </label>
            </div>
          ))}
        </div>
      </details>
      <button type="submit">{item ? "保存商品" : "创建商品"}</button>
    </form>
  );
}

function localValue(value: string | null) {
  if (!value) return "";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}
