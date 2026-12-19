import Link from "next/link";
import { deleteEventAction, saveEventAction, toggleEntityAction } from "@/app/actions";
import { Drawer } from "@/components/Drawer";
import { EntityForm } from "@/components/EntityForm";
import { LocalDateTimeInput } from "@/components/FormControls";
import { LocaleFields } from "@/components/FormFields";
import { DeleteButton, QuickToggle } from "@/components/RowActions";
import { SearchInput } from "@/components/SearchInput";
import { Shell } from "@/components/Shell";
import { TierEditor } from "@/components/TierEditor";
import {
  EmptyRow,
  Field,
  FilterTabs,
  FormSection,
  LocaleBadge,
  PageHeader,
  PrimaryLink,
  StatusBadge,
  SwitchField,
  TableCard,
} from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { listEvents, listShopItems } from "@/lib/backend";
import { formatDateTime, relativeTime, windowStatus, type LiveStatus } from "@/lib/status";
import { displayTitle, type SeasonalEvent } from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

const DEFAULT_TIERS = [
  { tier: 1, points_required: 30, free_reward_fish: 20, free_reward_item_id: null, pro_reward_fish: 40, pro_reward_item_id: null },
];

const VIEWS = [
  { key: "all", label: "全部" },
  { key: "live", label: "进行中" },
  { key: "scheduled", label: "未开始" },
  { key: "ended", label: "已结束" },
  { key: "off", label: "已停用" },
] as const;

function eventStatus(ev: SeasonalEvent, now: number): LiveStatus {
  return windowStatus(ev.is_active, ev.available_from, ev.available_until, now);
}

export default async function EventsPage({ searchParams }: { searchParams: Promise<QueryParams> }) {
  await requireAdminSession();
  const params = await searchParams;
  const now = Date.now();
  const view = params.status || "all";
  const query = params.q || "";
  const [allEvents, items] = await Promise.all([listEvents(), listShopItems()]);
  const itemOptions = items.map((i) => ({ id: i.id, label: `${displayTitle(i.title_i18n, i.id)}（${i.id}）` }));

  const scoped = allEvents.filter((ev) => matchesQuery(query, ev.id, ev.slug, ev.title_i18n.zh, ev.title_i18n.en));
  const events = scoped.filter((ev) => view === "all" || eventStatus(ev, now) === view);
  const editing = params.edit ? allEvents.find((ev) => ev.id === params.edit) : undefined;
  const creating = params.new === "1";
  const closeHref = buildHref("/events", params);

  return (
    <Shell>
      <PageHeader
        title="季节活动"
        actions={<PrimaryLink href={buildHref("/events", params, { new: "1" })}>新建活动</PrimaryLink>}
      />

      <TableCard
        tabs={
          <FilterTabs
            tabs={VIEWS.map((v) => ({
              key: v.key,
              label: v.label,
              count: v.key === "all" ? scoped.length : scoped.filter((ev) => eventStatus(ev, now) === v.key).length,
              href: buildHref("/events", params, { status: v.key === "all" ? undefined : v.key }),
              active: view === v.key,
            }))}
          />
        }
        toolbar={
          <div className="ml-auto w-full sm:w-auto">
            <SearchInput placeholder="搜索名称 / ID / slug" />
          </div>
        }
      >
        <table className="data-table min-w-[820px]">
          <thead>
            <tr>
              <th>活动</th>
              <th>状态</th>
              <th>开始</th>
              <th>结束</th>
              <th className="text-right">阶梯数</th>
              <th>语种</th>
              <th>启用</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {events.map((ev) => {
              const status = eventStatus(ev, now);
              const editHref = buildHref("/events", params, { edit: ev.id });
              return (
                <tr key={ev.id} className={`row-link ${editing?.id === ev.id ? "row-active" : ""}`}>
                  <td>
                    <Link href={editHref} scroll={false} className="block hover:underline">
                      <span className="font-semibold">{displayTitle(ev.title_i18n, ev.id)}</span>
                      <span className="mt-0.5 block font-mono text-xs text-mute">{ev.slug}</span>
                    </Link>
                  </td>
                  <td>
                    <StatusBadge status={status} />
                    {status === "scheduled" ? (
                      <span className="mt-1 block text-xs text-mute">{relativeTime(ev.available_from, now)}开始</span>
                    ) : status === "live" ? (
                      <span className="mt-1 block text-xs text-mute">{relativeTime(ev.available_until, now)}结束</span>
                    ) : null}
                  </td>
                  <td className="whitespace-nowrap text-mute">{formatDateTime(ev.available_from)}</td>
                  <td className="whitespace-nowrap text-mute">{formatDateTime(ev.available_until)}</td>
                  <td className="text-right tabular-nums">{Array.isArray(ev.tiers) ? ev.tiers.length : 0}</td>
                  <td>
                    <LocaleBadge i18n={ev.title_i18n} />
                  </td>
                  <td>
                    <QuickToggle action={toggleEntityAction} entity="event" id={ev.id} checked={ev.is_active} onLabel="启用" offLabel="停用" />
                  </td>
                  <td className="text-right">
                    <Link href={editHref} scroll={false} className="text-sm font-semibold text-lavender hover:underline">
                      编辑
                    </Link>
                  </td>
                </tr>
              );
            })}
            {events.length === 0 ? <EmptyRow colSpan={8}>没有符合条件的活动</EmptyRow> : null}
          </tbody>
        </table>
      </TableCard>

      {editing || creating ? (
        <Drawer
          title={editing ? displayTitle(editing.title_i18n, editing.id) : "新建季节活动"}
          subtitle={editing?.id}
          closeHref={closeHref}
          width="lg"
        >
          <EventForm key={editing?.id ?? "new"} event={editing} itemOptions={itemOptions} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function EventForm({
  event,
  itemOptions,
  closeHref,
}: {
  event?: SeasonalEvent;
  itemOptions: Array<{ id: string; label: string }>;
  closeHref: string;
}) {
  const isNew = !event;
  return (
    <EntityForm
      mode="drawer"
      action={saveEventAction}
      submitLabel={isNew ? "创建活动" : "保存"}
      successMessage={isNew ? "活动已创建" : "活动已保存"}
      successHref={closeHref}
      footerStart={
        event ? (
          <DeleteButton
            action={deleteEventAction}
            fields={{ id: event.id }}
            title={`删除活动「${displayTitle(event.title_i18n, event.id)}」？`}
            message="删除后将级联清空全服玩家在该活动下的进度数据，且不可恢复。"
          />
        ) : null
      }
    >
      {isNew ? <input type="hidden" name="is_new" value="1" /> : null}
      <FormSection title="基本信息">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="活动 ID" hint={isNew ? "创建后不可修改" : undefined}>
            <input name="id" defaultValue={event?.id ?? ""} readOnly={!isNew} required placeholder="evt_winter_hotpot_s2" />
          </Field>
          <Field label="Slug">
            <input name="slug" defaultValue={event?.slug ?? ""} required placeholder="winter-hotpot" />
          </Field>
          <Field label="徽章资源键" className="sm:col-span-2">
            <input name="badge_asset_key" defaultValue={event?.badge_asset_key ?? "stk_ui_event_lantern"} />
          </Field>
        </div>
      </FormSection>

      <FormSection title="活动时间">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="开始时间（本地时区）">
            <LocalDateTimeInput name="available_from" defaultValue={event?.available_from ?? null} required />
          </Field>
          <Field label="结束时间（本地时区）">
            <LocalDateTimeInput name="available_until" defaultValue={event?.available_until ?? null} required />
          </Field>
        </div>
        <SwitchField name="is_active" label="启用活动" defaultChecked={event?.is_active ?? true} />
      </FormSection>

      <FormSection title="奖励阶梯">
        <TierEditor name="tiers" initial={event?.tiers ?? DEFAULT_TIERS} itemOptions={itemOptions} />
      </FormSection>

      <FormSection title="多语言文案">
        <LocaleFields
          required={isNew ? ["zh", "en"] : []}
          fields={[
            { prefix: "title", label: "标题", values: event?.title_i18n ?? {}, primary: true },
            { prefix: "desc", label: "说明", values: event?.description_i18n ?? {}, multiline: true, rows: 3 },
          ]}
        />
      </FormSection>
    </EntityForm>
  );
}
