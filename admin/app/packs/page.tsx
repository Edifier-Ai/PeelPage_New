import { savePack, uploadCover } from "@/app/actions";
import { LocalDateTimeInput, SubmitButton } from "@/components/FormControls";
import { Banner, LocaleSummary, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { listPackSales, listPacks } from "@/lib/backend";
import { countFilledLocales, formatNumber, LOCALES, type Pack, type PackSalesStat } from "@/lib/types";

export default async function PacksPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const [packs, sales] = await Promise.all([listPacks(), listPackSales()]);

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">贴纸商店</h1>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        {packs.map((pack) => (
          <PackCard key={pack.id} pack={pack} stat={sales[pack.id]} />
        ))}
      </div>
    </Shell>
  );
}

function PackCard({ pack, stat }: { pack: Pack; stat?: PackSalesStat }) {
  const count = stat?.purchase_count ?? 0;
  const fish = stat?.total_fish ?? 0;
  const filledLocales = countFilledLocales(pack.title_i18n);

  return (
    <article className="rounded-card border border-line bg-surface p-4">
      <div className="flex justify-between gap-3">
        <div className="flex gap-3">
          {pack.cover_image_url ? (
            // eslint-disable-next-line @next/next/no-img-element
            <img src={pack.cover_image_url} alt="" className="h-16 w-16 rounded-2xl object-cover" />
          ) : (
            <div className="flex h-16 w-16 shrink-0 flex-col items-center justify-center rounded-2xl bg-elevated text-center text-xs font-medium text-mute">
              <span>内置包</span>
              <span className="text-[11px]">{pack.items.length} 枚</span>
            </div>
          )}
          <div>
            <p className="text-xs text-mute">
              {pack.category} · {pack.slug}
            </p>
            <h2 className="text-lg font-semibold">{pack.title_i18n.zh || pack.title_i18n.en || pack.slug}</h2>
            <p className="text-sm text-mute">
              普通 {formatNumber(pack.regular_price_fish)} · Pro {formatNumber(pack.pro_price_fish)} 小鱼干
            </p>
            {pack.author_name ? <p className="text-xs text-mute">画师：{pack.author_name}</p> : null}
          </div>
        </div>
        <div className="shrink-0 rounded-2xl bg-elevated px-3 py-2 text-right">
          <p className="text-xs text-mute">销量统计</p>
          <p className="text-sm font-semibold">{formatNumber(count)} 次获取</p>
          <p className="text-xs text-mute">{formatNumber(fish)} 小鱼干</p>
        </div>
      </div>

      <form action={savePack} className="mt-4 space-y-3">
        <input type="hidden" name="id" value={pack.id} />
        <input type="hidden" name="sort_order" value={pack.sort_order} />
        <div className="grid grid-cols-2 gap-3">
          <label className="text-sm">
            非会员价格（小鱼干）
            <input name="regular" type="number" min={0} step={1} defaultValue={pack.regular_price_fish} required />
          </label>
          <label className="text-sm">
            Pro 价格（小鱼干）
            <input name="pro" type="number" min={0} step={1} defaultValue={pack.pro_price_fish} required />
          </label>
        </div>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <label className="text-sm">
            创作者名称
            <input name="author_name" defaultValue={pack.author_name} placeholder="PeelPage Studio" />
          </label>
          <label className="text-sm">
            创作者主页 URL
            <input name="author_url" type="url" defaultValue={pack.author_url} placeholder="https://..." />
          </label>
        </div>
        <label className="block text-sm">
          上架状态
          <select name="status" defaultValue={pack.status}>
            <option value="published">在售</option>
            <option value="draft">下架</option>
          </select>
        </label>
        <label className="flex min-h-11 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="exclusive" defaultChecked={pack.is_pro_exclusive} />
          仅限 Pro 会员获取
        </label>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <label className="text-sm">
            开始上架（本地时区）
            <LocalDateTimeInput name="available_from" defaultValue={pack.available_from} />
          </label>
          <label className="text-sm">
            结束上架（本地时区）
            <LocalDateTimeInput name="available_until" defaultValue={pack.available_until} />
          </label>
        </div>
        <details className="rounded-2xl border border-line p-3">
          <LocaleSummary label="多语言标题与说明" filledCount={filledLocales} />
          <div className="mt-3 space-y-3">
            {LOCALES.map((locale) => (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 ({locale})
                  <input name={`title_${locale}`} defaultValue={pack.title_i18n[locale] || ""} />
                </label>
                <label className="text-sm">
                  说明 ({locale})
                  <input name={`desc_${locale}`} defaultValue={pack.description_i18n[locale] || ""} />
                </label>
              </div>
            ))}
          </div>
        </details>
        <SubmitButton pendingText="保存中...">保存贴纸包</SubmitButton>
      </form>

      <form action={uploadCover} className="mt-3 flex flex-col gap-2 sm:flex-row sm:items-end">
        <input type="hidden" name="id" value={pack.id} />
        <label className="flex-1 text-sm">
          上传自定义封面（PNG / JPEG / WebP，最大 5MB）
          <input name="file" type="file" accept="image/png,image/webp,image/jpeg" />
        </label>
        <SubmitButton pendingText="上传中...">上传封面</SubmitButton>
      </form>
      <p className="mt-3 text-xs text-faint">
        共 {pack.items.length} 枚：{pack.items.map((item) => item.item_key).join(" · ")}
      </p>
    </article>
  );
}
