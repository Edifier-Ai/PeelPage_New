"use client";

import { useState } from "react";
import { EntityForm } from "@/components/EntityForm";
import type { ActionResult } from "@/lib/types";

type Tab = "fish" | "pack" | "pro" | "delete";

export function UserActionsPanel({
  userId,
  displayCode,
  balance,
  isActivePro,
  lifetimePro,
  packs,
  adjustFish,
  grantPack,
  grantPro,
  revokePro,
  deleteAccount,
}: {
  userId: string;
  displayCode: string;
  balance: number;
  isActivePro: boolean;
  lifetimePro: boolean;
  packs: Array<{ id: string; title: string; owned: boolean }>;
  adjustFish: (formData: FormData) => Promise<ActionResult>;
  grantPack: (formData: FormData) => Promise<ActionResult>;
  grantPro: (formData: FormData) => Promise<ActionResult>;
  revokePro: (formData: FormData) => Promise<ActionResult>;
  deleteAccount: (formData: FormData) => Promise<ActionResult>;
}) {
  const [tab, setTab] = useState<Tab>("fish");
  const [delta, setDelta] = useState("");
  const [packId, setPackId] = useState(() => packs.find((p) => !p.owned)?.id ?? packs[0]?.id ?? "");
  const [days, setDays] = useState("");

  const deltaNum = Number(delta);
  const validDelta = delta !== "" && Number.isInteger(deltaNum) && deltaNum !== 0;
  const after = balance + (validDelta ? deltaNum : 0);
  const packTitle = packs.find((p) => p.id === packId)?.title ?? "";
  const packOwned = packs.find((p) => p.id === packId)?.owned ?? false;

  const tabs: Array<{ key: Tab; label: string }> = [
    { key: "fish", label: "小鱼干" },
    { key: "pack", label: "贴纸包" },
    { key: "pro", label: "发 Pro" },
    { key: "delete", label: "注销" },
  ];

  const hidden = (
    <>
      <input type="hidden" name="userId" value={userId} />
      <input type="hidden" name="code" value={displayCode} />
    </>
  );

  return (
    <section className="rounded-2xl border border-line bg-surface">
      <div className="grid grid-cols-4 border-b border-line px-1" role="tablist">
        {tabs.map((t) => (
          <button
            key={t.key}
            type="button"
            role="tab"
            aria-selected={tab === t.key}
            onClick={() => setTab(t.key)}
            className={`-mb-px whitespace-nowrap border-b-2 px-1.5 py-2.5 text-center text-xs font-semibold ${
              tab === t.key
                ? t.key === "delete"
                  ? "border-coral text-coral"
                  : "border-lavender text-ink"
                : "border-transparent text-mute hover:text-ink"
            }`}
          >
            {t.label}
          </button>
        ))}
      </div>
      <div className="p-4">
        {tab === "fish" ? (
          <EntityForm
            key="fish"
            mode="inline"
            action={adjustFish}
            submitLabel="确认调整"
            pendingLabel="提交中…"
            successMessage="小鱼干已调整"
            onSuccess={() => setDelta("")}
            idempotent
            hotkey={false}
            resetOnSuccess
            confirm={{
              title: `为 ${displayCode} ${deltaNum > 0 ? "发放" : "扣减"} ${Math.abs(deltaNum)} 小鱼干？`,
              message: `余额将由 ${balance} 变为 ${after}，操作会写入审计记录。`,
              confirmLabel: "确认调整",
            }}
          >
            {hidden}
            <label className="field">
              <span className="field-label">变动数量（正数发放，负数扣减）</span>
              <input
                name="delta"
                type="number"
                step={1}
                required
                placeholder="例如 100 或 -50"
                value={delta}
                onChange={(e) => setDelta(e.target.value)}
              />
            </label>
            <p className="text-xs text-mute">
              当前余额 <span className="font-semibold text-ink">{balance}</span>
              {validDelta ? (
                <>
                  {" "}
                  → 调整后 <span className={`font-semibold ${after < 0 ? "text-[#b6483a]" : "text-ink"}`}>{after}</span>
                </>
              ) : null}
            </p>
            <label className="field">
              <span className="field-label">原因</span>
              <input name="reason" required minLength={2} placeholder="至少 2 个字，将写入审计记录" />
            </label>
          </EntityForm>
        ) : null}

        {tab === "pack" ? (
          <EntityForm
            key="pack"
            mode="inline"
            action={grantPack}
            submitLabel="确认赠予"
            pendingLabel="赠予中…"
            successMessage="贴纸包已赠予"
            idempotent
            hotkey={false}
            resetOnSuccess
            confirm={{ title: `向 ${displayCode} 赠予「${packTitle}」？`, message: "操作会写入审计记录。", confirmLabel: "确认赠予" }}
          >
            {hidden}
            <label className="field">
              <span className="field-label">贴纸包</span>
              <select name="packId" value={packId} onChange={(e) => setPackId(e.target.value)}>
                {packs.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.title}
                    {p.owned ? "（已拥有）" : ""}
                  </option>
                ))}
              </select>
            </label>
            {packOwned ? <p className="text-xs text-[#9b3426]">该用户已拥有此贴纸包</p> : null}
            <label className="field">
              <span className="field-label">原因</span>
              <input name="reason" required minLength={2} placeholder="至少 2 个字，将写入审计记录" />
            </label>
          </EntityForm>
        ) : null}

        {tab === "pro" ? (
          <div className="space-y-4">
            {lifetimePro ? (
              <p className="rounded-xl bg-[#e3f0e6] px-3.5 py-3 text-sm font-medium text-[#2f6b45]">
                该用户为永久 Pro，已锁定限时 Pro 发放
              </p>
            ) : (
              <EntityForm
                key="pro"
                mode="inline"
                action={grantPro}
                submitLabel="确认发放"
                pendingLabel="发放中…"
                successMessage="限时 Pro 已发放"
                onSuccess={() => setDays("")}
                idempotent
                hotkey={false}
                resetOnSuccess
                confirm={{ title: `向 ${displayCode} 发放 ${days || "?"} 天 Pro？`, message: "操作会写入审计记录。", confirmLabel: "确认发放" }}
              >
                {hidden}
                <label className="field">
                  <span className="field-label">天数（1–366）</span>
                  <input
                    name="days"
                    type="number"
                    min={1}
                    max={366}
                    step={1}
                    required
                    value={days}
                    onChange={(e) => setDays(e.target.value)}
                  />
                </label>
                <div className="flex flex-wrap gap-1.5">
                  {[7, 30, 90, 365].map((d) => (
                    <button key={d} type="button" className="btn btn-secondary btn-sm" onClick={() => setDays(String(d))}>
                      {d} 天
                    </button>
                  ))}
                </div>
                <label className="field">
                  <span className="field-label">原因</span>
                  <input name="reason" required minLength={2} placeholder="至少 2 个字，将写入审计记录" />
                </label>
              </EntityForm>
            )}

            {isActivePro ? (
              <div className="border-t border-line pt-4">
                <p className="mb-2 text-xs font-semibold text-coral">撤销当前 Pro 权益</p>
                <EntityForm
                  key="revoke-pro"
                  mode="inline"
                  action={revokePro}
                  submitLabel="撤销 Pro 会员"
                  pendingLabel="撤销中…"
                  successMessage="Pro 会员已撤销"
                  idempotent
                  hotkey={false}
                  resetOnSuccess
                  confirm={{
                    title: `撤销 ${displayCode} 的 Pro 会员？`,
                    message: "将立即把该用户的 is_pro 置为 false 并清空到期时间，操作写入审计日志。",
                    confirmLabel: "确认撤销",
                  }}
                >
                  {hidden}
                  <label className="field">
                    <span className="field-label">撤销原因</span>
                    <input name="reason" required minLength={2} placeholder="例如：退款核销或误发收回" />
                  </label>
                </EntityForm>
              </div>
            ) : null}
          </div>
        ) : null}

        {tab === "delete" ? (
          <EntityForm
            key="delete"
            mode="inline"
            action={deleteAccount}
            submitLabel="永久删除账号"
            pendingLabel="删除中…"
            successMessage="云端账号已删除"
            idempotent
            hotkey={false}
            resetOnSuccess
            confirm={{
              title: `永久注销 ${displayCode}？`,
              message: "将永久删除该用户的云端鉴权账号、小鱼干余额、已购资产与好友关系（不可恢复），仅保留去标识化订单哈希。",
              confirmLabel: "确认永久删除",
            }}
          >
            {hidden}
            <p className="rounded-xl border border-coral/40 bg-coral/10 px-3 py-2.5 text-xs text-ink">
              仅用于处理用户 GDPR / Google Play 删号申请；操作不可恢复并写入审计日志。
            </p>
            <label className="field">
              <span className="field-label">工单或删除原因</span>
              <input name="reason" required minLength={2} placeholder="例如：用户邮件申请删号" />
            </label>
          </EntityForm>
        ) : null}
      </div>
    </section>
  );
}
