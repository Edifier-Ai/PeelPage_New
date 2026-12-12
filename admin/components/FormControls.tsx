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

function generateIdempotencyKey(): string {
  if (typeof globalThis.crypto?.randomUUID === "function") {
    return globalThis.crypto.randomUUID();
  }
  if (typeof globalThis.crypto?.getRandomValues === "function") {
    const bytes = new Uint8Array(16);
    globalThis.crypto.getRandomValues(bytes);
    return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
  }
  return `${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}-${Math.random().toString(36).slice(2)}`;
}

export function IdempotencyKeyField() {
  const { pending } = useFormStatus();
  const [nonce, setNonce] = useState<string>("");
  const wasPendingRef = useRef<boolean>(false);
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    setNonce((current) => current || generateIdempotencyKey());
    const form = inputRef.current?.form;
    if (!form) return;
    const handleReset = () => {
      setNonce(generateIdempotencyKey());
    };
    form.addEventListener("reset", handleReset);
    return () => {
      form.removeEventListener("reset", handleReset);
    };
  }, []);

  useEffect(() => {
    if (wasPendingRef.current && !pending) {
      setNonce(generateIdempotencyKey());
    }
    wasPendingRef.current = pending;
  }, [pending]);

  return <input ref={inputRef} type="hidden" name="idempotency_key" value={nonce} />;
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
