import Link from "next/link";
import {
  deletePackAction,
  deleteStickerItemAction,
  savePack,
  saveStickerItemAction,
  toggleEntityAction,
  uploadCover,
} from "@/app/actions";
import { Drawer } from "@/components/Drawer";
import { EntityForm } from "@/components/EntityForm";
import { LocalDateTimeInput } from "@/components/FormControls";
import { LocaleFields } from "@/components/FormFields";
import { DeleteButton, QuickToggle } from "@/components/RowActions";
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
  PrimaryLink,
  StatusBadge,
  SwitchField,
  TableCard,
  Thumb,
} from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { listPackSales, listPacks } from "@/lib/backend";
import { formatRange, formatShortDate, isSaleActive, windowStatus, type LiveStatus } from "@/lib/status";
import {
  displayTitle,
  formatNumber,
  PACK_CATEGORIES,
  PACK_CATEGORY_LABELS,
  type Pack,
  type PackCategory,
  type PackSalesStat,
} from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

const PACK_STATUS_LABELS: Partial<Record<LiveStatus, string>> = {
  live: "在售",
  scheduled: "待上架",
  ended: "已过期",
  off: "已下架",
};

const BADGE_OPTIONS = [
  { value: "", label: "无标签" },
  { value: "free", label: "免费 (free)" },
  { value: "new", label: "新品 (new)" },
  { value: "hot", label: "热门 (hot)" },
  { value: "pro_gift", label: "Pro 赠礼 (pro_gift)" },
] as const;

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
  const creating = params.new === "1";
  const closeHref = buildHref("/packs", params);

  return (
    <Shell>
      <PageHeader
        title="贴纸包"
        actions={<PrimaryLink href={buildHref("/packs", params, { new: "1" })}>新建贴纸包</PrimaryLink>}
      />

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
              const thumbSrc =
                pack.cover_image_url ||
                pack.items[0]?.thumbnail_url ||
                pack.items[0]?.image_url ||
                undefined;
              const sale = isSaleActive(
                { sale_price_fish: pack.sale_price_fish ?? null, sale_until: pack.sale_until ?? null },
                now
              );
              return (
                <tr key={pack.id} className={`row-link ${editing?.id === pack.id ? "row-active" : ""}`}>
                  <td>
                    <Link href={editHref} scroll={false} className="flex items-center gap-3 hover:underline">
                      <Thumb src={thumbSrc} label={`${pack.items.length}枚`} />
                      <span className="min-w-0">
                        <span className="flex items-center gap-1.5 font-semibold">
                          {displayTitle(pack.title_i18n, pack.slug)}
                          {pack.is_pro_exclusive ? <Badge tone="amber">Pro 专属</Badge> : null}
                          {sale ? (
                            <Badge tone="red">
                              促销 {formatNumber(pack.sale_price_fish ?? 0)} · 至 {formatShortDate(pack.sale_until)}
                            </Badge>
                          ) : null}
                        </span>
                        <span className="mt-0.5 block text-xs text-mute">
                          {PACK_CATEGORY_LABELS[pack.category as PackCategory] || pack.category} · {pack.items.length} 枚 ·{" "}
                          {pack.author_name || "未署名"}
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

      {editing || creating ? (
        <Drawer
          title={editing ? displayTitle(editing.title_i18n, editing.slug) : "新建贴纸包"}
          subtitle={editing ? `${editing.slug} · ${editing.id}` : "创建后即可上传封面与单枚贴纸素材（经 R2 下发）"}
          closeHref={closeHref}
          width="lg"
        >
          <PackForm key={editing?.id ?? "new"} pack={editing} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function PackForm({ pack, closeHref }: { pack?: Pack; closeHref: string }) {
  const isNew = !pack;
  const nextSortOrder = pack
    ? pack.items.reduce((max, item) => Math.max(max, item.sort_order), -1) + 1
    : 0;

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <EntityForm
        mode="drawer"
        action={savePack}
        submitLabel={isNew ? "创建贴纸包" : "保存"}
        successMessage={isNew ? "贴纸包已创建" : "贴纸包已保存"}
        successHref={closeHref}
        footerStart={
          pack ? (
            <DeleteButton
              action={deletePackAction}
              fields={{ id: pack.id }}
              title={`删除贴纸包「${displayTitle(pack.title_i18n, pack.slug)}」？`}
              message="若已有用户拥有该贴纸包，删除会被数据库外键拦截。"
            />
          ) : null
        }
      >
        {isNew ? <input type="hidden" name="is_new" value="1" /> : <input type="hidden" name="id" value={pack.id} />}
        <FormSection title="基本信息与售卖">
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="Slug" hint={isNew ? "创建后不可修改" : undefined}>
              <input
                name="slug"
                defaultValue={pack?.slug ?? ""}
                readOnly={!isNew}
                required
                placeholder="new_year_2027_eve"
              />
            </Field>
            <Field label="分类">
              <select name="category" defaultValue={pack?.category ?? "sticker_pack"}>
                {PACK_CATEGORIES.map((c) => (
                  <option key={c} value={c}>
                    {PACK_CATEGORY_LABELS[c]}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="普通价（小鱼干）">
              <input name="regular" type="number" min={0} step={1} defaultValue={pack?.regular_price_fish ?? 240} required />
            </Field>
            <Field label="Pro 价（小鱼干）">
              <input name="pro" type="number" min={0} step={1} defaultValue={pack?.pro_price_fish ?? 180} required />
            </Field>
            <Field label="促销价（小鱼干）" hint="留空表示不促销">
              <input
                name="sale_price_fish"
                type="number"
                min={0}
                step={1}
                defaultValue={pack?.sale_price_fish ?? ""}
                placeholder="不促销"
              />
            </Field>
            <Field label="促销截止（本地时区）">
              <LocalDateTimeInput name="sale_until" defaultValue={pack?.sale_until ?? null} required={false} />
            </Field>
            <Field label="上架状态">
              <select name="status" defaultValue={pack?.status ?? "published"}>
                <option value="published">在售</option>
                <option value="draft">下架</option>
              </select>
            </Field>
            <Field label="角标标签">
              <select name="badge_tag" defaultValue={pack?.badge_tag ?? ""}>
                {BADGE_OPTIONS.map((opt) => (
                  <option key={opt.value} value={opt.value}>
                    {opt.label}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="排序" hint="数值越小越靠前">
              <input name="sort_order" type="number" step={1} defaultValue={pack?.sort_order ?? 100} />
            </Field>
            <div />
            <Field label="开始上架（本地时区）" hint="留空表示立即">
              <LocalDateTimeInput name="available_from" defaultValue={pack?.available_from ?? null} required={false} />
            </Field>
            <Field label="结束上架（本地时区）" hint="留空表示长期">
              <LocalDateTimeInput name="available_until" defaultValue={pack?.available_until ?? null} required={false} />
            </Field>
          </div>
          <SwitchField name="exclusive" label="仅限 Pro 会员获取" defaultChecked={pack?.is_pro_exclusive ?? false} />
        </FormSection>

        <FormSection title="创作者">
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="创作者名称">
              <input name="author_name" defaultValue={pack?.author_name ?? "PeelPage Studio"} placeholder="PeelPage Studio" />
            </Field>
            <Field label="创作者主页">
              <input name="author_url" type="url" defaultValue={pack?.author_url ?? ""} placeholder="https://..." />
            </Field>
          </div>
        </FormSection>

        <FormSection title="多语言文案">
          <LocaleFields
            required={isNew ? ["zh", "en"] : []}
            fields={[
              { prefix: "title", label: "标题", values: pack?.title_i18n ?? {}, primary: true },
              { prefix: "desc", label: "说明", values: pack?.description_i18n ?? {}, multiline: true, rows: 2 },
            ]}
          />
        </FormSection>
      </EntityForm>

      {pack ? (
        <div className="space-y-4 border-t border-line bg-elevated/30 px-5 py-4">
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
              <Field label="自定义封面（PNG / JPEG / WebP，≤ 5MB，经 R2 直链下发）" className="min-w-0 flex-1">
                <input name="file" type="file" accept="image/png,image/webp,image/jpeg" required />
              </Field>
            </div>
          </EntityForm>

          <div className="space-y-2 border-t border-line pt-4">
            <p className="text-xs font-semibold text-mute">包含贴纸（{pack.items.length} 枚 · 资源版本 v{pack.asset_version ?? 1}）</p>
            {pack.items.length > 0 ? (
              <div className="space-y-2">
                {pack.items.map((item) => (
                  <div
                    key={item.item_key}
                    className="flex flex-wrap items-center gap-3 rounded-xl border border-line bg-surface px-3 py-2"
                  >
                    <Thumb src={item.thumbnail_url || item.image_url || undefined} label={item.item_key.slice(-6)} />
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-mono text-xs font-semibold">{item.item_key}</p>
                      <p className="truncate text-xs text-mute">
                        排序 {item.sort_order} · {item.image_url ? "已配置远端素材" : "本地打包素材"}
                      </p>
                    </div>
                    <EntityForm
                      mode="inline"
                      action={saveStickerItemAction}
                      submitLabel="替换图"
                      pendingLabel="上传中…"
                      successMessage={`已更新 ${item.item_key}`}
                      hotkey={false}
                      resetOnSuccess
                    >
                      <input type="hidden" name="pack_id" value={pack.id} />
                      <input type="hidden" name="item_key" value={item.item_key} />
                      <input type="hidden" name="sort_order" value={item.sort_order} />
                      {item.is_mood_eligible ? <input type="hidden" name="is_mood_eligible" value="on" /> : null}
                      <input
                        name="file"
                        type="file"
                        accept="image/png,image/webp,image/jpeg"
                        required
                        className="max-w-[160px] text-xs"
                      />
                    </EntityForm>
                    <DeleteButton
                      action={deleteStickerItemAction}
                      fields={{ pack_id: pack.id, item_key: item.item_key }}
                      title={`删除贴纸「${item.item_key}」？`}
                      message="删除后该贴纸将从贴纸包目录中移除。"
                      label="删除"
                      keepOpen
                    />
                  </div>
                ))}
              </div>
            ) : (
              <p className="text-xs text-mute">暂无贴纸元素，请在下方上传添加。</p>
            )}

            <div className="rounded-xl border border-dashed border-line bg-surface/60 p-3">
              <p className="mb-2 text-xs font-semibold">新增贴纸元素（上传透明 PNG 至 R2）</p>
              <EntityForm
                mode="inline"
                action={saveStickerItemAction}
                submitLabel="添加并上传"
                pendingLabel="上传中…"
                successMessage="贴纸元素已添加"
                hotkey={false}
                resetOnSuccess
              >
                <input type="hidden" name="pack_id" value={pack.id} />
                <div className="grid w-full gap-2 sm:grid-cols-3">
                  <Field label="资源键 (item_key)">
                    <input name="item_key" required placeholder="stk_ny27_sparkler" />
                  </Field>
                  <Field label="排序">
                    <input name="sort_order" type="number" step={1} defaultValue={nextSortOrder} />
                  </Field>
                  <Field label="图片文件（PNG / WebP）">
                    <input name="file" type="file" accept="image/png,image/webp,image/jpeg" required />
                  </Field>
                </div>
              </EntityForm>
            </div>
          </div>
        </div>
      ) : null}
    </div>
  );
}
