import { deleteEventAction, saveEventAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { listEvents } from "@/lib/backend";
import { LOCALES, type SeasonalEvent } from "@/lib/types";

export default async function EventsPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const events = await listEvents();

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">季节与主题活动</h1>
      <p className="mt-1 text-sm text-mute">配置限时主题活动时间窗口、主色调与免费 / Pro 双轨奖励阶梯。</p>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>

      <details className="mb-6 rounded-card border border-line bg-surface p-4">
        <summary className="cursor-pointer text-base font-semibold">+ 新增季节活动</summary>
        <div className="mt-4">
          <EventForm />
        </div>
      </details>

      <div className="grid gap-4 lg:grid-cols-2">
        {events.map((ev) => (
          <article key={ev.id} className="rounded-card border border-line bg-surface p-4">
            <div className="mb-3 flex items-start justify-between">
              <div>
                <p className="text-xs text-mute">
                  {ev.id} · {ev.slug}
                </p>
                <h2 className="text-lg font-semibold">{ev.title_i18n.zh || ev.title_i18n.en || ev.id}</h2>
              </div>
              <form action={deleteEventAction}>
                <input type="hidden" name="id" value={ev.id} />
                <button className="text-xs text-mute underline" type="submit">
                  删除
                </button>
              </form>
            </div>
            <EventForm event={ev} />
          </article>
        ))}
      </div>
    </Shell>
  );
}

function EventForm({ event }: { event?: SeasonalEvent }) {
  return (
    <form action={saveEventAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          活动 ID
          <input name="id" defaultValue={event?.id || ""} readOnly={Boolean(event)} required placeholder="winter_hotpot_2026" />
        </label>
        <label className="text-sm">
          Slug
          <input name="slug" defaultValue={event?.slug || ""} required placeholder="winter-hotpot" />
        </label>
      </div>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          主题色
          <input name="theme_color" defaultValue={event?.theme_color || "#9b8cc4"} />
        </label>
        <label className="text-sm">
          横幅资源键
          <input name="banner_asset_key" defaultValue={event?.banner_asset_key || ""} placeholder="stk_ui_event_banner" />
        </label>
      </div>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          开始时间
          <input name="starts_at" type="datetime-local" defaultValue={localValue(event?.starts_at ?? null)} required />
        </label>
        <label className="text-sm">
          结束时间
          <input name="ends_at" type="datetime-local" defaultValue={localValue(event?.ends_at ?? null)} required />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={event?.is_active ?? true} />
        启用活动
      </label>
      <label className="block text-sm">
        免费奖励阶梯 JSON (reward_tiers)
        <textarea name="reward_tiers" rows={2} defaultValue={JSON.stringify(event?.reward_tiers ?? [], null, 2)} />
      </label>
      <label className="block text-sm">
        Pro 奖励阶梯 JSON (pro_reward_tiers)
        <textarea name="pro_reward_tiers" rows={2} defaultValue={JSON.stringify(event?.pro_reward_tiers ?? [], null, 2)} />
      </label>
      <details>
        <summary className="cursor-pointer text-sm font-semibold">多语言标题与说明</summary>
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => (
            <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              <label className="text-sm">
                标题 {locale}
                <input name={`title_${locale}`} defaultValue={event?.title_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                说明 {locale}
                <input name={`desc_${locale}`} defaultValue={event?.description_i18n[locale] || ""} />
              </label>
            </div>
          ))}
        </div>
      </details>
      <button type="submit">{event ? "保存活动" : "创建活动"}</button>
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
