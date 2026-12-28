import { handleBudgetPubSubPayload, type GcpBudgetPubSubData } from "@/lib/monitor";
import { constantTimeEqualString, verifyGoogleOidcJwt } from "@/lib/monitor-notify";

export const dynamic = "force-dynamic";

async function authorizePubSubPush(request: Request): Promise<boolean> {
  const authHeader = (request.headers.get("authorization") || "").trim();
  const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";

  const expectedSa = (process.env.OPS_BUDGET_PUSH_SA_EMAIL || "").trim();
  const expectedAud = (process.env.OPS_BUDGET_PUSH_AUDIENCE || "").trim();
  if (bearer && expectedSa && expectedAud) {
    const validOidc = await verifyGoogleOidcJwt(bearer, expectedAud, expectedSa);
    if (validOidc) return true;
  }

  const sharedToken = (process.env.OPS_BUDGET_WEBHOOK_TOKEN || "").trim();
  if (sharedToken) {
    const url = new URL(request.url);
    const queryToken = (url.searchParams.get("token") || "").trim();
    const headerToken = (request.headers.get("x-ops-budget-token") || "").trim();
    const candidate = headerToken || queryToken;
    if (candidate && constantTimeEqualString(candidate, sharedToken)) {
      return true;
    }
  }

  return false;
}

export async function POST(request: Request) {
  const authorized = await authorizePubSubPush(request);
  if (!authorized) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }

  let body: Record<string, unknown>;
  try {
    body = (await request.json()) as Record<string, unknown>;
  } catch {
    return Response.json({ error: "Invalid JSON body" }, { status: 400 });
  }

  let budgetData: GcpBudgetPubSubData;
  const message = body.message as { data?: unknown } | undefined;
  if (message && typeof message.data === "string" && message.data.trim()) {
    try {
      const decoded = Buffer.from(message.data, "base64").toString("utf8");
      budgetData = JSON.parse(decoded) as GcpBudgetPubSubData;
    } catch {
      return Response.json({ error: "Invalid Pub/Sub message.data" }, { status: 400 });
    }
  } else {
    budgetData = body as unknown as GcpBudgetPubSubData;
  }

  try {
    const result = await handleBudgetPubSubPayload(budgetData);
    return Response.json({ ok: true, ...result }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    console.error("[peelpage-monitor] /api/monitor/budget-webhook failed:", error);
    return Response.json(
      { ok: false, error: error instanceof Error ? error.message : "Failed to process budget alert" },
      { status: 400 }
    );
  }
}
