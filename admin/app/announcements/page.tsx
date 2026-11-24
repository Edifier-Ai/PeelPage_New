import { deleteAnnouncementAction, saveAnnouncementAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { listAnnouncements, listShopItems } from "@/lib/backend";
import { LOCALES, type Announcement } from "@/lib/types";

const kindLabels: Record<string, string> = {
  announcement: "系统公告",
  penguin_letter: "企鹅来信",
  compensation: "补偿信件",
};

export default async function AnnouncementsPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const [announcements, items] = await Promise.all([listAnnouncements(), listShopItems()]);

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">公告与企鹅来信</h1>
      <p className="mt-1 text-sm text-mute">向客户端下发站内公告、企鹅暖心来信或系统补偿（可附赠小鱼干或道具）。</p>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>

      <details className="mb-6 rounded-card border border-line bg-surface p-4">
        <summary className="cursor-pointer text-base font-semibold">+ 新建公告 / 企鹅来信</summary>
        <div className="mt-4">
          <AnnouncementForm itemIds={items.map((i) => i.id)} />
        </div>
      </details>

      <div className="grid gap-4 lg:grid-cols-2">
        {announcements.map((ann) => (
          <article key={ann.id} className="rounded-card border border-line bg-surface p-4">
            <div className="mb-3 flex items-start justify-between">
              <div>
                <p className="text-xs text-mute">
                  {kindLabels[ann.kind] || ann.kind} · 附赠 {ann.gift_fish} 鱼干
                  {ann.gift_item_id ? ` + ${ann.gift_item_id}` : ""}
                </p>
                <h2 className="text-lg font-semibold">{ann.title_i18n.zh || ann.title_i18n.en || ann.id}</h2>
              </div>
              <form action={deleteAnnouncementAction}>
                <input type="hidden" name="id" value={ann.id} />
                <button className="text-xs text-mute underline" type="submit">
                  删除
                </button>
              </form>
            </div>
            <AnnouncementForm announcement={ann} itemIds={items.map((i) => i.id)} />
          </article>
        ))}
      </div>
    </Shell>
  );
}

function AnnouncementForm({ announcement, itemIds }: { announcement?: Announcement; itemIds: string[] }) {
  return (
    <form action={saveAnnouncementAction} className="space-y-3">
      <input type="hidden" name="id" value={announcement?.id || ""} />
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          类型
          <select name="kind" defaultValue={announcement?.kind || "penguin_letter"}>
            <option value="penguin_letter">企鹅来信 (penguin_letter)</option>
            <option value="announcement">系统公告 (announcement)</option>
            <option value="compensation">补偿信件 (compensation)</option>
          </select>
        </label>
        <label className="text-sm">
          附赠小鱼干
          <input name="gift_fish" type="number" min={0} step={1} defaultValue={announcement?.gift_fish ?? 0} />
        </label>
        <label className="text-sm">
          附赠道具 (可选)
          <select name="gift_item_id" defaultValue={announcement?.gift_item_id || ""}>
            <option value="">不附赠道具</option>
            {itemIds.map((id) => (
              <option key={id} value={id}>
                {id}
              </option>
            ))}
          </select>
        </label>
      </div>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          开始时间
          <input name="starts_at" type="datetime-local" defaultValue={localValue(announcement?.starts_at ?? null)} />
        </label>
        <label className="text-sm">
          结束时间
          <input name="ends_at" type="datetime-local" defaultValue={localValue(announcement?.ends_at ?? null)} />
        </label>
        <label className="text-sm">
          最低版本 (可选)
          <input name="min_app_version" defaultValue={announcement?.min_app_version || ""} placeholder="1.1.0" />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={announcement?.is_active ?? true} />
        生效中
      </label>
      <details open={!announcement}>
        <summary className="cursor-pointer text-sm font-semibold">多语言标题与正文</summary>
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => (
            <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              <label className="text-sm">
                标题 {locale}
                <input name={`title_${locale}`} defaultValue={announcement?.title_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                正文 {locale}
                <input name={`body_${locale}`} defaultValue={announcement?.body_i18n[locale] || ""} />
              </label>
            </div>
          ))}
        </div>
      </details>
      <button type="submit">{announcement ? "保存公告" : "发布公告"}</button>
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
