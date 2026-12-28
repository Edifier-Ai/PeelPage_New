import { verifyAdminRequest } from "@/lib/auth";
import { runMonitorCheck } from "@/lib/monitor";
import { constantTimeEqualString, verifyGoogleOidcJwt } from "@/lib/monitor-notify";

export const dynamic = "force-dynamic";

async function authorizeCronOrAdmin(request: Request): Promise<"admin" | "cron" | null> {
  const session = await verifyAdminRequest(request);
  if (session) return "admin";

  const authHeader = (request.headers.get("authorization") || "").trim();
  const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
  const headerToken = (request.headers.get("x-ops-cron-secret") || "").trim();
  const cronSecret = (process.env.OPS_CRON_SECRET || "").trim();

  if (cronSecret) {
    const candidate = headerToken || bearer;
    if (candidate && constantTimeEqualString(candidate, cronSecret)) {
      return "cron";
    }
  }

  const expectedSa = (process.env.OPS_SCHEDULER_SA_EMAIL || "").trim();
  const expectedAud = (process.env.OPS_SCHEDULER_AUDIENCE || "").trim();
  if (bearer && expectedSa && expectedAud) {
    const ok = await verifyGoogleOidcJwt(bearer, expectedAud, expectedSa);
    if (ok) return "cron";
  }

  return null;
}

export async function POST(request: Request) {
  const caller = await authorizeCronOrAdmin(request);
  if (!caller) {
    return Response.json({ error: "Unauthorized" }, { status: 401 });
  }

  let sendNotifications = true;
  try {
    const contentType = request.headers.get("content-type") || "";
    if (contentType.includes("application/json")) {
      const body = (await request.json()) as { notify?: unknown };
      if (typeof body.notify === "boolean") {
        sendNotifications = body.notify;
      }
    }
  } catch {
    // Empty body is normal for Cloud Scheduler HTTP triggers
  }

  try {
    const result = await runMonitorCheck({
      trigger: caller === "cron" ? "cron" : "manual",
      sendNotifications,
    });
    const critCount = result.dashboard.checks.filter((c) => c.severity === "crit").length;
    const warnCount = result.dashboard.checks.filter((c) => c.severity === "warn").length;

    return Response.json(
      {
        ok: true,
        trigger: caller,
        generatedAt: result.dashboard.generatedAt,
        budget: {
          billingMonth: result.dashboard.budget.billingMonth,
          effectiveCostUsd: result.dashboard.budget.effectiveCostUsd,
          estimatedCostUsd: result.dashboard.budget.estimatedCostUsd,
          budgetUsd: result.dashboard.budget.budgetUsd,
          usedPercent: result.dashboard.budget.usedPercent,
          status: result.dashboard.budget.status,
          billingAsOf: result.dashboard.budget.billingAsOf,
          billingBasisLabel: result.dashboard.budget.billingBasisLabel,
        },
        circuitState: result.dashboard.config.circuit_state,
        circuitAction: result.circuitAction,
        checksSummary: {
          total: result.dashboard.checks.length,
          crit: critCount,
          warn: warnCount,
        },
        notificationsSent: result.notificationsSent,
      },
      { headers: { "Cache-Control": "no-store" } }
    );
  } catch (error) {
    console.error("[peelpage-monitor] /api/monitor/check failed:", error);
    return Response.json({ ok: false, error: "Monitor check failed" }, { status: 500 });
  }
}
