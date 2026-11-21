import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const ACTIVE = new Set([
  "INITIAL_PURCHASE",
  "RENEWAL",
  "UNCANCELLATION",
  "NON_RENEWING_PURCHASE",
  "PRODUCT_CHANGE",
  "EXPIRATION",
]);

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("method", { status: 405 });
  }
  const expected = Deno.env.get("REVENUECAT_WEBHOOK_SECRET") ?? "";
  const header = req.headers.get("Authorization") ?? "";
  if (!expected || header !== `Bearer ${expected}`) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const payload = await req.json();
  const event = payload.event ?? payload;
  const type = String(event.type ?? "");
  if (!ACTIVE.has(type)) {
    return Response.json({ ignored: type });
  }

  const appUserID = String(event.app_user_id ?? "");
  const expiresMs = event.expiration_at_ms;
  const expiresAt = typeof expiresMs === "number" ? new Date(expiresMs).toISOString() : null;
  const productID = String(event.product_id ?? "");

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""
  );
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
