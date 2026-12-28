export const ADMIN_COOKIE_NAME = "peel_admin";
export const ADMIN_SESSION_TTL_SECONDS = 60 * 60 * 4; // 4 hours

export interface AdminSessionPayload {
  sub: string;
  jti?: string;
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
const revokedSessionIds = new Map<string, number>();

const LOGIN_WINDOW_MS = 10 * 60 * 1000;
const LOGIN_MAX_ATTEMPTS = 5;
const NONCE_TTL_MS = 10 * 60 * 1000;
const MAX_TRACKED_KEYS = 2048;

function pruneLoginBuckets(nowMs: number) {
  if (loginBuckets.size <= MAX_TRACKED_KEYS) return;
  for (const [key, bucket] of loginBuckets) {
    if (bucket.resetAt <= nowMs) loginBuckets.delete(key);
  }
  // Enforce hard upper bound via oldest-key eviction to prevent memory growth under IP floods.
  while (loginBuckets.size >= MAX_TRACKED_KEYS) {
    const oldest = loginBuckets.keys().next().value;
    if (oldest === undefined) break;
    loginBuckets.delete(oldest);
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

export const MIN_IDEMPOTENCY_KEY_LENGTH = 8;
export const MAX_IDEMPOTENCY_KEY_LENGTH = 128;
const IDEMPOTENCY_KEY_PATTERN = /^[A-Za-z0-9._:-]+$/;
const DEV_SESSION_FALLBACK_SECRET = "peelpage-dev-admin-session-secret";
const emittedSecretWarnings = new Set<string>();

function warnSecretOnce(code: string, message: string): void {
  if (emittedSecretWarnings.has(code)) return;
  emittedSecretWarnings.add(code);
  console.warn(message);
}

export function resetSessionSecretWarnings(): void {
  emittedSecretWarnings.clear();
}

export function isValidIdempotencyKey(nonce: string | null | undefined): boolean {
  if (typeof nonce !== "string") return false;
  const trimmed = nonce.trim();
  if (trimmed.length < MIN_IDEMPOTENCY_KEY_LENGTH || trimmed.length > MAX_IDEMPOTENCY_KEY_LENGTH) {
    return false;
  }
  return IDEMPOTENCY_KEY_PATTERN.test(trimmed);
}

export function resolveClientKeyFromHeaders(
  reqHeaders: Pick<Headers, "get">,
  env: Record<string, string | undefined> = process.env
): string {
  const trustProxyRaw = (env.ADMIN_TRUST_PROXY || "").trim().toLowerCase();
  const trustProxy = trustProxyRaw === "true" || trustProxyRaw === "1";
  if (!trustProxy) {
    return "direct";
  }

  const trustCloudflare = (env.ADMIN_TRUST_CLOUDFLARE || "").trim().toLowerCase();
  if (trustCloudflare === "true" || trustCloudflare === "1") {
    const cfIp = (reqHeaders.get("cf-connecting-ip") || "").trim();
    if (cfIp) return cfIp;
  }

  const rawHops = (env.ADMIN_TRUSTED_PROXY_HOPS || "1").trim();
  const parsedHops = /^\d+$/.test(rawHops) ? Number.parseInt(rawHops, 10) : Number.NaN;
  const trustedHops = Number.isInteger(parsedHops) && parsedHops >= 1 ? parsedHops : 1;
  const xff = reqHeaders.get("x-forwarded-for") || "";
  const hops = xff
    .split(",")
    .map((entry) => entry.trim())
    .filter(Boolean);
  if (hops.length > 0) {
    const idx = Math.max(0, hops.length - trustedHops);
    return hops[idx] || "direct";
  }

  const realIp = (reqHeaders.get("x-real-ip") || "").trim();
  return realIp || "direct";
}

export function claimActionIdempotencyKey(scope: string, nonce: string, nowMs: number): boolean {
  const trimmed = nonce.trim();
  if (!isValidIdempotencyKey(trimmed)) return false;
  if (actionNonceCache.size > MAX_TRACKED_KEYS) {
    for (const [key, expiresAt] of actionNonceCache) {
      if (expiresAt <= nowMs) actionNonceCache.delete(key);
    }
    while (actionNonceCache.size >= MAX_TRACKED_KEYS) {
      const oldest = actionNonceCache.keys().next().value;
      if (oldest === undefined) break;
      actionNonceCache.delete(oldest);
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

export function releaseActionIdempotencyKey(scope: string, nonce: string): void {
  const trimmed = nonce.trim();
  if (!trimmed) return;
  actionNonceCache.delete(`${scope}:${trimmed}`);
}

export function resolveSessionSecret(env: Record<string, string | undefined> = process.env): string {
  const sessionSecret = (env.ADMIN_SESSION_SECRET || "").trim();
  const adminPassword = (env.ADMIN_PASSWORD || "").trim();
  const isProd = env.NODE_ENV === "production";

  if (sessionSecret) {
    if (adminPassword && sessionSecret === adminPassword) {
      warnSecretOnce(
        "secret_equals_password",
        "[peelpage-admin] SECURITY WARNING: ADMIN_SESSION_SECRET must not equal ADMIN_PASSWORD. Configure a dedicated random ADMIN_SESSION_SECRET."
      );
      if (isProd) {
        return "";
      }
      return DEV_SESSION_FALLBACK_SECRET;
    }
    if (isProd && sessionSecret.length < 32) {
      warnSecretOnce(
        "weak_prod_secret",
        "[peelpage-admin] SECURITY ERROR: ADMIN_SESSION_SECRET must be at least 32 characters in production."
      );
      return "";
    }
    return sessionSecret;
  }

  if (isProd) {
    warnSecretOnce(
      "missing_prod_secret",
      "[peelpage-admin] SECURITY ERROR: ADMIN_SESSION_SECRET is required in production. Refusing to fall back to the development session secret."
    );
    return "";
  }

  warnSecretOnce(
    "missing_fallback_secret",
    "[peelpage-admin] SECURITY WARNING: ADMIN_SESSION_SECRET is not set. Using local fallback secret; configure a dedicated ADMIN_SESSION_SECRET before deploying."
  );
  return DEV_SESSION_FALLBACK_SECRET;
}

export function getSessionCookieSecure(env: Record<string, string | undefined> = process.env): boolean {
  if (env.NODE_ENV !== "production") return false;
  const allowLocalStore = (env.ADMIN_ALLOW_LOCAL_STORE || "").trim().toLowerCase();
  const cookieSecure = (env.ADMIN_COOKIE_SECURE || "").trim().toLowerCase();
  if ((allowLocalStore === "1" || allowLocalStore === "true") && (cookieSecure === "false" || cookieSecure === "0")) {
    return false;
  }
  return true;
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

async function deriveSigningMaterial(secret: string): Promise<string> {
  const password = (process.env.ADMIN_PASSWORD || "").trim();
  if (!password) return secret;
  // Bind session signatures to the password digest so password rotation immediately invalidates old tokens.
  const digest = await globalThis.crypto.subtle.digest("SHA-256", encoder.encode(password) as BufferSource);
  const hashB64 = toBase64Url(new Uint8Array(digest));
  return `${secret}:${hashB64}`;
}

async function importHmacKey(secret: string): Promise<CryptoKey> {
  const material = await deriveSigningMaterial(secret);
  return globalThis.crypto.subtle.importKey(
    "raw",
    encoder.encode(material) as BufferSource,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"]
  );
}

export async function revokeAdminSessionToken(token: string | undefined | null): Promise<void> {
  const payload = await verifyAdminSessionToken(token);
  if (!payload?.jti) return;
  const nowSec = Math.floor(Date.now() / 1000);
  if (revokedSessionIds.size > MAX_TRACKED_KEYS) {
    for (const [id, exp] of revokedSessionIds) {
      if (exp <= nowSec) revokedSessionIds.delete(id);
    }
  }
  revokedSessionIds.set(payload.jti, payload.exp);
}

export async function createAdminSessionToken(
  email: string,
  ttlSeconds: number = ADMIN_SESSION_TTL_SECONDS
): Promise<string> {
  const secret = resolveSessionSecret();
  if (!secret) {
    throw new Error("ADMIN_SESSION_SECRET must be explicitly configured (and distinct from ADMIN_PASSWORD) in production");
  }
  const now = Math.floor(Date.now() / 1000);
  const payload: AdminSessionPayload = {
    sub: email,
    jti: globalThis.crypto.randomUUID(),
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
      parsed.exp <= now ||
      (typeof parsed.iat === "number" && parsed.iat > now + 60)
    ) {
      return null;
    }
    if (typeof parsed.jti === "string" && parsed.jti) {
      const revokedExp = revokedSessionIds.get(parsed.jti);
      if (revokedExp && revokedExp > now) {
        return null;
      }
    }
    return {
      sub: parsed.sub,
      jti: typeof parsed.jti === "string" ? parsed.jti : undefined,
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
