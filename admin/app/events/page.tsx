import { deleteEventAction, saveEventAction } from "@/app/actions";
import { LocalDateTimeInput, SubmitButton } from "@/components/FormControls";
import { Banner, LocaleSummary, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { listEvents } from "@/lib/backend";
import { countFilledLocales, LOCALES, type SeasonalEvent } from "@/lib/types";

const DEFAULT_EVENT_TIERS = [
  {
    tier: 1,
    points_required: 30,
    free_reward_fish: 20,
    free_reward_item_id: null,
    pro_reward_fish: 40,
    pro_reward_item_id: null,
  },
];

export default async function EventsPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const events = await listEvents();

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">季节活动</h1>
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
        {events.map((ev) => {
          const title = ev.title_i18n.zh || ev.title_i18n.en || ev.id;
          return (
            <article key={ev.id} className="rounded-card border border-line bg-surface p-4">
              <div className="mb-3 flex items-start justify-between gap-2">
                <div>
                  <p className="text-xs text-mute">
                    {ev.id} · {ev.slug} · {ev.is_active ? "已启用" : "已停用"}
                  </p>
                  <h2 className="text-lg font-semibold">{title}</h2>
                </div>
                <form action={deleteEventAction}>
                  <input type="hidden" name="id" value={ev.id} />
                  <SubmitButton
                    variant="danger"
                    pendingText="删除中..."
                    confirmMessage={`确认删除季节活动「${title} (${ev.id})」？删除后将级联清空全服玩家在该活动下的进度数据，且不可恢复！`}
                  >
                    删除
                  </SubmitButton>
                </form>
              </div>
              <EventForm event={ev} />
            </article>
          );
        })}
      </div>
    </Shell>
  );
}

function EventForm({ event }: { event?: SeasonalEvent }) {
  const isNew = !event;
  const filledLocales = countFilledLocales(event?.title_i18n);

  return (
    <form action={saveEventAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          活动 ID
          <input
            name="id"
            defaultValue={event?.id || ""}
            readOnly={!isNew}
            required
            placeholder="evt_winter_hotpot_s2"
          />
        </label>
        <label className="text-sm">
          Slug
          <input name="slug" defaultValue={event?.slug || ""} required placeholder="winter-hotpot" />
        </label>
      </div>
      <label className="block text-sm">
        徽章资源键 (badge_asset_key)
        <input name="badge_asset_key" defaultValue={event?.badge_asset_key || "stk_ui_event_lantern"} />
      </label>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          开始时间（本地时区）
          <LocalDateTimeInput name="available_from" defaultValue={event?.available_from ?? null} required />
        </label>
        <label className="text-sm">
          结束时间（本地时区）
          <LocalDateTimeInput name="available_until" defaultValue={event?.available_until ?? null} required />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={event?.is_active ?? true} />
        启用活动
      </label>
      <label className="block text-sm">
        奖励阶梯 JSON 数组 (tiers)
        <textarea
          name="tiers"
          rows={5}
          className="font-mono text-xs"
          defaultValue={JSON.stringify(event?.tiers ?? DEFAULT_EVENT_TIERS, null, 2)}
        />
      </label>
      <details open={isNew} className="rounded-2xl border border-line p-3">
        <LocaleSummary label={isNew ? "多语言标题与说明（必填 en / zh）" : "多语言标题与说明"} filledCount={filledLocales} />
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => {
            const mustFill = isNew && (locale === "en" || locale === "zh");
            return (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 ({locale}){mustFill ? " *" : ""}
                  <input
                    name={`title_${locale}`}
                    defaultValue={event?.title_i18n[locale] || ""}
                    required={mustFill}
                  />
                </label>
                <label className="text-sm">
                  说明 ({locale})
                  <input name={`desc_${locale}`} defaultValue={event?.description_i18n[locale] || ""} />
                </label>
              </div>
            );
          })}
        </div>
      </details>
      <SubmitButton pendingText="保存中...">{event ? "保存活动" : "创建活动"}</SubmitButton>
    </form>
  );
}
