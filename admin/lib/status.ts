export type LiveStatus = "live" | "scheduled" | "ended" | "off";

export const LIVE_STATUS_LABELS: Record<LiveStatus, string> = {
  live: "进行中",
  scheduled: "未开始",
  ended: "已结束",
  off: "已停用",
};

export type Tone = "green" | "blue" | "gray" | "amber" | "red" | "purple";

export const LIVE_STATUS_TONES: Record<LiveStatus, Tone> = {
  live: "green",
  scheduled: "blue",
  ended: "gray",
  off: "gray",
};

function toTime(iso: string | null | undefined): number | null {
  if (!iso) return null;
  const t = new Date(iso).getTime();
  return Number.isNaN(t) ? null : t;
}

export function windowStatus(
  enabled: boolean,
  from: string | null | undefined,
  until: string | null | undefined,
  now: number
): LiveStatus {
  if (!enabled) return "off";
  const start = toTime(from);
  const end = toTime(until);
  if (start !== null && start > now) return "scheduled";
  if (end !== null && end <= now) return "ended";
  return "live";
}

export function startsWithin(from: string | null | undefined, now: number, days: number): boolean {
  const start = toTime(from);
  return start !== null && start > now && start - now <= days * 86_400_000;
}

export function isSaleActive(
  item: { sale_price_fish: number | null; sale_until: string | null },
  now: number
): boolean {
  if (item.sale_price_fish === null || item.sale_price_fish === undefined) return false;
  const end = toTime(item.sale_until);
  return end === null || end > now;
}

export function formatDateTime(iso: string | null | undefined): string {
  const t = toTime(iso);
  if (t === null) return "—";
  return new Date(t).toLocaleString("zh-Hans", {
    hour12: false,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
  });
}

export function formatShortDate(iso: string | null | undefined): string {
  const t = toTime(iso);
  if (t === null) return "不限";
  return new Date(t).toLocaleDateString("zh-Hans", { month: "2-digit", day: "2-digit" });
}

export function formatRange(from: string | null | undefined, until: string | null | undefined): string {
  if (!from && !until) return "长期";
  return `${formatShortDate(from)} – ${formatShortDate(until)}`;
}

export function relativeTime(iso: string | null | undefined, now: number): string {
  const t = toTime(iso);
  if (t === null) return "";
  const diff = t - now;
  const abs = Math.abs(diff);
  const units: Array<[number, string]> = [
    [86_400_000, "天"],
    [3_600_000, "小时"],
    [60_000, "分钟"],
  ];
  for (const [size, label] of units) {
    if (abs >= size) {
      const n = Math.floor(abs / size);
      return diff > 0 ? `${n} ${label}后` : `${n} ${label}前`;
    }
  }
  return "刚刚";
}
