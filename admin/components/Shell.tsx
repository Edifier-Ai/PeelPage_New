import Link from "next/link";
import { logout } from "@/app/actions";
import { usingRemote } from "@/lib/store";

const links = [
  { href: "/packs", label: "贴纸商店" },
  { href: "/items", label: "商品目录" },
  { href: "/economy", label: "经济数值" },
  { href: "/quests", label: "任务与成就" },
  { href: "/events", label: "季节活动" },
  { href: "/announcements", label: "公告与企鹅信" },
  { href: "/templates", label: "精选模板" },
  { href: "/analytics", label: "数据概览" },
  { href: "/users", label: "用户与资产" },
];

export function Shell({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex min-h-screen flex-col bg-canvas text-ink md:flex-row">
      <aside className="border-b border-line bg-surface md:w-56 md:border-b-0 md:border-r">
        <div className="flex items-center justify-between gap-3 px-4 py-4 md:block">
          <div>
            <p className="text-lg font-semibold">PeelPage</p>
            <p className="text-xs text-mute">{usingRemote() ? "已连接 Supabase" : "未连接数据库"}</p>
          </div>
          <form action={logout}>
            <button className="text-sm text-mute underline" type="submit">
              退出
            </button>
          </form>
        </div>
        <nav className="flex gap-2 overflow-x-auto px-3 pb-3 md:block md:px-3 md:pb-6">
          {links.map((link) => (
            <Link
              key={link.href}
              href={link.href}
              className="mb-1 inline-flex h-10 shrink-0 items-center rounded-full px-4 text-sm font-semibold hover:bg-elevated md:flex"
            >
              {link.label}
            </Link>
          ))}
        </nav>
      </aside>
      <main className="min-w-0 flex-1 px-4 py-6 md:px-8">{children}</main>
    </div>
  );
}

export function Banner({ error, saved }: { error?: string; saved?: string }) {
  if (error) return <p className="mb-4 rounded-card border border-coral bg-surface px-4 py-3 text-sm">{error}</p>;
  if (saved) return <p className="mb-4 rounded-card border border-sage bg-surface px-4 py-3 text-sm">已保存</p>;
  return null;
}
