import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const ACTIVE = new Set([
  "INITIAL_PURCHASE",
  "RENEWAL",
  "UNCANCELLATION",
  "NON_RENEWING_PURCHASE",
  "PRODUCT_CHANGE",
  "EXPIRATION",
]);

const encoder = new TextEncoder();

async function timingSafeEqualString(a: string, b: string): Promise<boolean> {
  const [hashA, hashB] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(a)),
    crypto.subtle.digest("SHA-256", encoder.encode(b)),
  ]);
  const bytesA = new Uint8Array(hashA);
  const bytesB = new Uint8Array(hashB);
  let diff = a.length === b.length ? 0 : 1;
  for (let i = 0; i < bytesA.length; i++) {
    diff |= bytesA[i] ^ bytesB[i];
  }
  return diff === 0;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("method", { status: 405 });
  }

  const expected = (Deno.env.get("REVENUECAT_WEBHOOK_SECRET") ?? "").trim();
  const header = req.headers.get("Authorization") ?? "";
  if (!expected || !(await timingSafeEqualString(header, `Bearer ${expected}`))) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  let payload: Record<string, unknown>;
  try {
    const parsed = await req.json();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
    }
    payload = parsed as Record<string, unknown>;
  } catch {
    return Response.json({ error: "BAD_JSON" }, { status: 400 });
  }

  const rawEvent = payload.event;
  const event =
    rawEvent && typeof rawEvent === "object" && !Array.isArray(rawEvent)
      ? (rawEvent as Record<string, unknown>)
      : payload;

  const type = String(event.type ?? "");
  if (!ACTIVE.has(type)) {
    return Response.json({ ignored: type });
  }

  const appUserID = String(event.app_user_id ?? "").trim();
  if (!appUserID) {
    return Response.json({ error: "MISSING_APP_USER_ID" }, { status: 400 });
  }

  const expiresMs = event.expiration_at_ms;
  const expiresAt =
    typeof expiresMs === "number" && Number.isFinite(expiresMs)
      ? new Date(expiresMs).toISOString()
      : null;
  const productID = String(event.product_id ?? "");

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !serviceRoleKey) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { error } = await supabase.rpc("service_apply_revenuecat", {
    p_app_user_id: appUserID,
    p_event_type: type,
    p_expires_at: expiresAt,
    p_product_id: productID,
  });
  if (error) {
    return Response.json({ error: error.message }, { status: 500 });
  }
  return Response.json({ ok: true });
});
