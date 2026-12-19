"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { useEntityForm } from "@/components/EntityForm";
import { LOCALE_LABELS, LOCALE_TAB_ORDER } from "@/lib/types";

type LocaleField = {
  prefix: string;
  label: string;
  values: Record<string, string>;
  multiline?: boolean;
  rows?: number;
  primary?: boolean;
};

export function LocaleFields({ fields, required = [] }: { fields: LocaleField[]; required?: string[] }) {
  const { markDirty } = useEntityForm();
  const [active, setActive] = useState<string>("zh");
  const [values, setValues] = useState<Record<string, Record<string, string>>>(() =>
    Object.fromEntries(fields.map((f) => [f.prefix, { ...f.values }]))
  );

  const primaryPrefix = (fields.find((f) => f.primary) ?? fields[0]).prefix;
  const filled = useMemo(
    () =>
      Object.fromEntries(
        LOCALE_TAB_ORDER.map((locale) => [locale, Boolean(values[primaryPrefix]?.[locale]?.trim())])
      ) as Record<string, boolean>,
    [values, primaryPrefix]
  );
  const filledCount = Object.values(filled).filter(Boolean).length;

  const update = (prefix: string, locale: string, value: string) => {
    setValues((prev) => ({ ...prev, [prefix]: { ...prev[prefix], [locale]: value } }));
    markDirty();
  };

  return (
    <div className="rounded-xl border border-line">
      <div className="flex flex-wrap items-center gap-1 border-b border-line bg-elevated/40 px-2 pt-2" role="tablist">
        {LOCALE_TAB_ORDER.map((locale) => {
          const isActive = locale === active;
          const mustFill = required.includes(locale);
          return (
            <button
              key={locale}
              type="button"
              role="tab"
              aria-selected={isActive}
              onClick={() => setActive(locale)}
              className={`-mb-px inline-flex items-center gap-1.5 rounded-t-lg border px-3 py-1.5 text-xs font-semibold ${
                isActive ? "border-line border-b-surface bg-surface text-ink" : "border-transparent text-mute hover:text-ink"
              }`}
            >
              <span
                aria-hidden
                className={`h-1.5 w-1.5 rounded-full ${filled[locale] ? "bg-sage" : mustFill ? "bg-coral" : "bg-line"}`}
              />
              {LOCALE_LABELS[locale]}
              {mustFill ? <span className="text-coral">*</span> : null}
            </button>
          );
        })}
        <span className="ml-auto pb-1.5 pr-1 text-xs text-mute">
          {filledCount}/{LOCALE_TAB_ORDER.length}
        </span>
      </div>
      <div className="space-y-3 p-3">
        {LOCALE_TAB_ORDER.map((locale) => (
          <div key={locale} hidden={locale !== active} className="space-y-3">
            {fields.map((field) => {
              const name = `${field.prefix}_${locale}`;
              const value = values[field.prefix]?.[locale] ?? "";
              return (
                <label key={name} className="field">
                  <span className="field-label">
                    {field.label}
                    {required.includes(locale) && field === fields[0] ? (
                      <span className="text-coral"> *</span>
                    ) : null}
                  </span>
                  {field.multiline ? (
                    <textarea
                      name={name}
                      rows={field.rows ?? 3}
                      value={value}
                      onChange={(e) => update(field.prefix, locale, e.target.value)}
                    />
                  ) : (
                    <input name={name} value={value} onChange={(e) => update(field.prefix, locale, e.target.value)} />
                  )}
                </label>
              );
            })}
          </div>
        ))}
      </div>
    </div>
  );
}

export function JsonField({
  name,
  label,
  defaultValue,
  rows = 6,
  expect,
}: {
  name: string;
  label: string;
  defaultValue: string;
  rows?: number;
  expect: "object" | "array";
}) {
  const [error, setError] = useState<string | null>(null);
  const ref = useRef<HTMLTextAreaElement>(null);

  const validate = (raw: string) => {
    if (!raw.trim()) {
      setError(null);
      ref.current?.setCustomValidity("");
      return;
    }
    try {
      const parsed = JSON.parse(raw);
      const ok = expect === "array" ? Array.isArray(parsed) : parsed !== null && typeof parsed === "object" && !Array.isArray(parsed);
      const message = ok ? null : expect === "array" ? "需为 JSON 数组" : "需为 JSON 对象";
      setError(message);
      ref.current?.setCustomValidity(message ?? "");
    } catch {
      setError("JSON 格式错误");
      ref.current?.setCustomValidity("JSON 格式错误");
    }
  };

  useEffect(() => {
    validate(defaultValue);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [defaultValue]);

  return (
    <label className="field">
      <span className="field-label flex items-center justify-between">
        {label}
        <span className={`text-xs font-medium ${error ? "text-[#b6483a]" : "text-sage"}`}>{error ?? "格式正确"}</span>
      </span>
      <textarea
        ref={ref}
        name={name}
        rows={rows}
        spellCheck={false}
        className={`font-mono text-xs ${error ? "!border-coral" : ""}`}
        defaultValue={defaultValue}
        onChange={(e) => validate(e.target.value)}
      />
    </label>
  );
}
