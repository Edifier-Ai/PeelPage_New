import { deleteTemplateAction, saveTemplateAction } from "@/app/actions";
import { SubmitButton } from "@/components/FormControls";
import { Banner, LocaleSummary, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { listTemplates } from "@/lib/backend";
import {
  countFilledLocales,
  DEFAULT_CANVAS_DOCUMENT,
  LOCALES,
  type CuratedTemplate,
} from "@/lib/types";

export default async function TemplatesPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const templates = await listTemplates();

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">精选模板</h1>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>

      <details className="mb-6 rounded-card border border-line bg-surface p-4">
        <summary className="cursor-pointer text-base font-semibold">+ 新增精选模板</summary>
        <div className="mt-4">
          <TemplateForm />
        </div>
      </details>

      <div className="grid gap-4 lg:grid-cols-2">
        {templates.map((tpl) => {
          const title = tpl.title_i18n.zh || tpl.title_i18n.en || tpl.id;
          return (
            <article key={tpl.id} className="rounded-card border border-line bg-surface p-4">
              <div className="mb-3 flex items-start justify-between gap-2">
                <div>
                  <p className="text-xs text-mute">
                    {tpl.category} · {tpl.id} · {tpl.preview_asset_key || "无预览图"}
                  </p>
                  <h2 className="text-lg font-semibold">{title}</h2>
                </div>
                <form action={deleteTemplateAction}>
                  <input type="hidden" name="id" value={tpl.id} />
                  <SubmitButton
                    variant="danger"
                    pendingText="删除中..."
                    confirmMessage={`确认删除精选模板「${title} (${tpl.id})」？`}
                  >
                    删除
                  </SubmitButton>
                </form>
              </div>
              <TemplateForm template={tpl} />
            </article>
          );
        })}
      </div>
    </Shell>
  );
}

function TemplateForm({ template }: { template?: CuratedTemplate }) {
  const isNew = !template;
  const filledLocales = countFilledLocales(template?.title_i18n);

  return (
    <form action={saveTemplateAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          模板 ID
          <input
            name="id"
            defaultValue={template?.id || ""}
            readOnly={!isNew}
            required
            placeholder="tpl_weekend_movie"
          />
        </label>
        <label className="text-sm">
          分类
          <input name="category" defaultValue={template?.category || "daily"} required />
        </label>
        <label className="text-sm">
          排序
          <input name="sort_order" type="number" step={1} defaultValue={template?.sort_order ?? 100} />
        </label>
      </div>
      <label className="block text-sm">
        预览资源键 (preview_asset_key)
        <input name="preview_asset_key" defaultValue={template?.preview_asset_key || ""} placeholder="stk_tpl_movie" />
      </label>
      <div className="flex flex-wrap gap-4">
        <label className="flex min-h-10 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={template?.is_active ?? true} />
          上架中
        </label>
        <label className="flex min-h-10 items-center gap-2 text-sm">
          <input className="h-4 w-4" type="checkbox" name="is_pro_only" defaultChecked={template?.is_pro_only ?? false} />
          仅限 Pro
        </label>
      </div>
      <label className="block text-sm">
        画布布局 JSON (CanvasDocument)
        <textarea
          name="canvas_json"
          rows={5}
          className="font-mono text-xs"
          defaultValue={JSON.stringify(template?.canvas_json ?? DEFAULT_CANVAS_DOCUMENT, null, 2)}
        />
      </label>
      <details open={isNew} className="rounded-2xl border border-line p-3">
        <LocaleSummary
          label={isNew ? "多语言标题、说明与引导正文（必填 en / zh）" : "多语言标题、说明与引导正文"}
          filledCount={filledLocales}
        />
        <div className="mt-2 space-y-3">
          {LOCALES.map((locale) => {
            const mustFill = isNew && (locale === "en" || locale === "zh");
            return (
              <div key={locale} className="space-y-2 rounded-xl bg-elevated/40 p-2.5">
                <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                  <label className="text-sm">
                    标题 ({locale}){mustFill ? " *" : ""}
                    <input
                      name={`title_${locale}`}
                      defaultValue={template?.title_i18n[locale] || ""}
                      required={mustFill}
                    />
                  </label>
                  <label className="text-sm">
                    说明 ({locale})
                    <input name={`desc_${locale}`} defaultValue={template?.description_i18n[locale] || ""} />
                  </label>
                </div>
                <label className="block text-sm">
                  引导正文 ({locale})
                  <textarea
                    name={`prompt_${locale}`}
                    rows={3}
                    defaultValue={template?.prompt_i18n[locale] || ""}
                  />
                </label>
              </div>
            );
          })}
        </div>
      </details>
      <SubmitButton pendingText="保存中...">{template ? "保存模板" : "创建模板"}</SubmitButton>
    </form>
  );
}
