import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("method", { status: 405 });
  }
  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  let body: { date_key?: string; entry_id?: string; streak_days?: number; entry_kind?: string };
  try {
    body = await req.json();
  } catch {
    return Response.json({ error: "BAD_BODY" }, { status: 400 });
  }

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    { global: { headers: { Authorization: authHeader } } }
  );

  const { data, error } = await supabase.rpc("claim_journal_reward", {
    p_date_key: body.date_key ?? "",
    p_entry_id: body.entry_id ?? "",
    p_streak_days: body.streak_days ?? 0,
    p_entry_kind: body.entry_kind === "quick_checkin" ? "quick_checkin" : "full_journal",
  });

  if (error) {
    const message = error.message ?? "CLAIM_FAILED";
    const status = message.includes("UNAUTHORIZED") ? 401 : 400;
    return Response.json({ error: message }, { status });
  }
  return Response.json(data);
});
