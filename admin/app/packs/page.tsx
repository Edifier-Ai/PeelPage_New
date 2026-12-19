import Link from "next/link";
import { savePack, toggleEntityAction, uploadCover } from "@/app/actions";
import { Drawer } from "@/components/Drawer";
import { EntityForm } from "@/components/EntityForm";
import { LocalDateTimeInput } from "@/components/FormControls";
import { LocaleFields } from "@/components/FormFields";
import { QuickToggle } from "@/components/RowActions";
import { SearchInput } from "@/components/SearchInput";
import { Shell } from "@/components/Shell";
import {
  Badge,
  EmptyRow,
  Field,
  FilterTabs,
  FormSection,
  LocaleBadge,
  PageHeader,
  StatusBadge,
  SwitchField,
  TableCard,
  Thumb,
} from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { listPackSales, listPacks } from "@/lib/backend";
import { formatRange, windowStatus, type LiveStatus } from "@/lib/status";
import { displayTitle, formatNumber, type Pack, type PackSalesStat } from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

const PACK_STATUS_LABELS: Partial<Record<LiveStatus, string>> = {
  live: "在售",
  scheduled: "待上架",
  ended: "已过期",
  off: "已下架",
};

const VIEWS = [
  { key: "all", label: "全部" },
  { key: "live", label: "在售" },
  { key: "scheduled", label: "待上架" },
  { key: "ended", label: "已过期" },
  { key: "off", label: "已下架" },
] as const;

function packStatus(pack: Pack, now: number): LiveStatus {
  return windowStatus(pack.status === "published", pack.available_from, pack.available_until, now);
}

export default async function PacksPage({ searchParams }: { searchParams: Promise<QueryParams> }) {
  await requireAdminSession();
  const params = await searchParams;
  const now = Date.now();
  const view = params.status || "all";
  const query = params.q || "";
  const [allPacks, sales] = await Promise.all([listPacks(), listPackSales()]);

  const scoped = allPacks.filter((pack) =>
    matchesQuery(query, pack.id, pack.slug, pack.category, pack.author_name, pack.title_i18n.zh, pack.title_i18n.en)
  );
  const packs = scoped.filter((pack) => view === "all" || packStatus(pack, now) === view);
  const editing = params.edit ? allPacks.find((pack) => pack.id === params.edit) : undefined;
  const closeHref = buildHref("/packs", params);

  return (
    <Shell>
      <PageHeader title="贴纸包" />

      <TableCard
        tabs={
          <FilterTabs
            tabs={VIEWS.map((v) => ({
              key: v.key,
              label: v.label,
              count: v.key === "all" ? scoped.length : scoped.filter((p) => packStatus(p, now) === v.key).length,
              href: buildHref("/packs", params, { status: v.key === "all" ? undefined : v.key }),
              active: view === v.key,
            }))}
          />
        }
        toolbar={
          <div className="ml-auto w-full sm:w-auto">
            <SearchInput placeholder="搜索名称 / slug / 画师" />
          </div>
        }
      >
        <table className="data-table min-w-[860px]">
          <thead>
            <tr>
              <th>贴纸包</th>
              <th>状态</th>
              <th className="text-right">普通价</th>
              <th className="text-right">Pro 价</th>
              <th>上架时间</th>
              <th className="text-right">获取次数</th>
              <th>语种</th>
              <th>在售</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {packs.map((pack) => {
              const stat: PackSalesStat | undefined = sales[pack.id];
              const editHref = buildHref("/packs", params, { edit: pack.id });
              return (
                <tr key={pack.id} className={`row-link ${editing?.id === pack.id ? "row-active" : ""}`}>
                  <td>
                    <Link href={editHref} scroll={false} className="flex items-center gap-3 hover:underline">
                      <Thumb src={pack.cover_image_url || undefined} label={`${pack.items.length}枚`} />
                      <span className="min-w-0">
                        <span className="flex items-center gap-1.5 font-semibold">
                          {displayTitle(pack.title_i18n, pack.slug)}
                          {pack.is_pro_exclusive ? <Badge tone="amber">Pro 专属</Badge> : null}
                        </span>
                        <span className="mt-0.5 block text-xs text-mute">
                          {pack.category} · {pack.author_name || "未署名"}
                        </span>
                      </span>
                    </Link>
                  </td>
                  <td>
                    <StatusBadge status={packStatus(pack, now)} labels={PACK_STATUS_LABELS} />
                  </td>
                  <td className="text-right tabular-nums">{formatNumber(pack.regular_price_fish)}</td>
                  <td className="text-right tabular-nums">{formatNumber(pack.pro_price_fish)}</td>
                  <td className="whitespace-nowrap text-mute">{formatRange(pack.available_from, pack.available_until)}</td>
                  <td className="text-right tabular-nums">
                    {formatNumber(stat?.purchase_count ?? 0)}
                    <span className="block text-xs text-mute">{formatNumber(stat?.total_fish ?? 0)} 小鱼干</span>
                  </td>
                  <td>
                    <LocaleBadge i18n={pack.title_i18n} />
                  </td>
                  <td>
                    <QuickToggle
                      action={toggleEntityAction}
                      entity="pack"
                      id={pack.id}
                      checked={pack.status === "published"}
                      onLabel="上架"
                      offLabel="下架"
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
            {packs.length === 0 ? <EmptyRow colSpan={9}>没有符合条件的贴纸包</EmptyRow> : null}
          </tbody>
        </table>
      </TableCard>

      {editing ? (
        <Drawer title={displayTitle(editing.title_i18n, editing.slug)} subtitle={`${editing.slug} · ${editing.id}`} closeHref={closeHref}>
          <PackForm key={editing.id} pack={editing} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function PackForm({ pack, closeHref }: { pack: Pack; closeHref: string }) {
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <EntityForm mode="drawer" action={savePack} submitLabel="保存" successMessage="贴纸包已保存" successHref={closeHref}>
        <input type="hidden" name="id" value={pack.id} />
        <FormSection title="售卖设置">
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="普通价（小鱼干）">
              <input name="regular" type="number" min={0} step={1} defaultValue={pack.regular_price_fish} required />
            </Field>
            <Field label="Pro 价（小鱼干）">
              <input name="pro" type="number" min={0} step={1} defaultValue={pack.pro_price_fish} required />
            </Field>
            <Field label="上架状态">
              <select name="status" defaultValue={pack.status}>
                <option value="published">在售</option>
                <option value="draft">下架</option>
              </select>
            </Field>
            <Field label="排序" hint="数值越小越靠前">
              <input name="sort_order" type="number" step={1} defaultValue={pack.sort_order} />
            </Field>
            <Field label="开始上架（本地时区）" hint="留空表示立即">
              <LocalDateTimeInput name="available_from" defaultValue={pack.available_from} required={false} />
            </Field>
            <Field label="结束上架（本地时区）" hint="留空表示长期">
              <LocalDateTimeInput name="available_until" defaultValue={pack.available_until} required={false} />
            </Field>
          </div>
          <SwitchField name="exclusive" label="仅限 Pro 会员获取" defaultChecked={pack.is_pro_exclusive} />
        </FormSection>

        <FormSection title="创作者">
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="创作者名称">
              <input name="author_name" defaultValue={pack.author_name} placeholder="PeelPage Studio" />
            </Field>
            <Field label="创作者主页">
              <input name="author_url" type="url" defaultValue={pack.author_url} placeholder="https://..." />
            </Field>
          </div>
        </FormSection>

        <FormSection title="多语言文案">
          <LocaleFields
            fields={[
              { prefix: "title", label: "标题", values: pack.title_i18n, primary: true },
              { prefix: "desc", label: "说明", values: pack.description_i18n, multiline: true, rows: 2 },
            ]}
          />
        </FormSection>

        <FormSection title={`包含贴纸（${pack.items.length}）`}>
          <div className="flex flex-wrap gap-1.5">
            {pack.items.map((item) => (
              <span key={item.item_key} className="rounded-md bg-elevated px-2 py-0.5 font-mono text-xs text-mute">
                {item.item_key}
              </span>
            ))}
          </div>
        </FormSection>
      </EntityForm>
      <div className="border-t border-line bg-elevated/30 px-5 py-4">
        <EntityForm
          mode="inline"
          action={uploadCover}
          submitLabel="上传封面"
          pendingLabel="上传中…"
          successMessage="封面已更新"
          hotkey={false}
          resetOnSuccess
        >
          <input type="hidden" name="id" value={pack.id} />
          <div className="flex items-center gap-3">
            <Thumb src={pack.cover_image_url || undefined} label="封面" />
            <Field label="自定义封面（PNG / JPEG / WebP，≤ 5MB）" className="min-w-0 flex-1">
              <input name="file" type="file" accept="image/png,image/webp,image/jpeg" required />
            </Field>
          </div>
        </EntityForm>
      </div>
    </div>
  );
}
