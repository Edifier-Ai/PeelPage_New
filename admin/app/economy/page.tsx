import { saveRewardRulesAction, saveRulesAction } from "@/app/actions";
import { EntityForm } from "@/components/EntityForm";
import { Shell } from "@/components/Shell";
import { PageHeader } from "@/components/ui";
import { requireAdminSession } from "@/lib/auth";
import { loadRewardRules, loadRules } from "@/lib/backend";
import { reasonLabel, type EconomyRules } from "@/lib/types";

const RULE_GROUPS: Array<{
  title: string;
  fields: Array<{ key: keyof EconomyRules; label: string; unit: string; min: number; step: string }>;
}> = [
  {
    title: "新手与写作",
    fields: [
      { key: "welcome_bonus_fish", label: "新手赠送", unit: "小鱼干", min: 0, step: "1" },
      { key: "daily_first_journal_fish", label: "每日首篇手账", unit: "小鱼干", min: 0, step: "1" },
      { key: "extra_journal_fish", label: "同日额外手账", unit: "小鱼干 / 篇", min: 0, step: "1" },
      { key: "quick_checkin_fish", label: "10 秒心情打卡", unit: "小鱼干", min: 0, step: "1" },
      { key: "daily_journal_fish_cap", label: "普通每日写作上限", unit: "小鱼干", min: 0, step: "1" },
    ],
  },
  {
    title: "连胜与会员",
    fields: [
      { key: "streak_7_bonus_fish", label: "连续 7 天额外奖励", unit: "小鱼干", min: 0, step: "1" },
      { key: "pro_daily_journal_fish_cap", label: "Pro 每日写作上限", unit: "小鱼干", min: 0, step: "1" },
      { key: "pro_fish_multiplier", label: "Pro 写作收益倍率", unit: "倍（≥ 1）", min: 1, step: "0.05" },
    ],
  },
];

export default async function EconomyPage() {
  await requireAdminSession();
  const [rules, rewardRules] = await Promise.all([loadRules(), loadRewardRules()]);

  return (
    <Shell>
      <PageHeader title="经济数值" />

      <div className="grid gap-6 xl:grid-cols-[minmax(0,1fr)_minmax(0,1.2fr)]">
        <EntityForm mode="page" action={saveRulesAction} submitLabel="保存基础规则" successMessage="基础规则已保存" className="space-y-4">
          {RULE_GROUPS.map((group) => (
            <section key={group.title} className="rounded-2xl border border-line bg-surface">
              <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">{group.title}</h2>
              <div className="divide-y divide-line">
                {group.fields.map((field) => (
                  <label key={field.key} className="flex items-center gap-4 px-4 py-3">
                    <span className="min-w-0 flex-1 text-sm font-medium">{field.label}</span>
                    <span className="flex shrink-0 items-center gap-2">
                      <input
                        name={field.key}
                        type="number"
                        min={field.min}
                        step={field.step}
                        required
                        defaultValue={rules[field.key]}
                        className="input-sm !w-28 text-right tabular-nums"
                      />
                      <span className="w-20 text-xs text-mute">{field.unit}</span>
                    </span>
                  </label>
                ))}
              </div>
            </section>
          ))}
        </EntityForm>

        <EntityForm mode="page" action={saveRewardRulesAction} submitLabel="保存奖励规则" successMessage="奖励规则已保存" hotkey={false}>
          <section className="overflow-hidden rounded-2xl border border-line bg-surface">
            <h2 className="border-b border-line px-4 py-3 text-sm font-semibold">通用奖励与每日上限</h2>
            <div className="overflow-x-auto">
              <table className="data-table min-w-[520px]">
                <thead>
                  <tr>
                    <th>奖励来源</th>
                    <th className="w-36">单次奖励</th>
                    <th className="w-36">每日上限</th>
                  </tr>
                </thead>
                <tbody>
                  {Object.entries(rewardRules).map(([reason, rule]) => (
                    <tr key={reason}>
                      <td>
                        <span className="font-medium">{reasonLabel(reason)}</span>
                        <span className="mt-0.5 block font-mono text-xs text-mute">{reason}</span>
                      </td>
                      <td>
                        <input
                          name={`amount_${reason}`}
                          type="number"
                          min={0}
                          step={1}
                          required
                          defaultValue={rule.amount}
                          aria-label={`${reasonLabel(reason)}单次奖励`}
                          className="input-sm text-right tabular-nums"
                        />
                      </td>
                      <td>
                        <input
                          name={`cap_${reason}`}
                          type="number"
                          min={0}
                          step={1}
                          required
                          defaultValue={rule.daily_cap}
                          aria-label={`${reasonLabel(reason)}每日上限`}
                          className="input-sm text-right tabular-nums"
                        />
                      </td>
                    </tr>
                  ))}
                  <tr className="bg-elevated/30">
                    <td>
                      <input name="new_reason" placeholder="新增规则键名，如 event_bonus" aria-label="新增规则键名" className="input-sm font-mono" />
                    </td>
                    <td>
                      <input name="new_amount" type="number" min={0} step={1} placeholder="10" aria-label="新增规则单次奖励" className="input-sm text-right" />
                    </td>
                    <td>
                      <input name="new_cap" type="number" min={0} step={1} placeholder="30" aria-label="新增规则每日上限" className="input-sm text-right" />
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </section>
        </EntityForm>
      </div>
    </Shell>
  );
}
