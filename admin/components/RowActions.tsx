"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { useDrawer } from "@/components/Drawer";
import { useFeedback } from "@/components/Feedback";
import type { ActionResult } from "@/lib/types";

export function DeleteButton({
  action,
  fields,
  title,
  message,
  label = "删除",
  successMessage = "已删除",
  keepOpen = false,
}: {
  action: (formData: FormData) => Promise<ActionResult>;
  fields: Record<string, string>;
  title: string;
  message: string;
  label?: string;
  successMessage?: string;
  keepOpen?: boolean;
}) {
  const router = useRouter();
  const drawer = useDrawer();
  const { confirm, toast } = useFeedback();
  const [pending, startTransition] = useTransition();

  const run = async () => {
    const ok = await confirm({ title, message, confirmLabel: label, danger: true });
    if (!ok) return;
    const formData = new FormData();
    for (const [key, value] of Object.entries(fields)) formData.set(key, value);
    startTransition(async () => {
      formData.set("_inline", "1");
      const result = await action(formData);
      if (!result.ok) {
        toast("error", result.error);
        return;
      }
      toast("success", result.message || successMessage);
      if (!keepOpen) {
        drawer?.setDirty(false);
        if (drawer) router.push(drawer.closeHref, { scroll: false });
      }
      router.refresh();
    });
  };

  return (
    <button type="button" className="btn btn-danger-text" onClick={run} disabled={pending}>
      {pending ? "删除中…" : label}
    </button>
  );
}

export function QuickToggle({
  action,
  entity,
  id,
  checked,
  onLabel,
  offLabel,
}: {
  action: (formData: FormData) => Promise<ActionResult>;
  entity: string;
  id: string;
  checked: boolean;
  onLabel: string;
  offLabel: string;
}) {
  const router = useRouter();
  const { toast } = useFeedback();
  const [pending, startTransition] = useTransition();
  const [optimistic, setOptimistic] = useState<boolean | null>(null);
  const value = optimistic ?? checked;

  const flip = () => {
    const next = !value;
    setOptimistic(next);
    const formData = new FormData();
    formData.set("entity", entity);
    formData.set("id", id);
    formData.set("value", next ? "1" : "0");
    startTransition(async () => {
      formData.set("_inline", "1");
      const result = await action(formData);
      if (!result.ok) {
        setOptimistic(null);
        toast("error", result.error);
        return;
      }
      toast("success", next ? `已${onLabel}` : `已${offLabel}`);
      router.refresh();
      setOptimistic(null);
    });
  };

  return (
    <button
      type="button"
      role="switch"
      aria-checked={value}
      aria-label={value ? onLabel : offLabel}
      title={value ? `点击${offLabel}` : `点击${onLabel}`}
      onClick={flip}
      disabled={pending}
      className="group inline-flex items-center gap-2 disabled:opacity-60"
    >
      <span
        className={`relative inline-flex h-5 w-9 shrink-0 rounded-full transition-colors ${
          value ? "bg-sage" : "bg-line"
        }`}
      >
        <span
          className={`absolute top-0.5 h-4 w-4 rounded-full bg-white shadow transition-transform ${
            value ? "translate-x-[18px]" : "translate-x-0.5"
          }`}
        />
      </span>
    </button>
  );
}
