import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { importPKCS8, SignJWT } from "npm:jose@5.10.0";
import { appleResult, lifetime, playResult, products, revenueCatResult, transactionInfo, type StoreResult } from "./store.ts";

const env = (key: string) => Deno.env.get(key)?.trim() ?? "";
const allowTest = env("ALLOW_STORE_TEST_PURCHASES") === "true";
const packageId = "com.peelpage.penguinjournal";
const googleOAuth = "https://oauth2.googleapis.com/token";

async function lookup(url: string, bearer: string) {
  const res = await fetch(url, {
    headers: { Authorization: "Bearer " + bearer, Accept: "application/json" },
    redirect: "error", signal: AbortSignal.timeout(9000),
  });
  return res.ok ? await res.json() : null;
}

async function googleToken() {
  const service = JSON.parse(env("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON"));
  const key = await importPKCS8(service.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/androidpublisher" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" }).setIssuer(service.client_email)
    .setAudience(googleOAuth).setIssuedAt().setExpirationTime("5m").sign(key);
  const res = await fetch(googleOAuth, {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(9000),
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!res.ok) throw new Error("OAuth unavailable");
  return (await res.json()).access_token;
}

async function verify(body: Record<string, unknown>, owner: string): Promise<StoreResult | null> {
  const product = body.product_id;
  if (product != null && (typeof product !== "string" || !products.has(product))) return null;
  if (typeof product === "string" && body.platform === "android" && env("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON")) {
    const token = body.purchase_token;
    if (typeof token !== "string" || !token || token.length > 4096 || /^\.{1,2}$/.test(token)) return null;
    const resource = product === lifetime ? "products/" + product : "subscriptionsv2";
    const url = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/" +
      packageId + "/purchases/" + resource + "/tokens/" + encodeURIComponent(token);
    const data = await lookup(url, await googleToken());
    return data ? playResult(data, owner, product, token, allowTest) : null;
  }
  if (typeof product === "string" && body.platform === "ios" && env("APPLE_APP_STORE_SERVER_API_BEARER")) {
    const hint = transactionInfo(body.signed_transaction_jws);
    const id = hint.transactionId;
    if (typeof id !== "string" || !/^\d{1,32}$/.test(id)) return null;
    const sandbox = hint.environment === "Sandbox";
    if (sandbox && !allowTest) return null;
    const host = sandbox ? "api.storekit-sandbox.apple.com" : "api.storekit.apple.com";
    const res = await lookup("https://" + host + "/inApps/v1/transactions/" + id, env("APPLE_APP_STORE_SERVER_API_BEARER"));
    return appleResult(transactionInfo(res?.signedTransactionInfo), owner, product, id,
      env("APPLE_BUNDLE_ID") || packageId, sandbox ? "Sandbox" : "Production");
  }
  const rcKey = env("REVENUECAT_SECRET_API_KEY");
  if (!rcKey) return null;
  const data = await lookup("https://api.revenuecat.com/v1/subscribers/" + encodeURIComponent(owner), rcKey);
  const subscriber = data?.subscriber;
  const entitlement = subscriber?.entitlements?.[env("REVENUECAT_PRO_ENTITLEMENT_ID") || "pro"];
  if (!entitlement) return null;
  const sku = entitlement.product_identifier;
  const purchase = sku === lifetime ? subscriber.non_subscriptions?.[sku]?.at(-1) : subscriber.subscriptions?.[sku];
  if (!purchase || purchase.refunded_at) return null;
  return revenueCatResult({ ...entitlement, is_sandbox: purchase.is_sandbox }, owner, allowTest);
}

Deno.serve(async (req) => {
  const fail = (error: string, status: number) => Response.json({ error }, { status });
  if (req.method !== "POST") return fail("METHOD", 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("UNAUTHORIZED", 401);
  const body = await req.json().catch(() => null);
  if (!body || !["ios", "android"].includes(body.platform)) return fail("BAD_BODY", 400);
  const url = env("SUPABASE_URL");
  const client = createClient(url, env("SUPABASE_ANON_KEY"), { global: { headers: { Authorization: auth } } });
  const { data, error } = await client.auth.getUser();
  if (error || !data.user) return fail("UNAUTHORIZED", 401);
  const owner = data.user.id;
  const checkedAt = new Date().toISOString();
  try {
    const result = await verify(body, owner);
    if (!result) return fail("RECEIPT_VERIFICATION_UNAVAILABLE", 422);
    const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(result.reference));
    const key = Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, "0")).join("");
    const admin = createClient(url, env("SUPABASE_SERVICE_ROLE_KEY"));
    const sync = await admin.rpc("service_record_store_purchase", {
      p_user_id: owner, p_receipt_key: result.source + ":" + key, p_product_id: result.product,
      p_active: result.active, p_expires_at: result.expiry, p_checked_at: checkedAt,
    });
    return sync.error ? fail("ENTITLEMENT_SYNC_FAILED", 409) : Response.json(sync.data);
  } catch {
    return fail("STORE_UNAVAILABLE", 503);
  }
});
