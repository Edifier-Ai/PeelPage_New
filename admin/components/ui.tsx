import Link from "next/link";
import { LIVE_STATUS_LABELS, LIVE_STATUS_TONES, type LiveStatus, type Tone } from "@/lib/status";
import { countFilledLocales, LOCALES } from "@/lib/types";

const TONE_CLASSES: Record<Tone, string> = {
  green: "bg-[#e3f0e6] text-[#2f6b45]",
  blue: "bg-[#e4e9f7] text-[#3b4f8f]",
  gray: "bg-elevated text-mute",
  amber: "bg-[#f8ead2] text-[#8a5a14]",
  red: "bg-[#f7e0dc] text-[#9b3426]",
  purple: "bg-[#ece8f6] text-[#5d4f8c]",
};

const DOT_CLASSES: Record<Tone, string> = {
  green: "bg-[#4f9a68]",
  blue: "bg-[#5a71c0]",
  gray: "bg-faint",
  amber: "bg-[#d39a3a]",
  red: "bg-[#c95240]",
  purple: "bg-lavender",
};

export function Badge({ tone = "gray", dot = false, children }: { tone?: Tone; dot?: boolean; children: React.ReactNode }) {
  return (
    <span
      className={`inline-flex shrink-0 items-center gap-1.5 whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold ${TONE_CLASSES[tone]}`}
    >
      {dot ? <span className={`h-1.5 w-1.5 rounded-full ${DOT_CLASSES[tone]}`} /> : null}
      {children}
    </span>
  );
}

export function StatusBadge({ status, labels }: { status: LiveStatus; labels?: Partial<Record<LiveStatus, string>> }) {
  return (
    <Badge tone={LIVE_STATUS_TONES[status]} dot>
      {labels?.[status] ?? LIVE_STATUS_LABELS[status]}
    </Badge>
  );
}

export function LocaleBadge({ i18n }: { i18n: Record<string, string> | undefined }) {
  const filled = countFilledLocales(i18n);
  const total = LOCALES.length;
  return (
    <span
      title={`已填写 ${filled}/${total} 个语种`}
      className={`inline-flex items-center gap-1 text-xs font-medium ${filled >= total ? "text-mute" : "text-[#9b3426]"}`}
    >
      <span className={`h-1.5 w-1.5 rounded-full ${filled >= total ? "bg-sage" : "bg-coral"}`} />
      {filled}/{total}
    </span>
  );
}

export function PageHeader({
  title,
  description,
  actions,
}: {
  title: string;
  description?: string;
  actions?: React.ReactNode;
}) {
  return (
    <div className="mb-5 flex flex-wrap items-end justify-between gap-3">
      <div className="min-w-0">
        <h1 className="text-2xl font-semibold tracking-tight">{title}</h1>
        {description ? <p className="mt-1 text-sm text-mute">{description}</p> : null}
      </div>
      {actions ? <div className="flex flex-wrap items-center gap-2">{actions}</div> : null}
    </div>
  );
}

export function FilterTabs({
  tabs,
}: {
  tabs: Array<{ key: string; label: string; href: string; count?: number; active: boolean }>;
}) {
  return (
    <nav className="-mb-px flex gap-1 overflow-x-auto" aria-label="筛选">
      {tabs.map((tab) => (
        <Link
          key={tab.key}
          href={tab.href}
          scroll={false}
          aria-current={tab.active ? "page" : undefined}
          className={`inline-flex shrink-0 items-center gap-1.5 border-b-2 px-3 py-2.5 text-sm font-semibold transition-colors ${
            tab.active ? "border-lavender text-ink" : "border-transparent text-mute hover:text-ink"
          }`}
        >
          {tab.label}
          {tab.count !== undefined ? (
            <span
              className={`rounded-full px-1.5 text-xs font-semibold ${tab.active ? "bg-lavender/15 text-lavender" : "bg-elevated text-mute"}`}
            >
              {tab.count}
            </span>
          ) : null}
        </Link>
      ))}
    </nav>
  );
}

export function Chips({
  chips,
}: {
  chips: Array<{ key: string; label: string; href: string; active: boolean }>;
}) {
  return (
    <div className="flex flex-wrap gap-1.5">
      {chips.map((chip) => (
        <Link
          key={chip.key}
          href={chip.href}
          scroll={false}
          className={`inline-flex h-8 items-center rounded-full border px-3 text-xs font-semibold transition-colors ${
            chip.active ? "border-ink bg-ink text-white" : "border-line bg-surface text-ink hover:bg-elevated"
          }`}
        >
          {chip.label}
        </Link>
      ))}
    </div>
  );
}

export function TableCard({
  tabs,
  toolbar,
  children,
}: {
  tabs?: React.ReactNode;
  toolbar?: React.ReactNode;
  children: React.ReactNode;
}) {
  return (
    <section className="overflow-hidden rounded-2xl border border-line bg-surface">
      {tabs ? <div className="border-b border-line px-3">{tabs}</div> : null}
      {toolbar ? <div className="flex flex-wrap items-center gap-2 border-b border-line px-4 py-3">{toolbar}</div> : null}
      <div className="overflow-x-auto">{children}</div>
    </section>
  );
}

export function EmptyRow({ colSpan, children }: { colSpan: number; children: React.ReactNode }) {
  return (
    <tr>
      <td colSpan={colSpan} className="px-4 py-12 text-center text-sm text-mute">
        {children}
      </td>
    </tr>
  );
}

export function FormSection({
  title,
  description,
  children,
}: {
  title: string;
  description?: string;
  children: React.ReactNode;
}) {
  return (
    <section className="space-y-3">
      <div>
        <h3 className="text-sm font-semibold text-ink">{title}</h3>
        {description ? <p className="mt-0.5 text-xs text-mute">{description}</p> : null}
      </div>
      {children}
    </section>
  );
}

export function Field({
  label,
  hint,
  className = "",
  children,
}: {
  label: string;
  hint?: string;
  className?: string;
  children: React.ReactNode;
}) {
  return (
    <label className={`field ${className}`}>
      <span className="field-label">{label}</span>
      {children}
      {hint ? <span className="field-hint">{hint}</span> : null}
    </label>
  );
}

export function SwitchField({
  name,
  label,
  defaultChecked,
}: {
  name: string;
  label: string;
  defaultChecked: boolean;
}) {
  return (
    <label className="switch-field">
      <input type="checkbox" name={name} defaultChecked={defaultChecked} className="peer sr-only" />
      <span className="switch-track" aria-hidden>
        <span className="switch-thumb" />
      </span>
      <span className="text-sm font-medium">{label}</span>
    </label>
  );
}

export function StatCard({
  label,
  value,
  sub,
  href,
}: {
  label: string;
  value: string;
  sub?: string;
  href?: string;
}) {
  const body = (
    <>
      <p className="text-xs font-medium text-mute">{label}</p>
      <p className="mt-1.5 text-2xl font-semibold tabular-nums">{value}</p>
      {sub ? <p className="mt-1 text-xs text-mute">{sub}</p> : null}
    </>
  );
  const cls = "block rounded-2xl border border-line bg-surface p-4";
  return href ? (
    <Link href={href} className={`${cls} transition-colors hover:border-lavender/60`}>
      {body}
    </Link>
  ) : (
    <div className={cls}>{body}</div>
  );
}

export function PrimaryLink({ href, children }: { href: string; children: React.ReactNode }) {
  return (
    <Link href={href} scroll={false} className="btn btn-primary">
      {children}
    </Link>
  );
}

export function Thumb({ src, label }: { src?: string; label: string }) {
  if (src) {
    // eslint-disable-next-line @next/next/no-img-element
    return <img src={src} alt="" className="h-10 w-10 shrink-0 rounded-lg border border-line object-cover" />;
  }
  return (
    <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-elevated text-xs font-semibold text-mute">
      {label}
    </span>
  );
}
