"use client";

import { useState } from "react";
import { useEntityForm } from "@/components/EntityForm";

type Tier = {
  tier: number;
  points_required: number;
  free_reward_fish: number;
  free_reward_item_id: string | null;
  pro_reward_fish: number;
  pro_reward_item_id: string | null;
};

function normalize(raw: unknown[]): Tier[] {
  return raw.map((entry, index) => {
    const r = (entry && typeof entry === "object" ? entry : {}) as Record<string, unknown>;
    return {
      tier: Number(r.tier ?? index + 1),
      points_required: Number(r.points_required ?? 0),
      free_reward_fish: Number(r.free_reward_fish ?? 0),
      free_reward_item_id: typeof r.free_reward_item_id === "string" ? r.free_reward_item_id : null,
      pro_reward_fish: Number(r.pro_reward_fish ?? 0),
      pro_reward_item_id: typeof r.pro_reward_item_id === "string" ? r.pro_reward_item_id : null,
    };
  });
}

export function TierEditor({
  name,
  initial,
  itemOptions,
}: {
  name: string;
  initial: unknown[];
  itemOptions: Array<{ id: string; label: string }>;
}) {
  const { markDirty } = useEntityForm();
  const [tiers, setTiers] = useState<Tier[]>(() => normalize(initial));

  const patch = (index: number, changes: Partial<Tier>) => {
    setTiers((list) => list.map((t, i) => (i === index ? { ...t, ...changes } : t)));
    markDirty();
  };

  const add = () => {
    setTiers((list) => {
      const last = list[list.length - 1];
      return [
        ...list,
        {
          tier: (last?.tier ?? 0) + 1,
          points_required: (last?.points_required ?? 0) + 30,
          free_reward_fish: last?.free_reward_fish ?? 20,
          free_reward_item_id: null,
          pro_reward_fish: last?.pro_reward_fish ?? 40,
          pro_reward_item_id: null,
        },
      ];
    });
    markDirty();
  };

  const remove = (index: number) => {
    setTiers((list) => list.filter((_, i) => i !== index).map((t, i) => ({ ...t, tier: i + 1 })));
    markDirty();
  };

  const num = (value: string) => (value === "" ? 0 : Math.max(0, Math.floor(Number(value))));

  return (
    <div className="space-y-2">
      <input type="hidden" name={name} value={JSON.stringify(tiers)} />
      <div className="overflow-x-auto rounded-xl border border-line">
        <table className="w-full min-w-[640px] text-sm">
          <thead className="whitespace-nowrap bg-elevated/50 text-left text-xs text-mute">
            <tr>
              <th className="px-3 py-2 font-medium">阶梯</th>
              <th className="px-2 py-2 font-medium">所需积分</th>
              <th className="px-2 py-2 font-medium">免费奖励</th>
              <th className="px-2 py-2 font-medium">Pro 奖励</th>
              <th className="w-10" />
            </tr>
          </thead>
          <tbody>
            {tiers.map((tier, index) => (
              <tr key={index} className="border-t border-line align-top">
                <td className="px-3 py-2.5 font-semibold">#{tier.tier}</td>
                <td className="px-2 py-2">
                  <input
                    type="number"
                    min={0}
                    step={1}
                    className="input-sm"
                    aria-label={`阶梯 ${tier.tier} 所需积分`}
                    value={tier.points_required}
                    onChange={(e) => patch(index, { points_required: num(e.target.value) })}
                  />
                </td>
                <td className="space-y-1.5 px-2 py-2">
                  <RewardInputs
                    fish={tier.free_reward_fish}
                    itemId={tier.free_reward_item_id}
                    itemOptions={itemOptions}
                    label={`阶梯 ${tier.tier} 免费`}
                    onFish={(v) => patch(index, { free_reward_fish: num(v) })}
                    onItem={(v) => patch(index, { free_reward_item_id: v || null })}
                  />
                </td>
                <td className="space-y-1.5 px-2 py-2">
                  <RewardInputs
                    fish={tier.pro_reward_fish}
                    itemId={tier.pro_reward_item_id}
                    itemOptions={itemOptions}
                    label={`阶梯 ${tier.tier} Pro`}
                    onFish={(v) => patch(index, { pro_reward_fish: num(v) })}
                    onItem={(v) => patch(index, { pro_reward_item_id: v || null })}
                  />
                </td>
                <td className="px-1 py-2">
                  <button
                    type="button"
                    onClick={() => remove(index)}
                    className="inline-flex h-8 w-8 items-center justify-center rounded-lg text-mute hover:bg-coral/15 hover:text-[#b6483a]"
                    aria-label={`删除阶梯 ${tier.tier}`}
                  >
                    ×
                  </button>
                </td>
              </tr>
            ))}
            {tiers.length === 0 ? (
              <tr>
                <td colSpan={5} className="px-3 py-4 text-center text-sm text-mute">
                  暂无奖励阶梯
                </td>
              </tr>
            ) : null}
          </tbody>
        </table>
      </div>
      <button type="button" onClick={add} className="btn btn-secondary btn-sm">
        + 添加阶梯
      </button>
    </div>
  );
}

function RewardInputs({
  fish,
  itemId,
  itemOptions,
  label,
  onFish,
  onItem,
}: {
  fish: number;
  itemId: string | null;
  itemOptions: Array<{ id: string; label: string }>;
  label: string;
  onFish: (value: string) => void;
  onItem: (value: string) => void;
}) {
  const known = !itemId || itemOptions.some((o) => o.id === itemId);
  return (
    <>
      <div className="relative">
        <input
          type="number"
          min={0}
          step={1}
          className="input-sm !pr-14"
          aria-label={`${label}小鱼干`}
          value={fish}
          onChange={(e) => onFish(e.target.value)}
        />
        <span className="pointer-events-none absolute right-2.5 top-1/2 -translate-y-1/2 text-xs text-mute">小鱼干</span>
      </div>
      <select className="input-sm" aria-label={`${label}道具`} value={itemId ?? ""} onChange={(e) => onItem(e.target.value)}>
        <option value="">不附赠道具</option>
        {!known && itemId ? <option value={itemId}>{itemId}（目录中不存在）</option> : null}
        {itemOptions.map((o) => (
          <option key={o.id} value={o.id}>
            {o.label}
          </option>
        ))}
      </select>
    </>
  );
}
