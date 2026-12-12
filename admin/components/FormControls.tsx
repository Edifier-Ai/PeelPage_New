"use client";

import { useEffect, useRef, useState } from "react";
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

export function SubmitButton({
  children,
  pendingText = "处理中...",
  variant = "primary",
  confirmMessage,
  disabled = false,
  className = "",
}: {
  children: React.ReactNode;
  pendingText?: string;
  variant?: "primary" | "danger";
  confirmMessage?: string;
  disabled?: boolean;
  className?: string;
}) {
  const { pending } = useFormStatus();
  const variantClass = variant === "danger" ? "btn-danger" : "";
  const combinedClass = [variantClass, className].filter(Boolean).join(" ");

  return (
    <button
      type="submit"
      disabled={pending || disabled}
      className={combinedClass || undefined}
      onClick={(event) => {
        if (confirmMessage && !window.confirm(confirmMessage)) {
          event.preventDefault();
        }
      }}
    >
      {pending ? pendingText : children}
    </button>
  );
}

export function IdempotencyKeyField() {
  const { pending } = useFormStatus();
  const [nonce, setNonce] = useState<string>(() => crypto.randomUUID());
  const wasPendingRef = useRef<boolean>(false);

  useEffect(() => {
    if (wasPendingRef.current && !pending) {
      setNonce(crypto.randomUUID());
    }
    wasPendingRef.current = pending;
  }, [pending]);

  return <input type="hidden" name="idempotency_key" value={nonce} />;
}

export function LocalDateTimeInput({
  name,
  defaultValue,
  required = false,
}: {
  name: string;
  defaultValue?: string | null;
  required?: boolean;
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
