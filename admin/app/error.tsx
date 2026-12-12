"use client";

import Link from "next/link";

export default function GlobalError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const detail = error?.message?.trim() || "连接超时或服务暂时不可用";
  return (
    <main className="mx-auto flex min-h-screen max-w-lg flex-col justify-center px-6">
      <div className="rounded-card border border-coral bg-surface p-6">
        <h1 className="text-xl font-semibold text-ink">页面加载失败</h1>
        <p className="mt-2 break-words text-sm text-mute">{detail}</p>
        <div className="mt-5 flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={() => reset()}
            className="inline-flex min-h-11 items-center rounded-full bg-lavender px-5 text-sm font-semibold text-[#fffdf9]"
          >
            重新加载
          </button>
          <Link
            href="/packs"
            className="inline-flex min-h-11 items-center rounded-full border border-line bg-elevated px-5 text-sm font-semibold text-ink"
          >
            返回贴纸商店
          </Link>
        </div>
      </div>
    </main>
  );
}
