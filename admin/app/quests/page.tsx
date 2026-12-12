import Link from "next/link";
import {
  deleteAchievementAction,
  deleteQuestAction,
  saveAchievementAction,
  saveQuestAction,
} from "@/app/actions";
import { SubmitButton } from "@/components/FormControls";
import { Banner, LocaleSummary, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { loadAchievements, loadQuests, loadRewardRules } from "@/lib/backend";
import {
  ACHIEVEMENT_METRIC_LABELS,
  ACHIEVEMENT_METRICS,
  countFilledLocales,
  LOCALES,
  QUEST_TRIGGER_LABELS,
  QUEST_TRIGGER_TYPES,
  type AchievementDef,
  type QuestDef,
  type QuestTriggerType,
} from "@/lib/types";

export default async function QuestsPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const [quests, achievements, rewardRules] = await Promise.all([
    loadQuests(),
    loadAchievements(),
    loadRewardRules(),
  ]);

  return (
    <Shell>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-3xl font-semibold">任务与成就</h1>
        <Link
          href="/economy"
          className="inline-flex h-9 items-center rounded-full border border-line bg-surface px-3.5 text-xs font-semibold text-mute hover:bg-elevated"
        >
          每日任务日上限：{rewardRules.quest?.daily_cap ?? 45} 小鱼干
        </Link>
      </div>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>

      <section className="mb-8">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="text-xl font-semibold">每日任务 ({quests.length})</h2>
        </div>
        <details className="mb-4 rounded-card border border-line bg-surface p-4">
          <summary className="cursor-pointer text-sm font-semibold">+ 新增每日任务</summary>
          <div className="mt-3">
            <QuestForm />
          </div>
        </details>
        {quests.length === 0 ? (
          <p className="rounded-card border border-line bg-surface p-4 text-sm text-mute">
            当前每日任务列表为空。
          </p>
        ) : (
          <div className="grid gap-4 lg:grid-cols-2">
            {quests.map((q) => {
              const title = q.title_i18n.zh || q.title_i18n.en || q.id;
              return (
                <article key={q.id} className="rounded-card border border-line bg-surface p-4">
                  <div className="mb-2 flex items-start justify-between gap-2">
                    <div>
                      <p className="text-xs text-mute">
                        {q.id} · {QUEST_TRIGGER_LABELS[q.trigger_type as QuestTriggerType] || q.trigger_type}
                      </p>
                      <h3 className="text-lg font-semibold">{title}</h3>
                    </div>
                    <form action={deleteQuestAction}>
                      <input type="hidden" name="id" value={q.id} />
                      <SubmitButton
                        variant="danger"
                        pendingText="删除中..."
                        confirmMessage={`确认删除每日任务「${title} (${q.id})」？`}
                      >
                        删除
                      </SubmitButton>
                    </form>
                  </div>
                  <QuestForm quest={q} />
                </article>
              );
            })}
          </div>
        )}
      </section>

      <section>
        <div className="mb-3 flex items-center justify-between">
          <h2 className="text-xl font-semibold">里程碑成就 ({achievements.length})</h2>
        </div>
        <details className="mb-4 rounded-card border border-line bg-surface p-4">
          <summary className="cursor-pointer text-sm font-semibold">+ 新增里程碑成就</summary>
          <div className="mt-3">
            <AchievementForm />
          </div>
        </details>
        {achievements.length === 0 ? (
          <p className="rounded-card border border-line bg-surface p-4 text-sm text-mute">
            当前里程碑成就列表为空。
          </p>
        ) : (
          <div className="grid gap-4 lg:grid-cols-2">
            {achievements.map((a) => {
              const title = a.title_i18n.zh || a.title_i18n.en || a.id;
              return (
                <article key={a.id} className="rounded-card border border-line bg-surface p-4">
                  <div className="mb-2 flex items-start justify-between gap-2">
                    <div>
                      <p className="text-xs text-mute">
                        {a.id} · {ACHIEVEMENT_METRIC_LABELS[a.metric] || a.metric} · {a.badge_asset_key || "无徽章键"}
                      </p>
                      <h3 className="text-lg font-semibold">{title}</h3>
                    </div>
                    <form action={deleteAchievementAction}>
                      <input type="hidden" name="id" value={a.id} />
                      <SubmitButton
                        variant="danger"
                        pendingText="删除中..."
                        confirmMessage={`确认删除里程碑成就「${title} (${a.id})」？`}
                      >
                        删除
                      </SubmitButton>
                    </form>
                  </div>
                  <AchievementForm achievement={a} />
                </article>
              );
            })}
          </div>
        )}
      </section>
    </Shell>
  );
}

function QuestForm({ quest }: { quest?: QuestDef }) {
  const isNew = !quest;
  const filledLocales = countFilledLocales(quest?.title_i18n);
  const currentTrigger = quest?.trigger_type || "journal_save";
  const hasKnownTrigger = QUEST_TRIGGER_TYPES.includes(currentTrigger as QuestTriggerType);

  return (
    <form action={saveQuestAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          任务 ID
          <input name="id" defaultValue={quest?.id || ""} readOnly={!isNew} required placeholder="q_write_today" />
        </label>
        <label className="text-sm">
          触发事件 (trigger_type)
          <select name="trigger_type" defaultValue={currentTrigger} required>
            {!hasKnownTrigger ? (
              <option value={currentTrigger}>未识别触发器 ({currentTrigger})</option>
            ) : null}
            {QUEST_TRIGGER_TYPES.map((t) => (
              <option key={t} value={t}>
                {QUEST_TRIGGER_LABELS[t]}
              </option>
            ))}
          </select>
        </label>
      </div>
      <div className="grid grid-cols-2 gap-3">
        <label className="text-sm">
          目标次数
          <input name="target_count" type="number" min={1} step={1} defaultValue={quest?.target_count ?? 1} required />
        </label>
        <label className="text-sm">
          奖励小鱼干
          <input name="reward_fish" type="number" min={0} step={1} defaultValue={quest?.reward_fish ?? 15} required />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={quest?.is_active ?? true} />
        启用任务
      </label>
      <details open={isNew} className="rounded-2xl border border-line p-3">
        <LocaleSummary label={isNew ? "多语言文案（必填 en / zh）" : "多语言文案"} filledCount={filledLocales} />
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => {
            const mustFill = isNew && (locale === "en" || locale === "zh");
            return (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 ({locale}){mustFill ? " *" : ""}
                  <input
                    name={`title_${locale}`}
                    defaultValue={quest?.title_i18n[locale] || ""}
                    required={mustFill}
                  />
                </label>
                <label className="text-sm">
                  说明 ({locale})
                  <input name={`desc_${locale}`} defaultValue={quest?.description_i18n[locale] || ""} />
                </label>
              </div>
            );
          })}
        </div>
      </details>
      <SubmitButton pendingText="保存中...">{quest ? "保存任务" : "创建任务"}</SubmitButton>
    </form>
  );
}

function AchievementForm({ achievement }: { achievement?: AchievementDef }) {
  const isNew = !achievement;
  const filledLocales = countFilledLocales(achievement?.title_i18n);

  return (
    <form action={saveAchievementAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          成就 ID
          <input name="id" defaultValue={achievement?.id || ""} readOnly={!isNew} required placeholder="first_page" />
        </label>
        <label className="text-sm">
          统计维度 (metric)
          <select name="metric" defaultValue={achievement?.metric || "total_entries"} required>
            {ACHIEVEMENT_METRICS.map((m) => (
              <option key={m} value={m}>
                {ACHIEVEMENT_METRIC_LABELS[m]}
              </option>
            ))}
          </select>
        </label>
        <label className="text-sm">
          徽章资源键
          <input name="badge_asset_key" defaultValue={achievement?.badge_asset_key || ""} placeholder="stk_ach_first_page" />
        </label>
      </div>
      <div className="grid grid-cols-2 gap-3">
        <label className="text-sm">
          达成阈值
          <input name="threshold" type="number" min={1} step={1} defaultValue={achievement?.threshold ?? 10} required />
        </label>
        <label className="text-sm">
          奖励小鱼干
          <input name="reward_fish" type="number" min={0} step={1} defaultValue={achievement?.reward_fish ?? 50} required />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={achievement?.is_active ?? true} />
        启用成就
      </label>
      <details open={isNew} className="rounded-2xl border border-line p-3">
        <LocaleSummary label={isNew ? "多语言文案（必填 en / zh）" : "多语言文案"} filledCount={filledLocales} />
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => {
            const mustFill = isNew && (locale === "en" || locale === "zh");
            return (
              <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <label className="text-sm">
                  标题 ({locale}){mustFill ? " *" : ""}
                  <input
                    name={`title_${locale}`}
                    defaultValue={achievement?.title_i18n[locale] || ""}
                    required={mustFill}
                  />
                </label>
                <label className="text-sm">
                  说明 ({locale})
                  <input name={`desc_${locale}`} defaultValue={achievement?.description_i18n[locale] || ""} />
                </label>
              </div>
            );
          })}
        </div>
      </details>
      <SubmitButton pendingText="保存中...">{achievement ? "保存成就" : "创建成就"}</SubmitButton>
    </form>
  );
}
