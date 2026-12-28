import Link from "next/link";
import { deleteTemplateAction, saveTemplateAction, toggleEntityAction } from "@/app/actions";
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
  FormSection,
  LocaleBadge,
  PageHeader,
  PrimaryLink,
  StatusBadge,
  SwitchField,
  TableCard,
} from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { listTemplates } from "@/lib/backend";
import { formatRange, windowStatus, type LiveStatus } from "@/lib/status";
import { DEFAULT_CANVAS_DOCUMENT, displayTitle, type CuratedTemplate } from "@/lib/types";
import { buildHref, matchesQuery, type QueryParams } from "@/lib/url";

const TPL_STATUS_LABELS: Partial<Record<LiveStatus, string>> = {
  live: "在架",
  scheduled: "待上架",
  ended: "已过期",
  off: "已下架",
};

export default async function TemplatesPage({ searchParams }: { searchParams: Promise<QueryParams> }) {
  await requireAdminSession();
  const params = await searchParams;
  const now = Date.now();
  const category = params.category || "all";
  const query = params.q || "";
  const all = await listTemplates();
  const categories = Array.from(new Set(all.map((t) => t.category))).sort();

  const rows = all.filter(
    (t) =>
      (category === "all" || t.category === category) &&
      matchesQuery(query, t.id, t.category, t.title_i18n.zh, t.title_i18n.en)
  );
  const editing = params.edit ? all.find((t) => t.id === params.edit) : undefined;
  const creating = params.new === "1";
  const closeHref = buildHref("/templates", params);

  return (
    <Shell>
      <PageHeader
        title="精选模板"
        actions={<PrimaryLink href={buildHref("/templates", params, { new: "1" })}>新增模板</PrimaryLink>}
      />

      <TableCard
        toolbar={
          <>
            <Chips
              chips={[
                { key: "all", label: `全部（${all.length}）`, href: buildHref("/templates", params, { category: undefined }), active: category === "all" },
                ...categories.map((c) => ({
                  key: c,
                  label: c,
                  href: buildHref("/templates", params, { category: c }),
                  active: category === c,
                })),
              ]}
            />
            <div className="ml-auto w-full sm:w-auto">
              <SearchInput placeholder="搜索名称 / ID" />
            </div>
          </>
        }
      >
        <table className="data-table min-w-[820px]">
          <thead>
            <tr>
              <th>模板</th>
              <th>分类</th>
              <th>状态</th>
              <th>上架时间</th>
              <th className="text-right">画布元素</th>
              <th className="text-right">排序</th>
              <th>语种</th>
              <th>上架</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {rows.map((t) => {
              const editHref = buildHref("/templates", params, { edit: t.id });
              const elementCount = Array.isArray((t.canvas_json as { items?: unknown[] }).items)
                ? ((t.canvas_json as { items: unknown[] }).items.length)
                : 0;
              const st = windowStatus(t.is_active, t.available_from, t.available_until, now);
              return (
                <tr key={t.id} className={`row-link ${editing?.id === t.id ? "row-active" : ""}`}>
                  <td>
                    <Link href={editHref} scroll={false} className="block hover:underline">
                      <span className="flex items-center gap-1.5 font-semibold">
                        {displayTitle(t.title_i18n, t.id)}
                        {t.is_pro_only ? <Badge tone="amber">Pro</Badge> : null}
                      </span>
                      <span className="mt-0.5 block font-mono text-xs text-mute">{t.id}</span>
                    </Link>
                  </td>
                  <td className="text-mute">{t.category}</td>
                  <td>
                    <StatusBadge status={st} labels={TPL_STATUS_LABELS} />
                  </td>
                  <td className="whitespace-nowrap text-mute">{formatRange(t.available_from, t.available_until)}</td>
                  <td className="text-right tabular-nums">{elementCount}</td>
                  <td className="text-right tabular-nums">{t.sort_order}</td>
                  <td>
                    <LocaleBadge i18n={t.title_i18n} />
                  </td>
                  <td>
                    <QuickToggle action={toggleEntityAction} entity="template" id={t.id} checked={t.is_active} onLabel="上架" offLabel="下架" />
                  </td>
                  <td className="text-right">
                    <Link href={editHref} scroll={false} className="text-sm font-semibold text-lavender hover:underline">
                      编辑
                    </Link>
                  </td>
                </tr>
              );
            })}
            {rows.length === 0 ? <EmptyRow colSpan={9}>没有符合条件的模板</EmptyRow> : null}
          </tbody>
        </table>
      </TableCard>

      {editing || creating ? (
        <Drawer
          title={editing ? displayTitle(editing.title_i18n, editing.id) : "新增精选模板"}
          subtitle={editing?.id}
          closeHref={closeHref}
          width="lg"
        >
          <TemplateForm key={editing?.id ?? "new"} template={editing} categories={categories} closeHref={closeHref} />
        </Drawer>
      ) : null}
    </Shell>
  );
}

function TemplateForm({
  template,
  categories,
  closeHref,
}: {
  template?: CuratedTemplate;
  categories: string[];
  closeHref: string;
}) {
  const isNew = !template;
  return (
    <EntityForm
      mode="drawer"
      action={saveTemplateAction}
      submitLabel={isNew ? "创建模板" : "保存"}
      successMessage={isNew ? "模板已创建" : "模板已保存"}
      successHref={closeHref}
      footerStart={
        template ? (
          <DeleteButton
            action={deleteTemplateAction}
            fields={{ id: template.id }}
            title={`删除模板「${displayTitle(template.title_i18n, template.id)}」？`}
            message="删除后客户端模板列表将不再显示该模板。"
          />
        ) : null
      }
    >
      {isNew ? <input type="hidden" name="is_new" value="1" /> : null}
      <FormSection title="基本信息">
        <div className="grid gap-3 sm:grid-cols-3">
          <Field label="模板 ID" hint={isNew ? "创建后不可修改" : undefined}>
            <input name="id" defaultValue={template?.id ?? ""} readOnly={!isNew} required placeholder="tpl_weekend_movie" />
          </Field>
          <Field label="分类">
            <input name="category" list="template-categories" defaultValue={template?.category ?? "daily"} required />
            <datalist id="template-categories">
              {categories.map((c) => (
                <option key={c} value={c} />
              ))}
            </datalist>
          </Field>
          <Field label="排序">
            <input name="sort_order" type="number" step={1} defaultValue={template?.sort_order ?? 100} />
          </Field>
          <Field label="预览资源键" className="sm:col-span-3">
            <input name="preview_asset_key" defaultValue={template?.preview_asset_key ?? ""} placeholder="stk_act_movie" />
          </Field>
        </div>
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="开始上架（本地时区）" hint="留空表示立即">
            <LocalDateTimeInput name="available_from" defaultValue={template?.available_from ?? null} required={false} />
          </Field>
          <Field label="结束上架（本地时区）" hint="留空表示长期">
            <LocalDateTimeInput name="available_until" defaultValue={template?.available_until ?? null} required={false} />
          </Field>
        </div>
        <div className="flex flex-wrap gap-x-6">
          <SwitchField name="is_active" label="上架" defaultChecked={template?.is_active ?? true} />
          <SwitchField name="is_pro_only" label="仅限 Pro" defaultChecked={template?.is_pro_only ?? false} />
        </div>
      </FormSection>

      <FormSection title="多语言文案">
        <LocaleFields
          required={isNew ? ["zh", "en"] : []}
          fields={[
            { prefix: "title", label: "标题", values: template?.title_i18n ?? {}, primary: true },
            { prefix: "desc", label: "说明", values: template?.description_i18n ?? {} },
            { prefix: "prompt", label: "引导正文", values: template?.prompt_i18n ?? {}, multiline: true, rows: 4 },
          ]}
        />
      </FormSection>

      <FormSection title="画布布局">
        <JsonField
          name="canvas_json"
          label="CanvasDocument JSON"
          defaultValue={JSON.stringify(template?.canvas_json ?? DEFAULT_CANVAS_DOCUMENT, null, 2)}
          rows={10}
          expect="object"
        />
      </FormSection>
    </EntityForm>
  );
}
