import Link from "next/link";
import { deleteShopItemAction, saveShopItemAction, toggleEntityAction } from "@/app/actions";
import { Drawer } from "@/components/Drawer";
import { EntityForm } from "@/components/EntityForm";
import { LocalDateTimeInput } from "@/components/FormControls";
import { JsonField, LocaleFields } from "@/components/FormFields";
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
import { listShopItems } from "@/lib/backend";
import { formatRange, formatShortDate, isSaleActive, windowStatus, type LiveStatus } from "@/lib/status";
import {
  displayTitle,
  formatNumber,
  isGachaPoolPrize,
  SHOP_ITEM_KIND_LABELS,
  normalizeShopItemKindFilter,
  SHOP_ITEM_KINDS,
  type ShopItem,
} from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

const ITEM_WINDOW_LABELS: Partial<Record<LiveStatus, string>> = {
  live: "在售",
  scheduled: "待上架",
  ended: "已过期",
  off: "已下架",
};

const STATUS_VIEWS = [
  { key: "all", label: "全部" },
  { key: "on", label: "在售" },
  { key: "sale", label: "促销中" },
  { key: "off", label: "已下架" },
] as const;

export default async function ItemsPage({ searchParams }: { searchParams: Promise<QueryParams> }) {
  await requireAdminSession();
  const params = await searchParams;
  const now = Date.now();
  const kind = normalizeShopItemKindFilter(params.kind) ?? "all";
  const status = params.status || "all";
  const query = params.q || "";
  const allItems = await listShopItems();

  const inView = (item: ShopItem, view: string) => {
    if (view === "on") return item.is_available;
    if (view === "off") return !item.is_available;
    if (view === "sale") return isSaleActive(item, now);
    return true;
  };
  const scoped = allItems.filter(
    (item) =>
      (kind === "all" || item.kind === kind) &&
      matchesQuery(query, item.id, item.asset_key, item.title_i18n.zh, item.title_i18n.en)
  );
  const items = scoped.filter((item) => inView(item, status));

  const editing = params.edit ? allItems.find((item) => item.id === params.edit) : undefined;
  const creating = params.new === "1";
  const closeHref = buildHref("/items", params);

  return (
    <Shell>
      <PageHeader
        title="商品目录"
        actions={<PrimaryLink href={buildHref("/items", params, { new: "1" })}>新增商品</PrimaryLink>}
      />

      <TableCard
        tabs={
          <FilterTabs
            tabs={STATUS_VIEWS.map((view) => ({
              key: view.key,
              label: view.label,
              count: scoped.filter((item) => inView(item, view.key)).length,
              href: buildHref("/items", params, { status: view.key === "all" ? undefined : view.key }),
              active: status === view.key,
            }))}
          />
        }
        toolbar={
          <>
            <Chips
              chips={[
                { key: "all", label: "全部分类", href: buildHref("/items", params, { kind: undefined }), active: kind === "all" },
                ...SHOP_ITEM_KINDS.map((k) => ({
                  key: k,
                  label: SHOP_ITEM_KIND_LABELS[k],
                  href: buildHref("/items", params, { kind: k }),
                  active: kind === k,
                })),
              ]}
            />
            <div className="ml-auto w-full sm:w-auto">
              <SearchInput placeholder="搜索名称 / ID / 资源键" />
            </div>
          </>
        }
      >
        <table className="data-table min-w-[820px]">
          <thead>
            <tr>
              <th>商品</th>
              <th>分类</th>
              <th className="text-right">普通价</th>
              <th className="text-right">Pro 价</th>
              <th>促销</th>
              <th>语种</th>
              <th>上架</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {items.map((item) => {
              const editHref = buildHref("/items", params, { edit: item.id });
              const sale = isSaleActive(item, now);
              return (
                <tr key={item.id} className={`row-link ${editing?.id === item.id ? "row-active" : ""}`}>
                  <td>
                    <Link href={editHref} scroll={false} className="block min-w-0 hover:underline">
                      <span className="font-semibold">{displayTitle(item.title_i18n, item.id)}</span>
                      <span className="mt-0.5 block font-mono text-xs text-mute">{item.id}</span>
                    </Link>
                  </td>
                  <td>
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span>{SHOP_ITEM_KIND_LABELS[item.kind] || item.kind}</span>
                      {isGachaPoolPrize(item) ? <Badge tone="purple">扭蛋奖池</Badge> : null}
                      {item.is_pro_exclusive ? <Badge tone="amber">Pro 专属</Badge> : null}
                      {item.available_from || item.available_until ? (
                        <StatusBadge
                          status={windowStatus(item.is_available, item.available_from, item.available_until, now)}
                          labels={ITEM_WINDOW_LABELS}
                        />
                      ) : null}
                    </div>
                    {item.available_from || item.available_until ? (
                      <span className="mt-0.5 block text-xs text-mute">
                        {formatRange(item.available_from, item.available_until)}
                      </span>
                    ) : null}
                  </td>
                  <td className="text-right tabular-nums">{formatNumber(item.regular_price_fish)}</td>
                  <td className="text-right tabular-nums">{formatNumber(item.pro_price_fish)}</td>
                  <td>
                    {sale ? (
                      <Badge tone="red">
                        {formatNumber(item.sale_price_fish ?? 0)} · 至 {formatShortDate(item.sale_until)}
                      </Badge>
                    ) : (
                      <span className="text-faint">—</span>
                    )}
                  </td>
                  <td>
                    <LocaleBadge i18n={item.title_i18n} />
                  </td>
                  <td>
                    <QuickToggle
                      action={toggleEntityAction}
                      entity="item"
                      id={item.id}
                      checked={item.is_available}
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
            {items.length === 0 ? <EmptyRow colSpan={8}>没有符合条件的商品</EmptyRow> : null}
          </tbody>
        </table>
      </TableCard>

      {editing || creating ? (
        <Drawer
          title={editing ? displayTitle(editing.title_i18n, editing.id) : "新增商品"}
          subtitle={editing?.id}
          closeHref={closeHref}
        >
          <ItemForm defaultKind={kind === "all" ? "food" : kind} key={editing?.id ?? "new"} item={editing} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function ItemForm({ item, closeHref, defaultKind }: { defaultKind: string; item?: ShopItem; closeHref: string }) {
  const isNew = !item;
  const title = item ? displayTitle(item.title_i18n, item.id) : "";
  return (
    <EntityForm
      mode="drawer"
      action={saveShopItemAction}
      submitLabel={isNew ? "创建商品" : "保存"}
      successMessage={isNew ? "商品已创建" : "商品已保存"}
      successHref={closeHref}
      footerStart={
        item ? (
          <DeleteButton
            action={deleteShopItemAction}
            fields={{ id: item.id }}
            title={`删除商品「${title}」？`}
            message="若已有用户持有该商品，删除会被数据库外键拦截。"
          />
        ) : null
      }
    >
      {isNew ? <input type="hidden" name="is_new" value="1" /> : null}
      <FormSection title="基本信息">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="商品 ID" hint={isNew ? "创建后不可修改" : undefined}>
            <input name="id" defaultValue={item?.id ?? ""} readOnly={!isNew} required placeholder="food_salmon" />
          </Field>
          <Field label="分类">
            <select name="kind" defaultValue={item?.kind ?? defaultKind}>
              {SHOP_ITEM_KINDS.map((k) => (
                <option key={k} value={k}>
                  {SHOP_ITEM_KIND_LABELS[k]}
                </option>
              ))}
            </select>
          </Field>
          <Field label="资源键">
            <input name="asset_key" defaultValue={item?.asset_key ?? ""} placeholder="stk_food_salmon" />
          </Field>
          <Field label="排序" hint="数值越小越靠前">
            <input name="sort_order" type="number" step={1} defaultValue={item?.sort_order ?? 100} />
          </Field>
        </div>
      </FormSection>

      <FormSection title="价格与库存">
        <div className="grid gap-3 sm:grid-cols-3">
          <Field label="普通价（小鱼干）">
            <input name="regular_price_fish" type="number" min={0} step={1} defaultValue={item?.regular_price_fish ?? 20} required />
          </Field>
          <Field label="Pro 价（小鱼干）">
            <input name="pro_price_fish" type="number" min={0} step={1} defaultValue={item?.pro_price_fish ?? 15} required />
          </Field>
          <Field label="持有上限">
            <input name="max_owned" type="number" min={1} step={1} defaultValue={item?.max_owned ?? ""} placeholder="不限" />
          </Field>
          <Field label="促销价（小鱼干）">
            <input name="sale_price_fish" type="number" min={0} step={1} defaultValue={item?.sale_price_fish ?? ""} placeholder="不促销" />
          </Field>
          <Field label="促销截止（本地时区）" className="sm:col-span-2">
            <LocalDateTimeInput name="sale_until" defaultValue={item?.sale_until ?? null} required={false} />
          </Field>
        </div>
      </FormSection>

      <FormSection title="售卖设置">
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="开始上架（本地时区）" hint="留空表示立即">
            <LocalDateTimeInput name="available_from" defaultValue={item?.available_from ?? null} required={false} />
          </Field>
          <Field label="结束上架（本地时区）" hint="留空表示长期">
            <LocalDateTimeInput name="available_until" defaultValue={item?.available_until ?? null} required={false} />
          </Field>
        </div>
        <div className="flex flex-wrap gap-x-6 gap-y-1">
          <SwitchField name="is_available" label="上架普通商店" defaultChecked={item?.is_available ?? true} />
          <SwitchField name="is_pro_exclusive" label="仅限 Pro" defaultChecked={item?.is_pro_exclusive ?? false} />
          <SwitchField name="stackable" label="可堆叠" defaultChecked={item?.stackable ?? false} />
        </div>
        {item && isGachaPoolPrize(item) ? (
          <p className="rounded-lg bg-[#ece8f6] px-3 py-2 text-xs text-[#5d4f8c]">扭蛋奖池奖品不可以 0 小鱼干上架普通商店</p>
        ) : null}
      </FormSection>

      <FormSection title="多语言文案">
        <LocaleFields
          required={isNew ? ["zh", "en"] : []}
          fields={[
            { prefix: "title", label: "标题", values: item?.title_i18n ?? {}, primary: true },
            { prefix: "desc", label: "说明", values: item?.description_i18n ?? {}, multiline: true, rows: 2 },
          ]}
        />
      </FormSection>

      <FormSection title="高级">
        <JsonField name="metadata_json" label="扩展元数据" defaultValue={item?.metadata_json || "{}"} rows={4} expect="object" />
      </FormSection>
    </EntityForm>
  );
}
