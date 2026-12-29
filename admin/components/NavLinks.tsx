"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

type NavItem = { href: string; label: string; icon: keyof typeof ICONS };

const NAV_GROUPS: Array<{ title: string; items: NavItem[] }> = [
  { title: "", items: [{ href: "/", label: "运营概览", icon: "home" }] },
  {
    title: "商城配置",
    items: [
      { href: "/packs", label: "贴纸包", icon: "sticker" },
      { href: "/items", label: "商品目录", icon: "box" },
    ],
  },
  {
    title: "玩法与奖励",
    items: [
      { href: "/economy", label: "经济数值", icon: "coin" },
      { href: "/ops", label: "远程运维", icon: "sliders" },
      { href: "/quests", label: "任务与成就", icon: "flag" },
      { href: "/events", label: "季节活动", icon: "calendar" },
    ],
  },
  {
    title: "内容触达",
    items: [
      { href: "/announcements", label: "公告与来信", icon: "mail" },
      { href: "/templates", label: "精选模板", icon: "layout" },
    ],
  },
  {
    title: "用户与数据",
    items: [
      { href: "/monitor", label: "运维监控", icon: "pulse" },
      { href: "/reports", label: "举报审核", icon: "shield" },
      { href: "/audit", label: "审计日志", icon: "layout" },
      { href: "/users", label: "用户与资产", icon: "user" },
      { href: "/analytics", label: "数据分析", icon: "chart" },
    ],
  },
];

const ICONS = {
  home: "M3 10.5L12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z",
  sticker: "M14 3H6a3 3 0 0 0-3 3v12a3 3 0 0 0 3 3h8l7-7V6a3 3 0 0 0-3-3h-4M14 21v-4a3 3 0 0 1 3-3h4",
  box: "M21 8l-9-5-9 5 9 5 9-5zM3 8v8l9 5 9-5V8M12 13v8",
  coin: "M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM9 9.5c0-1.1 1.3-2 3-2s3 .9 3 2-1.3 1.7-3 2-3 .9-3 2 1.3 2 3 2 3-.9 3-2M12 6v1.5M12 16.5V18",
  flag: "M5 21V4M5 4h11l-2 4 2 4H5",
  calendar: "M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v13a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2zM4 10h16M8 2v4M16 2v4",
  mail: "M4 5h16a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zM3.5 6l8.5 7 8.5-7",
  layout: "M4 4h16v16H4zM4 10h16M10 10v10",
  user: "M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21c0-4 3.6-6 8-6s8 2 8 6",
  chart: "M4 20V10M10 20V4M16 20v-7M22 20H2",
  sliders: "M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M1 14h6M9 8h6M17 16h6",
  pulse: "M3 12h4l2.5-7 5 14 2.5-7H21",
  shield: "M12 3l7 3v5c0 4.5-3 8.5-7 10-4-1.5-7-5.5-7-10V6l7-3z",
};

function Icon({ name }: { name: keyof typeof ICONS }) {
  return (
    <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden>
      <path d={ICONS[name]} />
    </svg>
  );
}

export function NavLinks() {
  const pathname = usePathname() || "/";

  return (
    <nav aria-label="主导航" className="flex gap-1 overflow-x-auto px-3 pb-3 md:flex-col md:gap-0 md:overflow-visible md:pb-6">
      {NAV_GROUPS.map((group) => (
        <div key={group.title || "root"} className="flex shrink-0 gap-1 md:mb-3 md:flex-col md:gap-0.5">
          {group.title ? (
            <p className="hidden px-3 pb-1 pt-2 text-[11px] font-semibold tracking-wide text-faint md:block">{group.title}</p>
          ) : null}
          {group.items.map((item) => {
            const active = item.href === "/" ? pathname === "/" : pathname === item.href || pathname.startsWith(`${item.href}/`);
            return (
              <Link
                key={item.href}
                href={item.href}
                aria-current={active ? "page" : undefined}
                className={`inline-flex h-9 shrink-0 items-center gap-2.5 rounded-lg px-3 text-sm font-medium transition-colors md:w-full ${
                  active ? "bg-lavender/15 font-semibold text-[#5d4f8c]" : "text-ink/80 hover:bg-elevated hover:text-ink"
                }`}
              >
                <Icon name={item.icon} />
                {item.label}
              </Link>
            );
          })}
        </div>
      ))}
    </nav>
  );
}
