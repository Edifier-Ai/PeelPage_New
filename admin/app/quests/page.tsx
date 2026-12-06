import Link from "next/link";
import {
  deleteAchievementAction,
  deleteQuestAction,
  saveAchievementAction,
  saveQuestAction,
} from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { loadAchievements, loadQuests, loadRewardRules } from "@/lib/backend";
import {
  ACHIEVEMENT_METRICS,
  LOCALES,
  QUEST_TRIGGER_TYPES,
  type AchievementDef,
  type QuestDef,
} from "@/lib/types";

export default async function QuestsPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const [quests, achievements, rewardRules] = await Promise.all([
    loadQuests(),
    loadAchievements(),
    loadRewardRules(),
  ]);

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">任务、成就与奖励规则</h1>
      <p className="mt-1 text-sm text-mute">
        配置每日微任务 (`quest_definitions`) 与里程碑成就 (`achievement_definitions`)。每日上限在{" "}
        <Link href="/economy" className="underline">
          经济数值
        </Link>{" "}
        中统一控制（当前 quest: {rewardRules.quest?.amount ?? 15} / 日上限 {rewardRules.quest?.daily_cap ?? 45}）。
      </p>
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
        <div className="grid gap-4 lg:grid-cols-2">
          {quests.map((q) => (
            <article key={q.id} className="rounded-card border border-line bg-surface p-4">
              <div className="mb-2 flex items-start justify-between">
                <div>
                  <p className="text-xs text-mute">
                    {q.id} · {q.trigger_type}
                  </p>
                  <h3 className="text-lg font-semibold">{q.title_i18n.zh || q.title_i18n.en || q.id}</h3>
                </div>
                <form action={deleteQuestAction}>
                  <input type="hidden" name="id" value={q.id} />
                  <button className="text-xs text-mute underline" type="submit">
                    删除
                  </button>
                </form>
              </div>
              <QuestForm quest={q} />
            </article>
          ))}
        </div>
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
        <div className="grid gap-4 lg:grid-cols-2">
          {achievements.map((a) => (
            <article key={a.id} className="rounded-card border border-line bg-surface p-4">
              <div className="mb-2 flex items-start justify-between">
                <div>
                  <p className="text-xs text-mute">
                    {a.id} · {a.metric} · {a.badge_asset_key}
                  </p>
                  <h3 className="text-lg font-semibold">{a.title_i18n.zh || a.title_i18n.en || a.id}</h3>
                </div>
                <form action={deleteAchievementAction}>
                  <input type="hidden" name="id" value={a.id} />
                  <button className="text-xs text-mute underline" type="submit">
                    删除
                  </button>
                </form>
              </div>
              <AchievementForm achievement={a} />
            </article>
          ))}
        </div>
      </section>
    </Shell>
  );
}

function QuestForm({ quest }: { quest?: QuestDef }) {
  return (
    <form action={saveQuestAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="text-sm">
          任务 ID
          <input name="id" defaultValue={quest?.id || ""} readOnly={Boolean(quest)} required placeholder="write_journal" />
        </label>
        <label className="text-sm">
          触发事件 (trigger_type)
          <select name="trigger_type" defaultValue={quest?.trigger_type || "write_journal"} required>
            {QUEST_TRIGGER_TYPES.map((t) => (
              <option key={t} value={t}>
                {t}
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
          奖励鱼干
          <input name="reward_fish" type="number" min={0} step={1} defaultValue={quest?.reward_fish ?? 15} required />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={quest?.is_active ?? true} />
        启用
      </label>
      <details>
        <summary className="cursor-pointer text-sm font-semibold">多语言文案</summary>
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => (
            <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              <label className="text-sm">
                标题 {locale}
                <input name={`title_${locale}`} defaultValue={quest?.title_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                说明 {locale}
                <input name={`desc_${locale}`} defaultValue={quest?.description_i18n[locale] || ""} />
              </label>
            </div>
          ))}
        </div>
      </details>
      <button type="submit">{quest ? "保存任务" : "创建任务"}</button>
    </form>
  );
}

function AchievementForm({ achievement }: { achievement?: AchievementDef }) {
  return (
    <form action={saveAchievementAction} className="space-y-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <label className="text-sm">
          成就 ID
          <input name="id" defaultValue={achievement?.id || ""} readOnly={Boolean(achievement)} required placeholder="first_page" />
        </label>
        <label className="text-sm">
          统计维度 (metric)
          <select name="metric" defaultValue={achievement?.metric || "total_entries"} required>
            {ACHIEVEMENT_METRICS.map((m) => (
              <option key={m} value={m}>
                {m}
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
          奖励鱼干
          <input name="reward_fish" type="number" min={0} step={1} defaultValue={achievement?.reward_fish ?? 50} required />
        </label>
      </div>
      <label className="flex min-h-10 items-center gap-2 text-sm">
        <input className="h-4 w-4" type="checkbox" name="is_active" defaultChecked={achievement?.is_active ?? true} />
        启用
      </label>
      <details>
        <summary className="cursor-pointer text-sm font-semibold">多语言文案</summary>
        <div className="mt-2 space-y-2">
          {LOCALES.map((locale) => (
            <div key={locale} className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              <label className="text-sm">
                标题 {locale}
                <input name={`title_${locale}`} defaultValue={achievement?.title_i18n[locale] || ""} />
              </label>
              <label className="text-sm">
                说明 {locale}
                <input name={`desc_${locale}`} defaultValue={achievement?.description_i18n[locale] || ""} />
              </label>
            </div>
          ))}
        </div>
      </details>
      <button type="submit">{achievement ? "保存成就" : "创建成就"}</button>
    </form>
  );
}
