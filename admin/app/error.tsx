"use client";

import Link from "next/link";

export default function GlobalError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const rawMessage = error?.message?.trim() || "";
  const containsInternalDetail = /SUPABASE_|ADMIN_|postgres:\/\/|ECONNREFUSED|service_role/i.test(rawMessage);
  const detail = !rawMessage || containsInternalDetail
    ? "连接超时或服务暂时不可用"
    : rawMessage;
  return (
    <main className="mx-auto flex min-h-screen max-w-lg flex-col justify-center px-6">
      <div className="rounded-2xl border border-coral bg-surface p-6">
        <h1 className="text-xl font-semibold text-ink">页面加载失败</h1>
        <p className="mt-2 break-words text-sm text-mute">{detail}</p>
        <div className="mt-5 flex flex-wrap items-center gap-3">
          <button
            type="button"
            onClick={() => reset()}
            className="btn btn-primary"
          >
            重新加载
          </button>
          <Link
            href="/"
            className="btn btn-secondary"
          >
            返回运营概览
          </Link>
        </div>
      </div>
    </main>
  );
}
