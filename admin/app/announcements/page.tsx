import { deleteAnnouncementAction, saveAnnouncementAction } from "@/app/actions";
import { IdempotencyKeyField, LocalDateTimeInput, SubmitButton } from "@/components/FormControls";
import { Banner, LocaleSummary, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { listAnnouncements, listShopItems } from "@/lib/backend";
import { countFilledLocales, formatNumber, LOCALES, type Announcement } from "@/lib/types";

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
  await requireAdminSession();
  const params = await searchParams;
  const [announcements, items] = await Promise.all([listAnnouncements(), listShopItems()]);
  const itemOptions = items.map((i) => ({
    id: i.id,
    label: `${i.title_i18n.zh || i.title_i18n.en || i.id} (${i.id})`,
  }));

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">公告与企鹅来信</h1>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>

      <details className="mb-6 rounded-card border border-line bg-surface p-4">
        <summary className="cursor-pointer text-base font-semibold">+ 新建公告 / 企鹅来信</summary>
        <div className="mt-4">
          <AnnouncementForm itemOptions={itemOptions} />
        </div>
      </details>

      <div className="grid gap-4 lg:grid-cols-2">
        {announcements.map((ann) => {
          const title = ann.title_i18n.zh || ann.title_i18n.en || ann.id;
          return (
            <article key={ann.id} className="rounded-card border border-line bg-surface p-4">
              <div className="mb-3 flex items-start justify-between gap-2">
                <div>
                  <p className="text-xs text-mute">
                    {kindLabels[ann.kind] || ann.kind} · 附赠 {formatNumber(ann.gift_fish)} 小鱼干
                    {ann.gift_item_id ? ` + ${ann.gift_item_id}` : ""}
                  </p>
                  <h2 className="text-lg font-semibold">{title}</h2>
                </div>
                <form action={deleteAnnouncementAction}>
                  <input type="hidden" name="id" value={ann.id} />
                  <SubmitButton
                    variant="danger"
                    pendingText="删除中..."
                    confirmMessage={`确认删除公告「${title}」？`}
                  >
                    删除
                  </SubmitButton>
                </form>
              </div>
              <AnnouncementForm announcement={ann} itemOptions={itemOptions} />
            </article>
          );
        })}
      </div>
    </Shell>
  );
}

function AnnouncementForm({
  announcement,
  itemOptions,
}: {
  announcement?: Announcement;
  itemOptions: Array<{ id: string; label: string }>;
}) {
  const isNew = !announcement;
  const filledLocales = countFilledLocales(announcement?.title_i18n);

  return (
    <form action={saveAnnouncementAction} className="space-y-3">
      <input type="hidden" name="id" value={announcement?.id || ""} />
      {isNew ? <IdempotencyKeyField /> : null}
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
          附赠道具（可选）
          <select name="gift_item_id" defaultValue={announcement?.gift_item_id || ""}>
            <option value="">不附赠道具</option>
            {itemOptions.map((opt) => (
              <option key={opt.id} value={opt.id}>
                {opt.label}
              </option>
            ))}
          </select>
        </label>
      </div>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          开始时间（本地时区）
          <LocalDateTimeInput name="starts_at" defaultValue={announcement?.starts_at ?? null} />
        </label>
        <label className="text-sm">
          结束时间（本地时区）
          <LocalDateTimeInput name="ends_at" defaultValue={announcement?.ends_at ?? null} />
        </label>
        <label className="text-sm">
          最低版本（可选）
          <input name="min_app_version" defaultValue={announcement?.min_app_version || ""} placeholder="2.2.0" />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={announcement?.is_active ?? true} />
        生效中
      </label>
      <details open={isNew} className="rounded-2xl border border-line p-3">
        <LocaleSummary label={isNew ? "多语言标题与正文（必填 en / zh）" : "多语言标题与正文"} filledCount={filledLocales} />
        <div className="mt-2 space-y-3">
          {LOCALES.map((locale) => {
            const mustFill = isNew && (locale === "en" || locale === "zh");
            return (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 ({locale}){mustFill ? " *" : ""}
                  <input
                    name={`title_${locale}`}
                    defaultValue={announcement?.title_i18n[locale] || ""}
                    required={mustFill}
                  />
                </label>
                <label className="text-sm">
                  正文 ({locale}){mustFill ? " *" : ""}
                  <textarea
                    name={`body_${locale}`}
                    rows={3}
                    defaultValue={announcement?.body_i18n[locale] || ""}
                    required={mustFill}
                  />
                </label>
              </div>
            );
          })}
        </div>
      </details>
      <SubmitButton pendingText={isNew ? "发布中..." : "保存中..."}>
        {announcement ? "保存公告" : "发布公告"}
      </SubmitButton>
    </form>
  );
}
