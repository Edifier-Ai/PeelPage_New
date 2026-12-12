import { logout } from "@/app/actions";
import { NavLinks } from "@/components/NavLinks";
import { usingRemote } from "@/lib/store";
import pkg from "../package.json";

export const ADMIN_VERSION = pkg.version;

export function Shell({ children }: { children: React.ReactNode }) {
  const remote = usingRemote();
  return (
    <div className="flex min-h-screen flex-col bg-canvas text-ink md:flex-row">
      <aside className="border-b border-line bg-surface md:w-56 md:shrink-0 md:border-b-0 md:border-r">
        <div className="flex items-center justify-between gap-3 px-4 py-3.5 md:block md:py-4">
          <div>
            <div className="flex items-center gap-2">
              <p className="text-lg font-semibold">PeelPage</p>
              <span className="rounded-full border border-line bg-elevated px-2 py-0.5 text-xs font-medium text-mute">
                v{ADMIN_VERSION}
              </span>
            </div>
            <p className={`text-xs ${remote ? "text-mute" : "font-semibold text-coral"}`}>
              {remote ? "已连接 Supabase" : "本地 store.json 调试"}
            </p>
          </div>
          <form action={logout} className="md:mt-2">
            <button className="btn-plain text-sm text-mute underline" type="submit">
              退出
            </button>
          </form>
        </div>
        <NavLinks />
      </aside>
      <main className="min-w-0 flex-1 px-4 py-6 md:px-8">
        {!remote ? (
          <div
            role="status"
            className="mb-5 rounded-card border-2 border-coral bg-coral/15 px-4 py-3 text-sm font-medium text-ink"
          >
            当前处于本地文件模式（未配置 SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY），所有变更仅写入本地 data/store.json，不会同步至线上数据库。
          </div>
        ) : null}
        {children}
      </main>
    </div>
  );
}

export function Banner({ error, saved }: { error?: string; saved?: string }) {
  if (error) {
    return (
      <p role="alert" className="mb-4 rounded-card border border-coral bg-coral/10 px-4 py-3 text-sm font-medium text-ink">
        {error}
      </p>
    );
  }
  if (saved) {
    return (
      <p role="status" className="mb-4 rounded-card border border-sage bg-sage/15 px-4 py-3 text-sm font-medium text-ink">
        已保存
      </p>
    );
  }
  return null;
}

export function LocaleSummary({
  label,
  filledCount,
  totalCount = 7,
}: {
  label: string;
  filledCount: number;
  totalCount?: number;
}) {
  const complete = filledCount >= totalCount;
  return (
    <summary className="flex cursor-pointer items-center justify-between gap-2 text-sm font-semibold">
      <span>{label}</span>
      <span
        className={`inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ${
          complete ? "bg-sage/25 text-ink" : "bg-coral/25 text-ink"
        }`}
      >
        已填 {filledCount}/{totalCount} 语种
      </span>
    </summary>
  );
}
