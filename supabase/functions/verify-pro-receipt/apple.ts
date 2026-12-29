export const APPLE_BUNDLE_ID_DEFAULT = "com.peelpage.penguinjournal";
// SHA-256 DER fingerprint of Apple Root CA - G3 (official root for App Store Server Notifications V2 JWS x5c chains).
export const APPLE_ROOT_CA_G3_SHA256 = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
const APPLE_PROD_HOST = "api.storekit.apple.com";
const APPLE_SANDBOX_HOST = "api.storekit-sandbox.apple.com";
const JWT_LIFETIME_SECONDS = 900;
const JWT_REFRESH_BUFFER_SECONDS = 60;

export type AppleEnvironment = "Production" | "Sandbox";

export interface AppleJwtCredentials {
  issuerId: string;
  keyId: string;
  privateKeyPem: string;
  bundleId: string;
}

export interface AppleTransactionLookupResult {
  environment: AppleEnvironment;
  signedTransactionInfo: string;
}

export interface AppleSubscriptionGraceResult {
  environment: AppleEnvironment;
  gracePeriodExpiresDateMs: number | null;
  status: number | null;
}

const encoder = new TextEncoder();
let cachedAppleJwt: { fingerprint: string; token: string; expiresAtSec: number } | null = null;

function base64UrlEncodeBytes(bytes: Uint8Array): string {
  let binary = "";
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function base64UrlEncodeJson(obj: Record<string, unknown>): string {
  return base64UrlEncodeBytes(encoder.encode(JSON.stringify(obj)));
}

function pemToPkcs8Bytes(rawPem: string): ArrayBuffer {
  const normalized = rawPem
    .replace(/\\n/g, "\n")
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

function base64ToBytes(b64: string): Uint8Array {
  const binary = atob(b64.replace(/\s+/g, ""));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

async function sha256HexBytes(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256Hex(value: string): Promise<string> {
  return await sha256HexBytes(encoder.encode(value));
}

export function extractJwsHeader(jws: string): Record<string, unknown> | null {
  const parts = jws.split(".");
  if (parts.length !== 3) return null;
  try {
    const encoded = parts[0].replace(/-/g, "+").replace(/_/g, "/");
    const parsed = JSON.parse(atob(encoded));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? parsed as Record<string, unknown>
      : null;
  } catch {
    return null;
  }
}

export function derBase64ToPem(derBase64: string): string {
  const clean = derBase64.replace(/\s+/g, "");
  const chunks = clean.match(/.{1,64}/g) ?? [clean];
  return `-----BEGIN CERTIFICATE-----\n${chunks.join("\n")}\n-----END CERTIFICATE-----`;
}

export async function verifyAppleX5cChainRoot(jws: string): Promise<{
  ok: boolean;
  x5c?: string[];
  alg?: string;
}> {
  const header = extractJwsHeader(jws);
  if (!header) return { ok: false };
  const alg = typeof header.alg === "string" ? header.alg : "";
  if (alg !== "ES256") return { ok: false };
  const rawX5c = header.x5c;
  if (!Array.isArray(rawX5c) || rawX5c.length < 2) return { ok: false };
  const x5c = rawX5c.filter((c): c is string => typeof c === "string" && c.trim().length > 0);
  if (x5c.length !== rawX5c.length) return { ok: false };
  try {
    const rootBytes = base64ToBytes(x5c[x5c.length - 1]);
    const rootFp = await sha256HexBytes(rootBytes);
    if (rootFp !== APPLE_ROOT_CA_G3_SHA256) return { ok: false };
    return { ok: true, x5c, alg };
  } catch {
    return { ok: false };
  }
}

export function resetAppleJwtCacheForTests(): void {
  cachedAppleJwt = null;
}

export function readAppleJwtCredentials(
  getEnv: (key: string) => string | undefined,
): AppleJwtCredentials | null {
  const issuerId = (getEnv("APPLE_APP_STORE_ISSUER_ID") ?? "").trim();
  const keyId = (getEnv("APPLE_APP_STORE_KEY_ID") ?? "").trim();
  const privateKeyPem = (getEnv("APPLE_APP_STORE_PRIVATE_KEY") ?? "").trim();
  if (!issuerId || !keyId || !privateKeyPem) return null;
  const bundleId = (getEnv("APPLE_BUNDLE_ID") ?? "").trim() || APPLE_BUNDLE_ID_DEFAULT;
  return { issuerId, keyId, privateKeyPem, bundleId };
}

export function hasAppleVerificationCredentials(
  getEnv: (key: string) => string | undefined,
): boolean {
  if (readAppleJwtCredentials(getEnv) !== null) return true;
  return Boolean((getEnv("APPLE_APP_STORE_SERVER_API_BEARER") ?? "").trim());
}

export function isAppleSandboxAllowed(
  getEnv: (key: string) => string | undefined,
): boolean {
  if ((getEnv("ALLOW_STORE_TEST_PURCHASES") ?? "").trim() === "true") return true;
  // Apple App Store Review executes production binaries against Sandbox StoreKit receipts.
  return (getEnv("ALLOW_APPLE_SANDBOX_FALLBACK") ?? "").trim().toLowerCase() !== "false";
}

export async function signAppleAppStoreJwt(
  creds: AppleJwtCredentials,
  nowSec: number = Math.floor(Date.now() / 1000),
): Promise<string> {
  const fingerprint = await sha256Hex(`${creds.issuerId}:${creds.keyId}:${creds.bundleId}:${creds.privateKeyPem}`);
  if (
    cachedAppleJwt &&
    cachedAppleJwt.fingerprint === fingerprint &&
    cachedAppleJwt.expiresAtSec - JWT_REFRESH_BUFFER_SECONDS > nowSec
  ) {
    return cachedAppleJwt.token;
  }

  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToPkcs8Bytes(creds.privateKeyPem),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );

  const exp = nowSec + JWT_LIFETIME_SECONDS;
  const header = base64UrlEncodeJson({ alg: "ES256", kid: creds.keyId, typ: "JWT" });
  const payload = base64UrlEncodeJson({
    iss: creds.issuerId,
    iat: nowSec,
    exp,
    aud: "appstoreconnect-v1",
    bid: creds.bundleId,
  });
  const signingInput = `${header}.${payload}`;
  const signatureBuffer = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    key,
    encoder.encode(signingInput),
  );
  const token = `${signingInput}.${base64UrlEncodeBytes(new Uint8Array(signatureBuffer))}`;
  cachedAppleJwt = { fingerprint, token, expiresAtSec: exp };
  return token;
}

export async function resolveAppleApiBearer(
  getEnv: (key: string) => string | undefined,
  nowSec?: number,
): Promise<string | null> {
  const creds = readAppleJwtCredentials(getEnv);
  if (creds) {
    return await signAppleAppStoreJwt(creds, nowSec);
  }
  const legacyBearer = (getEnv("APPLE_APP_STORE_SERVER_API_BEARER") ?? "").trim();
  return legacyBearer || null;
}

export async function lookupAppleTransaction(params: {
  transactionId: string;
  hintedEnvironment?: string | null;
  getEnv: (key: string) => string | undefined;
  fetcher?: typeof fetch;
}): Promise<AppleTransactionLookupResult | null> {
  const { transactionId, hintedEnvironment, getEnv } = params;
  if (!/^\d{1,32}$/.test(transactionId)) return null;

  const bearer = await resolveAppleApiBearer(getEnv);
  if (!bearer) return null;

  const allowSandbox = isAppleSandboxAllowed(getEnv);
  const hintedSandbox = hintedEnvironment === "Sandbox";
  if (hintedSandbox && !allowSandbox) {
    return await querySingleEnvironment(transactionId, "Production", bearer, params.fetcher ?? fetch);
  }

  const order: AppleEnvironment[] = hintedSandbox
    ? ["Sandbox", "Production"]
    : (allowSandbox ? ["Production", "Sandbox"] : ["Production"]);

  for (const environment of order) {
    const found = await querySingleEnvironment(transactionId, environment, bearer, params.fetcher ?? fetch);
    if (found) return found;
  }
  return null;
}

export async function lookupAppleSubscriptionStatus(params: {
  originalTransactionId: string;
  environment: AppleEnvironment;
  getEnv: (key: string) => string | undefined;
  fetcher?: typeof fetch;
}): Promise<AppleSubscriptionGraceResult | null> {
  const { originalTransactionId, environment, getEnv } = params;
  if (!/^\d{1,32}$/.test(originalTransactionId)) return null;
  const bearer = await resolveAppleApiBearer(getEnv);
  if (!bearer) return null;

  const host = environment === "Sandbox" ? APPLE_SANDBOX_HOST : APPLE_PROD_HOST;
  const fetcher = params.fetcher ?? fetch;
  const res = await fetcher(`https://${host}/inApps/v1/subscriptions/${originalTransactionId}`, {
    headers: { Authorization: `Bearer ${bearer}`, Accept: "application/json" },
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  if (res.status === 404) return null;
  if (!res.ok) {
    if (res.status >= 500 || res.status === 429) {
      throw new Error(`APPLE_API_${res.status}`);
    }
    return null;
  }
  const body = await res.json();
  const groups = Array.isArray(body?.data) ? body.data : [];
  let bestGraceMs: number | null = null;
  let resolvedStatus: number | null = null;
  for (const group of groups) {
    const lastTx = Array.isArray(group?.lastTransactions) ? group.lastTransactions : [];
    for (const item of lastTx) {
      if (item?.originalTransactionId !== originalTransactionId) continue;
      if (typeof item?.status === "number") {
        resolvedStatus = item.status;
      }
      if (typeof item?.signedRenewalInfo === "string") {
        const parts = item.signedRenewalInfo.split(".");
        if (parts.length === 3) {
          try {
            const payload = JSON.parse(atob(parts[1].replace(/-/g, "+").replace(/_/g, "/")));
            if (typeof payload?.gracePeriodExpiresDate === "number" && Number.isFinite(payload.gracePeriodExpiresDate)) {
              if (bestGraceMs === null || payload.gracePeriodExpiresDate > bestGraceMs) {
                bestGraceMs = payload.gracePeriodExpiresDate;
              }
            }
          } catch {
            // Ignore malformed renewal info payload.
          }
        }
      }
    }
  }
  return { environment, gracePeriodExpiresDateMs: bestGraceMs, status: resolvedStatus };
}

async function querySingleEnvironment(
  transactionId: string,
  environment: AppleEnvironment,
  bearer: string,
  fetcher: typeof fetch,
): Promise<AppleTransactionLookupResult | null> {
  const host = environment === "Sandbox" ? APPLE_SANDBOX_HOST : APPLE_PROD_HOST;
  const res = await fetcher(`https://${host}/inApps/v1/transactions/${transactionId}`, {
    headers: { Authorization: `Bearer ${bearer}`, Accept: "application/json" },
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  if (res.status === 404) return null;
  if (!res.ok) {
    if (res.status >= 500 || res.status === 429) {
      throw new Error(`APPLE_API_${res.status}`);
    }
    return null;
  }
  const body = await res.json();
  const signed = typeof body?.signedTransactionInfo === "string" ? body.signedTransactionInfo : "";
  if (!signed) return null;
  return { environment, signedTransactionInfo: signed };
}
