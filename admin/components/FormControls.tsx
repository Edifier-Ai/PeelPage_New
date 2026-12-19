"use client";

import { useEffect, useState } from "react";
import { useFormStatus } from "react-dom";

function formatBrowserLocalDateTime(iso: string | null | undefined): string {
  if (!iso) return "";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(
    date.getHours()
  )}:${pad(date.getMinutes())}`;
}

export function SubmitButton({ children, pendingText }: { children: React.ReactNode; pendingText: string }) {
  const { pending } = useFormStatus();
  return (
    <button type="submit" disabled={pending} className="btn btn-primary w-full">
      {pending ? pendingText : children}
    </button>
  );
}

export function LocalDateTimeInput({
  name,
  defaultValue,
  required,
}: {
  name: string;
  defaultValue: string | null;
  required: boolean;
}) {
  const [isoValue, setIsoValue] = useState<string>(defaultValue ?? "");
  const [localInput, setLocalInput] = useState<string>("");

  useEffect(() => {
    setIsoValue(defaultValue ?? "");
    setLocalInput(formatBrowserLocalDateTime(defaultValue));
  }, [defaultValue]);

  return (
    <>
      <input type="hidden" name={name} value={isoValue} />
      <input
        type="datetime-local"
        value={localInput}
        required={required}
        onChange={(event) => {
          const raw = event.target.value;
          setLocalInput(raw);
          if (!raw) {
            setIsoValue("");
            return;
          }
          const parsed = new Date(raw);
          setIsoValue(Number.isNaN(parsed.getTime()) ? "" : parsed.toISOString());
        }}
      />
    </>
  );
}
