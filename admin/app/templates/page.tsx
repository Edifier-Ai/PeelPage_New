import { deleteTemplateAction, saveTemplateAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { listTemplates } from "@/lib/backend";
import { LOCALES, type CuratedTemplate } from "@/lib/types";

export default async function TemplatesPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const templates = await listTemplates();

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">官方精选模板 (templates)</h1>
      <p className="mt-1 text-sm text-mute">运营策划的手账模板（替代 UGC 广场），支持引导文案与预设拼贴画布 JSON。</p>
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
        {templates.map((tpl) => (
          <article key={tpl.id} className="rounded-card border border-line bg-surface p-4">
            <div className="mb-3 flex items-start justify-between">
              <div>
                <p className="text-xs text-mute">
                  {tpl.category} · {tpl.id} · {tpl.preview_asset_key || "无预览图"}
                </p>
                <h2 className="text-lg font-semibold">{tpl.title_i18n.zh || tpl.title_i18n.en || tpl.id}</h2>
              </div>
              <form action={deleteTemplateAction}>
                <input type="hidden" name="id" value={tpl.id} />
                <button className="text-xs text-mute underline" type="submit">
                  删除
                </button>
              </form>
            </div>
            <TemplateForm template={tpl} />
          </article>
        ))}
      </div>
    </Shell>
  );
}

function TemplateForm({ template }: { template?: CuratedTemplate }) {
  return (
    <form action={saveTemplateAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          模板 ID
          <input name="id" defaultValue={template?.id || ""} readOnly={Boolean(template)} required placeholder="tpl_weekend_movie" />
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
        画布布局 JSON (canvas_json)
        <textarea name="canvas_json" rows={3} defaultValue={JSON.stringify(template?.canvas_json ?? { stickers: [] }, null, 2)} />
      </label>
      <details>
        <summary className="cursor-pointer text-sm font-semibold">多语言标题、说明与引导正文</summary>
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => (
            <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-3">
              <label className="text-sm">
                标题 {locale}
                <input name={`title_${locale}`} defaultValue={template?.title_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                说明 {locale}
                <input name={`desc_${locale}`} defaultValue={template?.description_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                引导正文 {locale}
                <input name={`prompt_${locale}`} defaultValue={template?.prompt_i18n[locale] || ""} />
              </label>
            </div>
          ))}
        </div>
      </details>
      <button type="submit">{template ? "保存模板" : "创建模板"}</button>
    </form>
  );
}
