"use client";

import { useRouter } from "next/navigation";
import { createContext, useCallback, useContext, useEffect, useRef, useState, useTransition } from "react";
import { useDrawer } from "@/components/Drawer";
import { useFeedback } from "@/components/Feedback";
import type { ActionResult } from "@/lib/types";

type FormApi = { markDirty: () => void; pending: boolean };

const FormContext = createContext<FormApi>({ markDirty: () => {}, pending: false });

export function useEntityForm(): FormApi {
  return useContext(FormContext);
}

export function EntityForm({
  action,
  submitLabel,
  pendingLabel = "保存中…",
  successMessage = "已保存",
  successHref,
  mode,
  resetOnSuccess = false,
  idempotent = false,
  hotkey = true,
  footerStart,
  confirm,
  onSuccess,
  className = "",
  children,
}: {
  action: (formData: FormData) => Promise<ActionResult>;
  submitLabel: string;
  pendingLabel?: string;
  successMessage?: string;
  successHref?: string;
  mode: "drawer" | "page" | "inline";
  resetOnSuccess?: boolean;
  idempotent?: boolean;
  hotkey?: boolean;
  footerStart?: React.ReactNode;
  confirm?: { title: string; message?: string; confirmLabel?: string };
  onSuccess?: () => void;
  className?: string;
  children: React.ReactNode;
}) {
  const router = useRouter();
  const drawer = useDrawer();
  const { toast, confirm: askConfirm } = useFeedback();
  const formRef = useRef<HTMLFormElement>(null);
  const [pending, startTransition] = useTransition();
  const [dirty, setDirtyState] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [nonce, setNonce] = useState("");
  useEffect(() => { if (idempotent) setNonce(crypto.randomUUID()); }, [idempotent]);

  const setDirty = useCallback(
    (value: boolean) => {
      setDirtyState(value);
      drawer?.setDirty(value);
    },
    [drawer]
  );

  const markDirty = useCallback(() => {
    setDirty(true);
    setError(null);
  }, [setDirty]);

  useEffect(() => {
    if (!dirty) return;
    const onBeforeUnload = (event: BeforeUnloadEvent) => {
      event.preventDefault();
    };
    window.addEventListener("beforeunload", onBeforeUnload);
    return () => window.removeEventListener("beforeunload", onBeforeUnload);
  }, [dirty]);

  useEffect(() => {
    if (!hotkey) return;
    const onKey = (event: KeyboardEvent) => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "s") {
        event.preventDefault();
        formRef.current?.requestSubmit();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [hotkey]);

  const submit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = event.currentTarget;
    if (!form.reportValidity()) return;
    if (confirm) {
      const ok = await askConfirm(confirm);
      if (!ok) return;
    }
    const formData = new FormData(form);
    startTransition(async () => {
      formData.set("_inline", "1");
      const result = await action(formData);
      setNonce(crypto.randomUUID());
      if (!result.ok) {
        setError(result.error);
        toast("error", result.error);
        return;
      }
      setError(null);
      setDirty(false);
      toast("success", result.message || successMessage);
      if (resetOnSuccess) form.reset();
      onSuccess?.();
      if (successHref) {
        router.push(successHref, { scroll: false });
      }
      router.refresh();
    });
  };

  const discard = () => {
    formRef.current?.reset();
    setDirty(false);
    setError(null);
    router.refresh();
  };

  const errorBox = error ? (
    <p role="alert" className="rounded-xl border border-coral bg-coral/10 px-3.5 py-2.5 text-sm font-medium text-ink">
      {error}
    </p>
  ) : null;

  const submitButton = (
    <button type="submit" className="btn btn-primary" disabled={pending}>
      {pending ? pendingLabel : submitLabel}
    </button>
  );

  return (
    <FormContext.Provider value={{ markDirty, pending }}>
      <form
        ref={formRef}
        onSubmit={submit}
        onInput={markDirty}
        onChange={markDirty}
        noValidate={false}
        className={mode === "drawer" ? "flex min-h-0 flex-1 flex-col" : className}
      >
        {idempotent ? <input type="hidden" name="idempotency_key" value={nonce} /> : null}
        {mode === "drawer" ? (
          <>
            <div className={`min-h-0 flex-1 space-y-6 overflow-y-auto px-5 py-5 ${className}`}>
              {errorBox}
              {children}
            </div>
            <footer className="flex items-center gap-2 border-t border-line bg-surface px-5 py-3">
              <div className="mr-auto flex items-center gap-2">{footerStart}</div>
              <span className="hidden text-xs text-faint sm:inline">{dirty ? "有未保存的修改" : ""}</span>
              <button type="button" className="btn btn-secondary" onClick={() => drawer?.requestClose()}>
                取消
              </button>
              {submitButton}
            </footer>
          </>
        ) : mode === "page" ? (
          <>
            {errorBox}
            {children}
            <div
              className={`sticky bottom-4 z-30 mt-6 flex items-center gap-3 rounded-2xl border border-line bg-ink px-4 py-3 text-white shadow-xl transition-all ${
                dirty || pending ? "translate-y-0 opacity-100" : "pointer-events-none translate-y-4 opacity-0"
              }`}
            >
              <span className="mr-auto text-sm font-medium">有未保存的修改</span>
              <button type="button" className="btn btn-ghost-dark" onClick={discard} disabled={pending}>
                放弃修改
              </button>
              {submitButton}
            </div>
          </>
        ) : (
          <div className="space-y-3">
            {errorBox}
            {children}
            <div className="flex justify-end">{submitButton}</div>
          </div>
        )}
      </form>
    </FormContext.Provider>
  );
}
