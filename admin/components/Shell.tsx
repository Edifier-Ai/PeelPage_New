import { logout } from "@/app/actions";
import { NavLinks } from "@/components/NavLinks";
import { usingRemote } from "@/lib/store";
import pkg from "../package.json";

export const ADMIN_VERSION = pkg.version;

export function Shell({ children }: { children: React.ReactNode }) {
  const remote = usingRemote();
  return (
    <div className="flex min-h-screen flex-col bg-canvas text-ink md:flex-row">
      <aside className="border-b border-line bg-surface md:sticky md:top-0 md:flex md:h-screen md:w-56 md:shrink-0 md:flex-col md:border-b-0 md:border-r">
        <div className="flex items-center gap-2 px-5 py-4">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img src="/icon.png" alt="" className="h-7 w-7 rounded-lg" />
          <p className="text-base font-semibold">PeelPage</p>
          <span className="text-xs text-faint">v{ADMIN_VERSION}</span>
        </div>
        <div className="md:min-h-0 md:flex-1 md:overflow-y-auto">
          <NavLinks />
        </div>
        <form action={logout} className="hidden border-t border-line px-5 py-3 md:block">
          <button type="submit" className="text-sm text-mute hover:text-ink">
            退出登录
          </button>
        </form>
      </aside>
      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-40 flex items-center gap-3 border-b border-line bg-canvas/90 px-4 py-2.5 backdrop-blur md:px-8">
          <span
            className={`inline-flex shrink-0 items-center gap-1.5 whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-semibold ${
              remote ? "bg-[#e3f0e6] text-[#2f6b45]" : "bg-[#f8ead2] text-[#8a5a14]"
            }`}
            title={remote ? "所有修改将直接写入线上 Supabase 数据库" : "未配置 Supabase，修改仅写入本地 data/store.json"}
          >
            <span className={`h-1.5 w-1.5 rounded-full ${remote ? "bg-[#4f9a68]" : "bg-[#d39a3a]"}`} />
            {remote ? "线上环境" : "本地调试数据"}
          </span>
          <form action="/users" className="ml-auto min-w-0 flex-1 sm:max-w-xs">
            <input
              name="q"
              type="search"
              placeholder="查找用户：短码 / UUID / RC ID"
              aria-label="查找用户"
              className="input-sm"
            />
          </form>
          <form action={logout} className="shrink-0 md:hidden">
            <button type="submit" className="whitespace-nowrap text-sm text-mute">
              退出
            </button>
          </form>
        </header>
        <main className="min-w-0 flex-1 px-4 py-6 md:px-8">{children}</main>
      </div>
    </div>
  );
}
