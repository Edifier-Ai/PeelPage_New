import { savePack, uploadCover } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { listPacks } from "@/lib/backend";
import { LOCALES, type Pack } from "@/lib/types";

export default async function PacksPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const packs = await listPacks();
  return (
    <Shell>
      <h1 className="text-3xl font-semibold">贴纸商店</h1>
      <p className="mt-1 text-sm text-mute">改价格、文案、上下架和封面。日记不会经过这里。</p>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        {packs.map((pack) => (
          <PackCard key={pack.id} pack={pack} />
        ))}
      </div>
    </Shell>
  );
}

function PackCard({ pack }: { pack: Pack }) {
  return (
    <article className="rounded-card border border-line bg-surface p-4">
      <div className="flex gap-3">
        {pack.cover_image_url ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img src={pack.cover_image_url} alt="" className="h-16 w-16 rounded-2xl object-cover" />
        ) : (
          <div className="flex h-16 w-16 items-center justify-center rounded-2xl bg-elevated text-xs text-mute">无封面</div>
        )}
        <div>
          <p className="text-xs text-mute">{pack.category}</p>
          <h2 className="text-lg font-semibold">{pack.title_i18n.zh || pack.title_i18n.en}</h2>
          <p className="text-sm text-mute">普通 {pack.regular_price_fish} · Pro {pack.pro_price_fish}</p>
        </div>
      </div>
      <form action={savePack} className="mt-4 space-y-3">
        <input type="hidden" name="id" value={pack.id} />
        <input type="hidden" name="sort_order" value={pack.sort_order} />
        <div className="grid grid-cols-2 gap-3">
          <label className="text-sm">
            非会员鱼干价
            <input name="regular" type="number" min={0} step={1} defaultValue={pack.regular_price_fish} required />
          </label>
          <label className="text-sm">
            Pro 鱼干价
            <input name="pro" type="number" min={0} step={1} defaultValue={pack.pro_price_fish} required />
          </label>
        </div>
        <label className="text-sm">
          状态
          <select name="status" defaultValue={pack.status}>
            <option value="published">在售</option>
            <option value="draft">下架</option>
          </select>
        </label>
        <label className="flex min-h-11 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="exclusive" defaultChecked={pack.is_pro_exclusive} />
          仅限 Pro
        </label>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <label className="text-sm">
            开始上架
            <input name="available_from" type="datetime-local" defaultValue={localValue(pack.available_from)} />
          </label>
          <label className="text-sm">
            结束上架
            <input name="available_until" type="datetime-local" defaultValue={localValue(pack.available_until)} />
          </label>
        </div>
        <details>
          <summary className="cursor-pointer text-sm font-semibold">六种语言和中文</summary>
          <div className="mt-3 space-y-3">
            {LOCALES.map((locale) => (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 {locale}
                  <input name={`title_${locale}`} defaultValue={pack.title_i18n[locale] || ""} />
                </label>
                <label className="text-sm">
                  说明 {locale}
                  <input name={`desc_${locale}`} defaultValue={pack.description_i18n[locale] || ""} />
                </label>
              </div>
            ))}
          </div>
        </details>
        <button type="submit">保存这个贴纸包</button>
      </form>
      <form action={uploadCover} className="mt-3 flex flex-col gap-2 sm:flex-row sm:items-end">
        <input type="hidden" name="id" value={pack.id} />
        <label className="flex-1 text-sm">
          封面 PNG
          <input name="file" type="file" accept="image/png,image/webp,image/jpeg" />
        </label>
        <button type="submit">上传封面</button>
      </form>
      <p className="mt-3 text-xs text-faint">{pack.items.map((item) => item.item_key).join(" · ")}</p>
    </article>
  );
}

function localValue(value: string | null) {
  if (!value) return "";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}
