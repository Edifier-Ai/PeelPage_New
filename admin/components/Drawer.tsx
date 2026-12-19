"use client";

import { useRouter } from "next/navigation";
import { createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import { useFeedback } from "@/components/Feedback";

type DrawerApi = {
  setDirty: (dirty: boolean) => void;
  requestClose: () => void;
  closeHref: string;
};

const DrawerContext = createContext<DrawerApi | null>(null);

export function useDrawer(): DrawerApi | null {
  return useContext(DrawerContext);
}

export function Drawer({
  title,
  subtitle,
  closeHref,
  width = "md",
  children,
}: {
  title: string;
  subtitle?: string;
  closeHref: string;
  width?: "md" | "lg";
  children: React.ReactNode;
}) {
  const router = useRouter();
  const { confirm } = useFeedback();
  const dirtyRef = useRef(false);
  const [closing, setClosing] = useState(false);

  const setDirty = useCallback((dirty: boolean) => {
    dirtyRef.current = dirty;
  }, []);

  const requestClose = useCallback(async () => {
    if (dirtyRef.current) {
      const ok = await confirm({
        title: "放弃未保存的修改？",
        message: "关闭后本次填写的内容将丢失。",
        confirmLabel: "放弃修改",
        danger: true,
      });
      if (!ok) return;
    }
    dirtyRef.current = false;
    setClosing(true);
    router.push(closeHref, { scroll: false });
  }, [closeHref, confirm, router]);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape" && !event.defaultPrevented) requestClose();
    };
    window.addEventListener("keydown", onKey);
    const previous = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      window.removeEventListener("keydown", onKey);
      document.body.style.overflow = previous;
    };
  }, [requestClose]);

  return (
    <DrawerContext.Provider value={{ setDirty, requestClose, closeHref }}>
      <div className={`fixed inset-0 z-50 ${closing ? "pointer-events-none opacity-0" : ""}`}>
        <div className="overlay-in absolute inset-0 bg-ink/30" onClick={requestClose} aria-hidden />
        <aside
          role="dialog"
          aria-modal="true"
          aria-labelledby="drawer-title"
          className={`drawer-in absolute inset-y-0 right-0 flex w-full flex-col bg-surface shadow-2xl ${
            width === "lg" ? "sm:max-w-3xl" : "sm:max-w-2xl"
          }`}
        >
          <header className="flex items-start justify-between gap-3 border-b border-line px-5 py-4">
            <div className="min-w-0">
              <h2 id="drawer-title" className="truncate text-lg font-semibold">
                {title}
              </h2>
              {subtitle ? <p className="mt-0.5 truncate font-mono text-xs text-mute">{subtitle}</p> : null}
            </div>
            <button
              type="button"
              onClick={requestClose}
              className="-mr-1 inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-lg text-mute hover:bg-elevated hover:text-ink"
              aria-label="关闭"
              title="关闭（Esc）"
            >
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2">
                <path d="M6 6l12 12M18 6L6 18" strokeLinecap="round" />
              </svg>
            </button>
          </header>
          <div className="flex min-h-0 flex-1 flex-col">{children}</div>
        </aside>
      </div>
    </DrawerContext.Provider>
  );
}
