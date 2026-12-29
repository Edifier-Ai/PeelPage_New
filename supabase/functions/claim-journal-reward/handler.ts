import { readJsonBodyWithLimit } from "../_shared/security.ts";

export type RpcResult = {
  data?: unknown;
  error?: { message?: string } | null;
};

export type RpcInvoker = (
  fn: string,
  params: Record<string, unknown>,
) => PromiseLike<RpcResult> | RpcResult;

export interface ClaimJournalRewardDeps {
  getEnv: (key: string) => string | undefined;
  createRpcClient: (url: string, anonKey: string, authHeader: string) => RpcInvoker;
}

const MAX_INT32 = 2_147_483_647;
const MAX_CLAIM_BODY_BYTES = 16 * 1024;

const DOMAIN_ERROR_STATUS: Record<string, number> = {
  UNAUTHORIZED: 401,
  BAD_DATE: 400,
  REWARD_EXPIRED: 400,
  USER_NOT_FOUND: 400,
  IDEMPOTENCY_CONFLICT: 409,
};

const DOMAIN_ERROR_PATTERN =
  /^(?:ERROR:\s*)?(UNAUTHORIZED|BAD_DATE|REWARD_EXPIRED|USER_NOT_FOUND|IDEMPOTENCY_CONFLICT)$/;

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

export function mapDomainError(rawMessage: unknown): { code: string; status: number } {
  if (typeof rawMessage === "string") {
    const match = DOMAIN_ERROR_PATTERN.exec(rawMessage.trim());
    if (match) {
      const code = match[1];
      return { code, status: DOMAIN_ERROR_STATUS[code] ?? 400 };
    }
  }
  return { code: "CLAIM_FAILED", status: 500 };
}

export async function handleClaimJournalReward(
  req: Request,
  deps: ClaimJournalRewardDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return new Response("method", { status: 405 });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ") || authHeader.slice(7).trim().length === 0) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const supabaseUrl = (deps.getEnv("SUPABASE_URL") ?? "").trim();
  const supabaseAnonKey = (deps.getEnv("SUPABASE_ANON_KEY") ?? "").trim();
  if (!supabaseUrl || !supabaseAnonKey) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  const parsedBody = await readJsonBodyWithLimit(req, MAX_CLAIM_BODY_BYTES);
  if (!parsedBody.ok) {
    return Response.json({ error: parsedBody.status === 413 ? "PAYLOAD_TOO_LARGE" : "BAD_BODY" }, { status: parsedBody.status });
  }
  if (!isPlainObject(parsedBody.value)) {
    return Response.json({ error: "BAD_BODY" }, { status: 400 });
  }
  const body = parsedBody.value;

  if (
    typeof body.date_key !== "string" ||
    body.date_key.includes("\0") ||
    body.date_key.trim().length === 0
  ) {
    return Response.json({ error: "BAD_DATE" }, { status: 400 });
  }
  const dateKey = body.date_key.trim();

  if (
    typeof body.entry_id !== "string" ||
    body.entry_id.includes("\0") ||
    body.entry_id.trim().length < 4
  ) {
    return Response.json({ error: "BAD_ENTRY_ID" }, { status: 400 });
  }
  const entryId = body.entry_id.trim();

  let streakDays = 0;
  if (body.streak_days !== undefined && body.streak_days !== null) {
    if (
      typeof body.streak_days !== "number" ||
      !Number.isFinite(body.streak_days) ||
      !Number.isInteger(body.streak_days) ||
      body.streak_days < 0 ||
      body.streak_days > MAX_INT32
    ) {
      return Response.json({ error: "BAD_BODY" }, { status: 400 });
    }
    streakDays = body.streak_days;
  }

  try {
    const rpc = deps.createRpcClient(supabaseUrl, supabaseAnonKey, authHeader);
    const { data, error } = await rpc("claim_journal_reward", {
      p_date_key: dateKey,
      p_entry_id: entryId,
      p_streak_days: streakDays,
      ...(body.entry_kind === "quick_checkin" ? { p_entry_kind: "quick_checkin" } : {}),
    });

    if (error) {
      const mapped = mapDomainError(error.message);
      return Response.json({ error: mapped.code }, { status: mapped.status });
    }

    return Response.json(data);
  } catch {
    return Response.json({ error: "CLAIM_FAILED" }, { status: 500 });
  }
}
