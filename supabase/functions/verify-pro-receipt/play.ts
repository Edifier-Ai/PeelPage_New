import { importPKCS8, SignJWT } from "npm:jose@5.10.0";

export const PLAY_PACKAGE_ID = "com.peelpage.penguinjournal";
const GOOGLE_OAUTH_URL = "https://oauth2.googleapis.com/token";
const ANDROID_PUBLISHER_BASE = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/";

export async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

export async function receiptKeyFor(source: "ios" | "android" | "rc", reference: string): Promise<string> {
  return source + ":" + (await sha256Hex(reference));
}

let cachedOAuthToken: { saHash: string; token: string; expiresAtMs: number } | null = null;

export async function fetchGooglePlayAccessToken(serviceAccountJson: string): Promise<string> {
  const saHash = await sha256Hex(serviceAccountJson);
  const nowMs = Date.now();
  if (cachedOAuthToken && cachedOAuthToken.saHash === saHash && cachedOAuthToken.expiresAtMs - 60_000 > nowMs) {
    return cachedOAuthToken.token;
  }

  const service = JSON.parse(serviceAccountJson);
  const key = await importPKCS8(service.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/androidpublisher" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(service.client_email)
    .setAudience(GOOGLE_OAUTH_URL)
    .setIssuedAt()
    .setExpirationTime("5m")
    .sign(key);
  const res = await fetch(GOOGLE_OAUTH_URL, {
    method: "POST",
    redirect: "error",
    signal: AbortSignal.timeout(9000),
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!res.ok) throw new Error("OAuth unavailable");
  const json = await res.json();
  const accessToken = typeof json.access_token === "string" ? json.access_token : "";
  if (!accessToken) throw new Error("OAuth unavailable");
  const expiresInSec = typeof json.expires_in === "number" && json.expires_in > 120 ? json.expires_in : 300;
  cachedOAuthToken = {
    saHash,
    token: accessToken,
    expiresAtMs: nowMs + expiresInSec * 1000,
  };
  return accessToken;
}

export async function lookupGooglePlayPurchase(
  accessToken: string,
  packageId: string,
  product: string | null,
  token: string,
  isLifetime: boolean,
): Promise<Record<string, unknown> | null> {
  const resource = isLifetime && product
    ? "products/" + encodeURIComponent(product)
    : "subscriptionsv2";
  const url = ANDROID_PUBLISHER_BASE + encodeURIComponent(packageId) +
    "/purchases/" + resource + "/tokens/" + encodeURIComponent(token);
  const res = await fetch(url, {
    headers: { Authorization: "Bearer " + accessToken, Accept: "application/json" },
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  return res.ok ? await res.json() : null;
}

export async function acknowledgeGooglePlayPurchase(
  accessToken: string,
  packageId: string,
  product: string,
  token: string,
  isLifetime: boolean,
): Promise<boolean> {
  const kind = isLifetime ? "products" : "subscriptions";
  const url = ANDROID_PUBLISHER_BASE + encodeURIComponent(packageId) +
    "/purchases/" + kind + "/" + encodeURIComponent(product) +
    "/tokens/" + encodeURIComponent(token) + ":acknowledge";
  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: "Bearer " + accessToken,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: "{}",
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  return res.ok;
}
