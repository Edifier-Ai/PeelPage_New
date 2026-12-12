export const ADMIN_COOKIE_NAME = "peel_admin";
export const ADMIN_SESSION_TTL_SECONDS = 60 * 60 * 12; // 12 hours

export interface AdminSessionPayload {
  sub: string;
  iat: number;
  exp: number;
}

const encoder = new TextEncoder();
const decoder = new TextDecoder();

type RateLimitBucket = {
  count: number;
  resetAt: number;
};

const loginBuckets = new Map<string, RateLimitBucket>();
const actionNonceCache = new Map<string, number>();

const LOGIN_WINDOW_MS = 10 * 60 * 1000;
const LOGIN_MAX_ATTEMPTS = 5;
const NONCE_TTL_MS = 10 * 60 * 1000;
const MAX_TRACKED_KEYS = 2048;

function pruneLoginBuckets(nowMs: number) {
  if (loginBuckets.size <= MAX_TRACKED_KEYS) return;
  for (const [key, bucket] of loginBuckets) {
    if (bucket.resetAt <= nowMs) loginBuckets.delete(key);
  }
}

export function isLoginRateLimited(clientKey: string, nowMs: number): boolean {
  const bucket = loginBuckets.get(clientKey);
  if (!bucket) return false;
  if (bucket.resetAt <= nowMs) {
    loginBuckets.delete(clientKey);
    return false;
  }
  return bucket.count >= LOGIN_MAX_ATTEMPTS;
}

export function recordLoginFailure(clientKey: string, nowMs: number): void {
  pruneLoginBuckets(nowMs);
  const existing = loginBuckets.get(clientKey);
  if (!existing || existing.resetAt <= nowMs) {
    loginBuckets.set(clientKey, { count: 1, resetAt: nowMs + LOGIN_WINDOW_MS });
    return;
  }
  existing.count += 1;
}

export function clearLoginFailures(clientKey: string): void {
  loginBuckets.delete(clientKey);
}

export function claimActionIdempotencyKey(scope: string, nonce: string, nowMs: number): boolean {
  const trimmed = nonce.trim();
  if (!trimmed) return true;
  if (actionNonceCache.size > MAX_TRACKED_KEYS) {
    for (const [key, expiresAt] of actionNonceCache) {
      if (expiresAt <= nowMs) actionNonceCache.delete(key);
    }
  }
  const composite = `${scope}:${trimmed}`;
  const expiresAt = actionNonceCache.get(composite);
  if (expiresAt && expiresAt > nowMs) {
    return false;
  }
  actionNonceCache.set(composite, nowMs + NONCE_TTL_MS);
  return true;
}

function resolveSessionSecret(): string {
  const configured = (process.env.ADMIN_SESSION_SECRET || process.env.ADMIN_PASSWORD || "").trim();
  if (configured) return configured;
  return process.env.NODE_ENV === "production" ? "" : "peelpage-dev-admin-session-secret";
}

function toBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function fromBase64Url(input: string): Uint8Array | null {
  try {
    const padded = input.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (input.length % 4)) % 4);
    const binary = atob(padded);
    const out = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) {
      out[i] = binary.charCodeAt(i);
    }
    return out;
  } catch {
    return null;
  }
}

async function importHmacKey(secret: string): Promise<CryptoKey> {
  return globalThis.crypto.subtle.importKey(
    "raw",
    encoder.encode(secret) as BufferSource,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

export async function createAdminSessionToken(
  email: string,
  ttlSeconds: number = ADMIN_SESSION_TTL_SECONDS
): Promise<string> {
  const secret = resolveSessionSecret();
  if (!secret) {
    throw new Error("ADMIN_SESSION_SECRET or ADMIN_PASSWORD must be configured in production");
  }
  const now = Math.floor(Date.now() / 1000);
  const payload: AdminSessionPayload = {
    sub: email,
    iat: now,
    exp: now + ttlSeconds,
  };
  const payloadB64 = toBase64Url(encoder.encode(JSON.stringify(payload)));
  const key = await importHmacKey(secret);
  const sigBuffer = await globalThis.crypto.subtle.sign("HMAC", key, encoder.encode(payloadB64) as BufferSource);
  const sigB64 = toBase64Url(new Uint8Array(sigBuffer));
  return `${payloadB64}.${sigB64}`;
}

export async function verifyAdminSessionToken(
  token: string | undefined | null
): Promise<AdminSessionPayload | null> {
  if (!token) return null;
  const secret = resolveSessionSecret();
  if (!secret) return null;

  const dot = token.indexOf(".");
  if (dot <= 0 || dot !== token.lastIndexOf(".")) return null;

  const payloadB64 = token.slice(0, dot);
  const sigB64 = token.slice(dot + 1);
  if (!payloadB64 || !sigB64) return null;

  const sigBytes = fromBase64Url(sigB64);
  const payloadBytes = fromBase64Url(payloadB64);
  if (!sigBytes || !payloadBytes) return null;

  try {
    const key = await importHmacKey(secret);
    const valid = await globalThis.crypto.subtle.verify(
      "HMAC",
      key,
      sigBytes as BufferSource,
      encoder.encode(payloadB64) as BufferSource
    );
    if (!valid) return null;

    const parsed = JSON.parse(decoder.decode(payloadBytes)) as Partial<AdminSessionPayload>;
    const now = Math.floor(Date.now() / 1000);
    if (
      typeof parsed.sub !== "string" ||
      !parsed.sub.trim() ||
      typeof parsed.exp !== "number" ||
      !Number.isFinite(parsed.exp) ||
      parsed.exp <= now
    ) {
      return null;
    }
    return {
      sub: parsed.sub,
      iat: typeof parsed.iat === "number" ? parsed.iat : now,
      exp: parsed.exp,
    };
  } catch {
    return null;
  }
}

export function extractCookieValue(cookieHeader: string | null, name: string): string | null {
  if (!cookieHeader) return null;
  const parts = cookieHeader.split(";");
  for (const rawPart of parts) {
    const part = rawPart.trim();
    if (part.startsWith(`${name}=`)) {
      const rawVal = part.slice(name.length + 1);
      try {
        return decodeURIComponent(rawVal);
      } catch {
        return rawVal;
      }
    }
  }
  return null;
}

export async function verifyAdminRequest(request: Request): Promise<AdminSessionPayload | null> {
  const token = extractCookieValue(request.headers.get("cookie"), ADMIN_COOKIE_NAME);
  return verifyAdminSessionToken(token);
}

export async function requireAdminSession(): Promise<AdminSessionPayload> {
  const { cookies } = await import("next/headers");
  const { redirect } = await import("next/navigation");
  const jar = await cookies();
  const token = jar.get(ADMIN_COOKIE_NAME)?.value;
  const session = await verifyAdminSessionToken(token);
  if (!session) {
    return redirect("/login");
  }
  return session;
}
