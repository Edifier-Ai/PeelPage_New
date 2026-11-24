import { saveRewardRulesAction, saveRulesAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { loadRewardRules, loadRules } from "@/lib/backend";

const fields: { key: string; label: string; step: string }[] = [
  { key: "welcome_bonus_fish", label: "新手赠送", step: "1" },
  { key: "daily_first_journal_fish", label: "当天第一篇", step: "1" },
  { key: "extra_journal_fish", label: "额外一篇", step: "1" },
  { key: "daily_journal_fish_cap", label: "每日写作上限", step: "1" },
  { key: "streak_7_bonus_fish", label: "连续 7 天", step: "1" },
  { key: "pro_fish_multiplier", label: "Pro 倍率", step: "0.1" },
];

const rewardLabels: Record<string, string> = {
  quest: "每日任务 (quest)",
  friend_greeting: "好友问候 (friend_greeting)",
  adventure_return: "企鹅探险归来 (adventure_return)",
  mood_jar: "月度心情罐 (mood_jar)",
  return_gift: "回归礼物 (return_gift)",
};

export default async function EconomyPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const [rules, rewardRules] = await Promise.all([loadRules(), loadRewardRules()]);
  return (
    <Shell>
      <h1 className="text-3xl font-semibold">经济数值</h1>
      <p className="mt-1 text-sm text-mute">
        保存后，客户端下次拉取 `economy_rules` 与 `reward_rules` 时生效。写作上限不含连续 7 天的额外奖励。
      </p>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      <div className="grid gap-6 lg:grid-cols-2">
        <form action={saveRulesAction} className="space-y-3 rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">基础写作与连胜规则 (economy_rules)</h2>
          {fields.map((field) => (
            <label key={field.key} className="block text-sm">
              {field.label}
              <input
                name={field.key}
                type="number"
                min={0}
                step={field.step}
                required
                defaultValue={rules[field.key as keyof typeof rules]}
              />
            </label>
          ))}
          <button type="submit">保存基础规则</button>
        </form>

        <form action={saveRewardRulesAction} className="space-y-3 rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">通用奖励与每日上限 (reward_rules)</h2>
          {Object.entries(rewardRules).map(([reason, rule]) => (
            <div key={reason} className="rounded-2xl border border-line p-3">
              <p className="mb-2 text-sm font-semibold">{rewardLabels[reason] || reason}</p>
              <div className="grid grid-cols-2 gap-3">
                <label className="text-sm">
                  单次奖励
                  <input
                    name={`amount_${reason}`}
                    type="number"
                    min={0}
                    step={1}
                    required
                    defaultValue={rule.amount}
                  />
                </label>
                <label className="text-sm">
                  每日上限
                  <input
                    name={`cap_${reason}`}
                    type="number"
                    min={0}
                    step={1}
                    required
                    defaultValue={rule.daily_cap}
                  />
                </label>
              </div>
            </div>
          ))}
          <details className="rounded-2xl border border-dashed border-line p-3">
            <summary className="cursor-pointer text-sm font-semibold">新增一条奖励规则</summary>
            <div className="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-3">
              <label className="text-sm">
                reason_type
                <input name="new_reason" placeholder="例如 event_bonus" />
              </label>
              <label className="text-sm">
                单次奖励
                <input name="new_amount" type="number" min={0} step={1} defaultValue={10} />
              </label>
              <label className="text-sm">
                每日上限
                <input name="new_cap" type="number" min={0} step={1} defaultValue={30} />
              </label>
            </div>
          </details>
          <button type="submit">保存奖励规则</button>
        </form>
      </div>
    </Shell>
  );
}
