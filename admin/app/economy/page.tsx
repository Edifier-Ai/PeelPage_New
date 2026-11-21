import { saveRulesAction } from "@/app/actions";
import { Banner, Shell } from "@/components/Shell";
import { loadRules } from "@/lib/backend";

const fields: { key: string; label: string; step: string }[] = [
  { key: "welcome_bonus_fish", label: "新手赠送", step: "1" },
  { key: "daily_first_journal_fish", label: "当天第一篇", step: "1" },
  { key: "extra_journal_fish", label: "额外一篇", step: "1" },
  { key: "daily_journal_fish_cap", label: "每日写作上限", step: "1" },
  { key: "streak_7_bonus_fish", label: "连续 7 天", step: "1" },
  { key: "pro_fish_multiplier", label: "Pro 倍率", step: "0.1" },
];

export default async function EconomyPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; saved?: string }>;
}) {
  const params = await searchParams;
  const rules = await loadRules();
  return (
    <Shell>
      <h1 className="text-3xl font-semibold">经济数值</h1>
      <p className="mt-1 text-sm text-mute">保存后，客户端下次拉取规则时生效。写作上限不含连续 7 天的额外奖励。</p>
      <div className="mt-4">
        <Banner error={params.error} saved={params.saved} />
      </div>
      <form action={saveRulesAction} className="mt-2 max-w-xl space-y-3 rounded-card border border-line bg-surface p-4">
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
        <button type="submit">保存规则</button>
      </form>
    </Shell>
  );
}
