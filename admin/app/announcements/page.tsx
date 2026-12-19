import Link from "next/link";
import { deleteAnnouncementAction, saveAnnouncementAction, toggleEntityAction } from "@/app/actions";
import { Drawer } from "@/components/Drawer";
import { EntityForm } from "@/components/EntityForm";
import { LocalDateTimeInput } from "@/components/FormControls";
import { LocaleFields } from "@/components/FormFields";
import { DeleteButton, QuickToggle } from "@/components/RowActions";
import { SearchInput } from "@/components/SearchInput";
import { Shell } from "@/components/Shell";
import {
  Badge,
  Chips,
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
import { listAnnouncements, listShopItems } from "@/lib/backend";
import { formatRange, windowStatus, type LiveStatus } from "@/lib/status";
import { displayTitle, formatNumber, type Announcement } from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

const KIND_LABELS: Record<string, string> = {
  penguin_letter: "企鹅来信",
  announcement: "系统公告",
  compensation: "补偿信件",
};

const VIEWS = [
  { key: "all", label: "全部" },
  { key: "live", label: "生效中" },
  { key: "scheduled", label: "未开始" },
  { key: "ended", label: "已结束" },
  { key: "off", label: "已停用" },
] as const;

const STATUS_LABELS: Partial<Record<LiveStatus, string>> = { live: "生效中" };

function annStatus(ann: Announcement, now: number): LiveStatus {
  return windowStatus(ann.is_active, ann.starts_at, ann.ends_at, now);
}

export default async function AnnouncementsPage({ searchParams }: { searchParams: Promise<QueryParams> }) {
  await requireAdminSession();
  const params = await searchParams;
  const now = Date.now();
  const view = params.status || "all";
  const kind = params.kind || "all";
  const query = params.q || "";
  const [all, items] = await Promise.all([listAnnouncements(), listShopItems()]);
  const itemOptions = items.map((i) => ({ id: i.id, label: `${displayTitle(i.title_i18n, i.id)}（${i.id}）` }));
  const itemNames = new Map(items.map((i) => [i.id, displayTitle(i.title_i18n, i.id)]));

  const scoped = all.filter(
    (ann) =>
      (kind === "all" || ann.kind === kind) &&
      matchesQuery(query, ann.id, ann.title_i18n.zh, ann.title_i18n.en, ann.body_i18n.zh)
  );
  const rows = scoped.filter((ann) => view === "all" || annStatus(ann, now) === view);
  const editing = params.edit ? all.find((ann) => ann.id === params.edit) : undefined;
  const creating = params.new === "1";
  const closeHref = buildHref("/announcements", params);

  return (
    <Shell>
      <PageHeader
        title="公告与来信"
        actions={<PrimaryLink href={buildHref("/announcements", params, { new: "1" })}>新建公告</PrimaryLink>}
      />

      <TableCard
        tabs={
          <FilterTabs
            tabs={VIEWS.map((v) => ({
              key: v.key,
              label: v.label,
              count: v.key === "all" ? scoped.length : scoped.filter((a) => annStatus(a, now) === v.key).length,
              href: buildHref("/announcements", params, { status: v.key === "all" ? undefined : v.key }),
              active: view === v.key,
            }))}
          />
        }
        toolbar={
          <>
            <Chips
              chips={[
                { key: "all", label: "全部类型", href: buildHref("/announcements", params, { kind: undefined }), active: kind === "all" },
                ...Object.entries(KIND_LABELS).map(([k, label]) => ({
                  key: k,
                  label,
                  href: buildHref("/announcements", params, { kind: k }),
                  active: kind === k,
                })),
              ]}
            />
            <div className="ml-auto w-full sm:w-auto">
              <SearchInput placeholder="搜索标题 / 正文" />
            </div>
          </>
        }
      >
        <table className="data-table min-w-[820px]">
          <thead>
            <tr>
              <th>标题</th>
              <th>类型</th>
              <th>状态</th>
              <th>投放时间</th>
              <th>附件</th>
              <th>语种</th>
              <th>生效</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {rows.map((ann) => {
              const editHref = buildHref("/announcements", params, { edit: ann.id });
              const gifts = [
                ann.gift_fish > 0 ? `${formatNumber(ann.gift_fish)} 小鱼干` : "",
                ann.gift_item_id ? itemNames.get(ann.gift_item_id) || ann.gift_item_id : "",
              ].filter(Boolean);
              return (
                <tr key={ann.id} className={`row-link ${editing?.id === ann.id ? "row-active" : ""}`}>
                  <td className="max-w-[280px]">
                    <Link href={editHref} scroll={false} className="block hover:underline">
                      <span className="block truncate font-semibold">{displayTitle(ann.title_i18n, ann.id)}</span>
                      <span className="mt-0.5 block truncate text-xs text-mute">{ann.body_i18n.zh || ann.body_i18n.en || ""}</span>
                    </Link>
                  </td>
                  <td>
                    <Badge tone={ann.kind === "compensation" ? "amber" : ann.kind === "penguin_letter" ? "purple" : "blue"}>
                      {KIND_LABELS[ann.kind] || ann.kind}
                    </Badge>
                  </td>
                  <td>
                    <StatusBadge status={annStatus(ann, now)} labels={STATUS_LABELS} />
                  </td>
                  <td className="whitespace-nowrap text-mute">
                    {formatRange(ann.starts_at, ann.ends_at)}
                    {ann.min_app_version ? <span className="block text-xs">≥ v{ann.min_app_version}</span> : null}
                  </td>
                  <td className="text-mute">{gifts.length ? gifts.join(" + ") : "—"}</td>
                  <td>
                    <LocaleBadge i18n={ann.title_i18n} />
                  </td>
                  <td>
                    <QuickToggle
                      action={toggleEntityAction}
                      entity="announcement"
                      id={ann.id}
                      checked={ann.is_active}
                      onLabel="启用"
                      offLabel="停用"
                    />
                  </td>
                  <td className="text-right">
                    <Link href={editHref} scroll={false} className="text-sm font-semibold text-lavender hover:underline">
                      编辑
                    </Link>
                  </td>
                </tr>
              );
            })}
            {rows.length === 0 ? <EmptyRow colSpan={8}>没有符合条件的公告</EmptyRow> : null}
          </tbody>
        </table>
      </TableCard>

      {editing || creating ? (
        <Drawer title={editing ? displayTitle(editing.title_i18n, "公告") : "新建公告 / 企鹅来信"} closeHref={closeHref}>
          <AnnouncementForm key={editing?.id ?? "new"} announcement={editing} itemOptions={itemOptions} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function AnnouncementForm({
  announcement,
  itemOptions,
  closeHref,
}: {
  announcement?: Announcement;
  itemOptions: Array<{ id: string; label: string }>;
  closeHref: string;
}) {
  const isNew = !announcement;
  return (
    <EntityForm
      mode="drawer"
      action={saveAnnouncementAction}
      submitLabel={isNew ? "发布" : "保存"}
      pendingLabel={isNew ? "发布中…" : "保存中…"}
      successMessage={isNew ? "公告已发布" : "公告已保存"}
      successHref={closeHref}
      idempotent={isNew}
      confirm={
        isNew
          ? { title: "确认发布公告？", message: "发布后将按投放时间向符合版本条件的用户下发，附件奖励可被领取。", confirmLabel: "发布" }
          : undefined
      }
      footerStart={
        announcement ? (
          <DeleteButton
            action={deleteAnnouncementAction}
            fields={{ id: announcement.id }}
            title={`删除公告「${displayTitle(announcement.title_i18n, "公告")}」？`}
            message="删除后用户邮箱中将不再显示该公告。"
          />
        ) : null
      }
    >
      <input type="hidden" name="id" value={announcement?.id ?? ""} />
      <FormSection title="投放设置">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="类型">
            <select name="kind" defaultValue={announcement?.kind ?? "penguin_letter"}>
              {Object.entries(KIND_LABELS).map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </Field>
          <Field label="最低客户端版本" hint="留空表示全部版本">
            <input name="min_app_version" defaultValue={announcement?.min_app_version ?? ""} placeholder="2.2.2" />
          </Field>
          <Field label="开始时间（本地时区）" hint="留空表示立即">
            <LocalDateTimeInput name="starts_at" defaultValue={announcement?.starts_at ?? null} required={false} />
          </Field>
          <Field label="结束时间（本地时区）" hint="留空表示长期">
            <LocalDateTimeInput name="ends_at" defaultValue={announcement?.ends_at ?? null} required={false} />
          </Field>
        </div>
        <SwitchField name="is_active" label="生效" defaultChecked={announcement?.is_active ?? true} />
      </FormSection>

      <FormSection title="附件奖励">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="附赠小鱼干">
            <input name="gift_fish" type="number" min={0} step={1} defaultValue={announcement?.gift_fish ?? 0} />
          </Field>
          <Field label="附赠道具">
            <select name="gift_item_id" defaultValue={announcement?.gift_item_id ?? ""}>
              <option value="">不附赠道具</option>
              {itemOptions.map((o) => (
                <option key={o.id} value={o.id}>
                  {o.label}
                </option>
              ))}
            </select>
          </Field>
        </div>
      </FormSection>

      <FormSection title="多语言文案">
        <LocaleFields
          required={isNew ? ["zh", "en"] : []}
          fields={[
            { prefix: "title", label: "标题", values: announcement?.title_i18n ?? {}, primary: true },
            { prefix: "body", label: "正文", values: announcement?.body_i18n ?? {}, multiline: true, rows: 6 },
          ]}
        />
      </FormSection>
    </EntityForm>
  );
}
