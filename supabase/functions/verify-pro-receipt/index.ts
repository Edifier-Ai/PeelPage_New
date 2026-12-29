import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { checkSlidingRateLimit, readJsonBodyWithLimit } from "../_shared/security.ts";
import {
  APPLE_BUNDLE_ID_DEFAULT,
  hasAppleVerificationCredentials,
  lookupAppleTransaction,
} from "./apple.ts";
import {
  acknowledgeGooglePlayPurchase,
  fetchGooglePlayAccessToken,
  lookupGooglePlayPurchase,
  PLAY_PACKAGE_ID,
  receiptKeyFor,
} from "./play.ts";
import {
  appleResult,
  lifetime,
  oneTimeProducts,
  playResult,
  products,
  revenueCatResult,
  starterPack,
  transactionInfo,
  type AllowedOwner,
  type StoreResult,
} from "./store.ts";

const env = (key: string) => Deno.env.get(key)?.trim() ?? "";
const allowTest = env("ALLOW_STORE_TEST_PURCHASES") === "true";
const MAX_RECEIPT_BODY_BYTES = 32 * 1024;
const VERIFY_RATE_LIMIT_PER_MIN = 8;
const VERIFY_RATE_WINDOW_MS = 60_000;

function isAnonymousAuthUser(user: unknown): boolean {
  if (!user || typeof user !== "object") return false;
  const u = user as { is_anonymous?: boolean; app_metadata?: { provider?: string; providers?: string[] } };
  if (u.is_anonymous === true) return true;
  const providers = Array.isArray(u.app_metadata?.providers) ? u.app_metadata.providers : [];
  return providers.length === 0 && (!u.app_metadata?.provider || u.app_metadata.provider === "anonymous");
}

async function lookup(url: string, bearer: string) {
  const res = await fetch(url, {
    headers: { Authorization: "Bearer " + bearer, Accept: "application/json" },
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  return res.ok ? await res.json() : null;
}

async function verify(
  body: Record<string, unknown>,
  owner: string,
  allowedOwners: AllowedOwner,
): Promise<{ result: StoreResult; playAccessToken: string | null } | null> {
  const product = body.product_id;
  if (product != null && (typeof product !== "string" || !products.has(product))) return null;
  const playSa = env("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON");
  if (typeof product === "string" && body.platform === "android") {
    if (playSa) {
      const token = body.purchase_token;
      if (typeof token !== "string" || !token || token.length > 4096 || /^\.{1,2}$/.test(token)) return null;
      const accessToken = await fetchGooglePlayAccessToken(playSa);
      const data = await lookupGooglePlayPurchase(
        accessToken,
        PLAY_PACKAGE_ID,
        product,
        token,
        oneTimeProducts.has(product),
      );
      const parsed = data ? playResult(data, allowedOwners, product, token, allowTest) : null;
      return parsed ? { result: parsed, playAccessToken: accessToken } : null;
    }
  }
  const hasAppleCreds = hasAppleVerificationCredentials(env);
  if (typeof product === "string" && body.platform === "ios") {
    if (hasAppleCreds) {
      const hint = transactionInfo(body.signed_transaction_jws);
      const id = hint.transactionId;
      if (typeof id !== "string" || !/^\d{1,32}$/.test(id)) return null;
      const lookedUp = await lookupAppleTransaction({
        transactionId: id,
        hintedEnvironment: typeof hint.environment === "string" ? hint.environment : null,
        getEnv: env,
      });
      if (!lookedUp) return null;
      const parsed = appleResult(
        transactionInfo(lookedUp.signedTransactionInfo),
        allowedOwners,
        product,
        id,
        env("APPLE_BUNDLE_ID") || APPLE_BUNDLE_ID_DEFAULT,
        lookedUp.environment,
      );
      return parsed ? { result: parsed, playAccessToken: null } : null;
    }
  }
  if (body.platform === "android" && playSa) return null;
  if (body.platform === "ios" && hasAppleCreds) return null;
  const rcKey = env("REVENUECAT_SECRET_API_KEY");
  if (!rcKey) return null;
  const data = await lookup("https://api.revenuecat.com/v1/subscribers/" + encodeURIComponent(owner), rcKey);
  const subscriber = data?.subscriber;
  const entitlement = subscriber?.entitlements?.[env("REVENUECAT_PRO_ENTITLEMENT_ID") || "pro"];
  if (!entitlement) return null;
  const sku = entitlement.product_identifier;
  const purchase = sku === lifetime ? subscriber.non_subscriptions?.[sku]?.at(-1) : subscriber.subscriptions?.[sku];
  if (!purchase || purchase.refunded_at) return null;
  const parsed = revenueCatResult({ ...entitlement, is_sandbox: purchase.is_sandbox }, owner, allowTest);
  return parsed ? { result: parsed, playAccessToken: null } : null;
}

Deno.serve(async (req) => {
  const fail = (error: string, status: number) => Response.json({ error }, { status });
  if (req.method !== "POST") return fail("METHOD", 405);
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return fail("UNAUTHORIZED", 401);
  const parsedBody = await readJsonBodyWithLimit(req, MAX_RECEIPT_BODY_BYTES);
  if (!parsedBody.ok) return fail(parsedBody.error, parsedBody.status);
  const body = parsedBody.value && typeof parsedBody.value === "object" && !Array.isArray(parsedBody.value)
    ? parsedBody.value as Record<string, unknown>
    : null;
  if (!body || !["ios", "android"].includes(String(body.platform ?? ""))) return fail("BAD_BODY", 400);
  const url = env("SUPABASE_URL");
  const anonKey = env("SUPABASE_ANON_KEY");
  const client = createClient(url, anonKey, { global: { headers: { Authorization: auth } } });
  const { data, error } = await client.auth.getUser();
  if (error || !data.user) return fail("UNAUTHORIZED", 401);
  const owner = data.user.id;
  const limit = checkSlidingRateLimit(`verify:${owner}`, VERIFY_RATE_LIMIT_PER_MIN, VERIFY_RATE_WINDOW_MS);
  if (!limit.allowed) {
    return Response.json(
      { error: "RATE_LIMITED" },
      { status: 429, headers: { "Retry-After": String(limit.retryAfterSeconds) } },
    );
  }
  const admin = createClient(url, env("SUPABASE_SERVICE_ROLE_KEY"));

  // Unified anonymous -> Apple/Google account linking & asset/receipt merge (P0-06).
  if (body.action === "link_anonymous") {
    const prevToken = typeof body.previous_access_token === "string" ? body.previous_access_token.trim() : "";
    if (!prevToken) return fail("PREVIOUS_TOKEN_REQUIRED", 400);
    if (isAnonymousAuthUser(data.user)) return fail("TARGET_MUST_BE_LINKED", 400);
    const prevClient = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${prevToken}` } },
    });
    const prevRes = await prevClient.auth.getUser();
    if (prevRes.error || !prevRes.data.user) return fail("INVALID_PREVIOUS_TOKEN", 401);
    if (!isAnonymousAuthUser(prevRes.data.user)) return fail("SOURCE_MUST_BE_ANONYMOUS", 409);
    const aliasId = prevRes.data.user.id;
    if (aliasId.toLowerCase() === owner.toLowerCase()) {
      return Response.json({ ok: true, status: "same_user", primary_user_id: owner });
    }
    const linkRes = await admin.rpc("service_link_anonymous_account", {
      p_alias_user_id: aliasId,
      p_primary_user_id: owner,
    });
    if (linkRes.error) return fail("LINK_FAILED", 500);
    const linkObj = linkRes.data && typeof linkRes.data === "object"
      ? linkRes.data as Record<string, unknown>
      : { status: "linked" };
    return Response.json({ ok: true, ...linkObj });
  }

  const checkedAt = new Date().toISOString();
  try {
    const aliasRes = await admin.rpc("service_list_account_aliases", { p_user_id: owner });
    const allowedOwners = new Set<string>([owner.toLowerCase()]);
    if (!aliasRes.error && Array.isArray(aliasRes.data)) {
      for (const uid of aliasRes.data) {
        if (typeof uid === "string" && uid.trim()) {
          allowedOwners.add(uid.trim().toLowerCase());
        }
      }
    }

    const verified = await verify(body, owner, allowedOwners);
    if (!verified) return fail("RECEIPT_VERIFICATION_UNAVAILABLE", 422);
    const { result, playAccessToken } = verified;
    const receiptKey = await receiptKeyFor(result.source, result.reference);
    const isStarterPack = result.product === starterPack;
    const sync = isStarterPack
      ? await admin.rpc("service_record_starter_pack_purchase", {
        p_user_id: owner,
        p_receipt_key: receiptKey,
        p_active: result.active,
        p_checked_at: checkedAt,
      })
      : await admin.rpc("service_record_store_purchase", {
        p_user_id: owner,
        p_receipt_key: receiptKey,
        p_product_id: result.product,
        p_active: result.active,
        p_expires_at: result.expiry,
        p_checked_at: checkedAt,
      });
    if (sync.error) return fail("ENTITLEMENT_SYNC_FAILED", 409);

    if (!isStarterPack && result.source === "android" && result.linkedPurchaseToken) {
      const linkedKey = await receiptKeyFor("android", result.linkedPurchaseToken);
      await admin.rpc("service_deactivate_store_receipt", {
        p_receipt_key: linkedKey,
        p_checked_at: checkedAt,
      });
    }

    let acknowledged = !result.needsAcknowledge;
    if (result.source === "android" && result.active && result.needsAcknowledge && playAccessToken) {
      acknowledged = await acknowledgeGooglePlayPurchase(
        playAccessToken,
        PLAY_PACKAGE_ID,
        result.product,
        result.reference,
        oneTimeProducts.has(result.product),
      ).catch(() => false);
    }

    const syncObj = sync.data && typeof sync.data === "object" ? sync.data as Record<string, unknown> : {};
    return Response.json({
      ...syncObj,
      active: result.active,
      product_id: result.product,
      expires_at: result.expiry,
      acknowledged,
    });
  } catch {
    return fail("STORE_UNAVAILABLE", 503);
  }
});
