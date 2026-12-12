import { saveRewardRulesAction, saveRulesAction } from "@/app/actions";
import { SubmitButton } from "@/components/FormControls";
import { Banner, Shell } from "@/components/Shell";
import { requireAdminSession } from "@/lib/auth";
import { loadRewardRules, loadRules } from "@/lib/backend";
import { reasonLabel } from "@/lib/types";

const fields: Array<{ key: string; label: string; min: number; step: string }> = [
  { key: "welcome_bonus_fish", label: "新手赠送（整数小鱼干）", min: 0, step: "1" },
  { key: "daily_first_journal_fish", label: "每日首篇手账（整数小鱼干）", min: 0, step: "1" },
  { key: "extra_journal_fish", label: "同日额外手账（整数小鱼干）", min: 0, step: "1" },
  { key: "daily_journal_fish_cap", label: "每日写作奖励上限（整数小鱼干）", min: 0, step: "1" },
  { key: "streak_7_bonus_fish", label: "连续 7 天额外奖励（整数小鱼干）", min: 0, step: "1" },
  { key: "pro_fish_multiplier", label: "Pro 写作倍率（不小于 1）", min: 1, step: "0.1" },
];

export default async function EconomyPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  await requireAdminSession();
  const params = await searchParams;
  const [rules, rewardRules] = await Promise.all([loadRules(), loadRewardRules()]);

  return (
    <Shell>
      <h1 className="text-3xl font-semibold">经济数值</h1>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      <div className="grid gap-6 lg:grid-cols-2">
        <form action={saveRulesAction} className="space-y-3 rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">基础写作与连胜规则</h2>
          {fields.map((field) => (
            <label key={field.key} className="block text-sm">
              {field.label}
              <input
                name={field.key}
                type="number"
                min={field.min}
                step={field.step}
                required
                defaultValue={rules[field.key as keyof typeof rules]}
              />
            </label>
          ))}
          <SubmitButton pendingText="保存中...">保存基础规则</SubmitButton>
        </form>

        <form action={saveRewardRulesAction} className="space-y-3 rounded-card border border-line bg-surface p-4">
          <h2 className="text-lg font-semibold">通用奖励与每日上限</h2>
          {Object.entries(rewardRules).map(([reason, rule]) => (
            <div key={reason} className="rounded-2xl border border-line p-3">
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <span className="text-sm font-semibold">{reasonLabel(reason)}</span>
                <span className="rounded-full bg-elevated px-2.5 py-0.5 font-mono text-xs text-mute">
                  {reason}
                </span>
              </div>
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
            <summary className="cursor-pointer text-sm font-semibold">+ 新增自定义奖励规则</summary>
            <div className="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-3">
              <label className="text-sm">
                规则键名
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
          <SubmitButton pendingText="保存中...">保存奖励规则</SubmitButton>
        </form>
      </div>
    </Shell>
  );
}
