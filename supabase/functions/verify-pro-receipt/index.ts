import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

const PRO_PRODUCT_IDS = new Set([
  "peelpage.pro.weekly",
  "peelpage.pro.monthly",
  "peelpage.pro.annual", "peelpage.pro.yearly",
  "peelpage.pro.lifetime",
]);

interface VerifyPayload {
  platform?: "ios" | "android";
  signed_transaction_jws?: string;
  purchase_token?: string;
  product_id?: string;
}

interface VerifiedEntitlement {
  isPro: boolean;
  isLifetime: boolean;
  expiresAt: string | null;
  productId: string | null;
}

async function verifyViaRevenueCat(appUserId: string): Promise<VerifiedEntitlement | null> {
  const apiKey = (Deno.env.get("REVENUECAT_SECRET_API_KEY") ?? "").trim();
  if (!apiKey) return null;

  const res = await fetch(
    `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(appUserId)}`,
    {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        Accept: "application/json",
      },
    }
  );
  if (!res.ok) return null;

  const data = await res.json();
  const subscriber = data?.subscriber;
  if (!subscriber || typeof subscriber !== "object") return null;

  const entitlementId = (Deno.env.get("REVENUECAT_PRO_ENTITLEMENT_ID") ?? "pro").trim();
  const ent = subscriber.entitlements?.[entitlementId];
  if (!ent) {
    return { isPro: false, isLifetime: false, expiresAt: null, productId: null };
  }

  const productId = typeof ent.product_identifier === "string" ? ent.product_identifier : null;
  const expiresRaw = typeof ent.expires_date === "string" ? ent.expires_date : null;
  const isLifetime = productId === "peelpage.pro.lifetime" || expiresRaw === null;
  const isActive = isLifetime || (expiresRaw !== null && Date.parse(expiresRaw) > Date.now());
  return {
    isPro: isActive,
    isLifetime: isActive && isLifetime,
    expiresAt: isLifetime ? null : expiresRaw,
    productId,
  };
}

async function verifyAppleTransactionViaAppStoreAPI(
  signedTransactionJws: string
): Promise<VerifiedEntitlement | null> {
  const appStoreToken = (Deno.env.get("APPLE_APP_STORE_SERVER_API_BEARER") ?? "").trim();
  if (!appStoreToken) return null;

  const parts = signedTransactionJws.split(".");
  if (parts.length !== 3) return null;

  let transactionId = "";
  let environment = "Production";
  try {
    const padded = parts[1].replace(/-/g, "+").replace(/_/g, "/");
    const decoded = JSON.parse(atob(padded));
    transactionId = String(decoded.transactionId ?? "");
    environment = String(decoded.environment ?? "Production");
  } catch {
    return null;
  }
  if (!transactionId) return null;

  const host =
    environment === "Sandbox"
      ? "https://api.storekit-sandbox.itunes.apple.com"
      : "https://api.storekit.itunes.apple.com";
  const res = await fetch(`${host}/inApps/v1/transactions/${encodeURIComponent(transactionId)}`, {
    headers: { Authorization: `Bearer ${appStoreToken}` },
  });
  if (!res.ok) return null;

  const payload = await res.json();
  const serverJws = String(payload?.signedTransactionInfo ?? "");
  const serverParts = serverJws.split(".");
  if (serverParts.length !== 3) return null;

  try {
    const padded = serverParts[1].replace(/-/g, "+").replace(/_/g, "/");
    const tx = JSON.parse(atob(padded));
    const expectedBundleId = (Deno.env.get("APPLE_BUNDLE_ID") ?? "com.peelpage.penguinjournal").trim();
    if (tx.bundleId !== expectedBundleId) return null;
    const productId = String(tx.productId ?? "");
    if (!PRO_PRODUCT_IDS.has(productId)) return null;
    if (tx.revocationDate) {
      return { isPro: false, isLifetime: false, expiresAt: null, productId };
    }
    const isLifetime = productId === "peelpage.pro.lifetime" || !tx.expiresDate;
    const expiresMs = typeof tx.expiresDate === "number" ? tx.expiresDate : null;
    const expiresAt = expiresMs ? new Date(expiresMs).toISOString() : null;
    const isActive = isLifetime || (expiresMs !== null && expiresMs > Date.now());
    return {
      isPro: isActive,
      isLifetime: isActive && isLifetime,
      expiresAt: isLifetime ? null : expiresAt,
      productId,
    };
  } catch {
    return null;
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("method", { status: 405 });
  }
  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  let body: VerifyPayload;
  try {
    body = await req.json();
  } catch {
    return Response.json({ error: "BAD_BODY" }, { status: 400 });
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userErr } = await userClient.auth.getUser();
  if (userErr || !userData?.user?.id) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }
  const userId = userData.user.id;

  const adminClient = createClient(supabaseUrl, serviceRoleKey);
  const { data: profile, error: profErr } = await adminClient
    .from("user_profiles")
    .select("revenuecat_app_user_id")
    .eq("id", userId)
    .single();
  if (profErr || !profile) {
    return Response.json({ error: "USER_NOT_FOUND" }, { status: 404 });
  }

  // Prefer RevenueCat authoritative subscriber state; fall back to Apple App Store Server API.
  let verified = await verifyViaRevenueCat(profile.revenuecat_app_user_id);
  if (!verified && body.platform === "ios" && body.signed_transaction_jws) {
    verified = await verifyAppleTransactionViaAppStoreAPI(body.signed_transaction_jws);
  }
  if (!verified) {
    return Response.json({ error: "RECEIPT_VERIFICATION_UNAVAILABLE" }, { status: 422 });
  }

  const { data: syncData, error: syncErr } = await adminClient.rpc("service_sync_pro_status", {
    p_user_id: userId,
    p_is_pro: verified.isPro,
    p_is_lifetime: verified.isLifetime,
    p_expires_at: verified.expiresAt,
    p_product_id: verified.productId,
  });
  if (syncErr) {
    return Response.json({ error: "ENTITLEMENT_SYNC_FAILED" }, { status: 500 });
  }
  return Response.json(syncData);
});
