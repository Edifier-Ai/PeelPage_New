"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

const NAV_LINKS = [
  { href: "/packs", label: "贴纸商店" },
  { href: "/items", label: "商品目录" },
  { href: "/economy", label: "经济数值" },
  { href: "/quests", label: "任务与成就" },
  { href: "/events", label: "季节活动" },
  { href: "/announcements", label: "公告与企鹅来信" },
  { href: "/templates", label: "精选模板" },
  { href: "/analytics", label: "数据概览" },
  { href: "/users", label: "用户与资产" },
  { href: "/audit", label: "审计日志" },
] as const;

export function NavLinks() {
  const pathname = usePathname() || "";

  return (
    <nav
      aria-label="主导航"
      className="flex flex-wrap gap-1.5 px-3 pb-3 md:flex-col md:flex-nowrap md:gap-1 md:px-3 md:pb-6"
    >
      {NAV_LINKS.map((link) => {
        const active = pathname === link.href || pathname.startsWith(`${link.href}/`);
        return (
          <Link
            key={link.href}
            href={link.href}
            aria-current={active ? "page" : undefined}
            className={`inline-flex h-9 items-center rounded-full px-3 text-xs font-semibold transition-colors sm:text-sm md:flex md:h-10 md:w-full md:px-4 ${
              active
                ? "bg-lavender text-[#fffdf9]"
                : "bg-elevated/60 text-ink hover:bg-elevated md:bg-transparent"
            }`}
          >
            {link.label}
          </Link>
        );
      })}
    </nav>
  );
}
