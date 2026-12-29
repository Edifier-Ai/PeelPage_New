import { readJsonBodyWithLimit, timingSafeEqualString } from "../_shared/security.ts";

export { timingSafeEqualString };

export type RpcResult = {
  data?: unknown;
  error?: { message?: string } | null;
};

export type RpcInvoker = (
  fn: string,
  params: Record<string, unknown>,
) => PromiseLike<RpcResult> | RpcResult;

export interface RevenueCatWebhookDeps {
  getEnv: (key: string) => string | undefined;
  createRpcClient: (url: string, serviceRoleKey: string) => RpcInvoker;
}

export const HANDLED_REVENUECAT_EVENTS = new Set([
  "INITIAL_PURCHASE",
  "RENEWAL",
  "UNCANCELLATION",
  "NON_RENEWING_PURCHASE",
  "PRODUCT_CHANGE",
  "CANCELLATION",
  "BILLING_ISSUE",
  "SUBSCRIPTION_PAUSED",
  "EXPIRATION",
  "TRANSFER",
]);

const MAX_RC_BODY_BYTES = 64 * 1024;
const MAX_RC_ARRAY_LEN = 20;

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function readTrimmedString(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

function readStringArray(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of value) {
    if (typeof item !== "string") continue;
    const trimmed = item.trim();
    if (trimmed && !seen.has(trimmed)) {
      seen.add(trimmed);
      out.push(trimmed);
    }
  }
  return out;
}

function hasNulByte(value: unknown): boolean {
  return typeof value === "string" && value.includes("\0");
}

function arrayHasNulByte(value: unknown): boolean {
  return (
    Array.isArray(value) &&
    value.some((item) => typeof item === "string" && item.includes("\0"))
  );
}

const MIN_PG_DATE_MS = -62_135_596_800_000; // 0001-01-01T00:00:00.000Z
const MAX_PG_DATE_MS = 253_402_300_799_999; // 9999-12-31T23:59:59.999Z

type OptionalMsResult = { ok: true; value: number | null } | { ok: false };

function parseOptionalPositiveTimestampMs(value: unknown): OptionalMsResult {
  if (value === undefined || value === null) {
    return { ok: true, value: null };
  }
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value <= 0) {
    return { ok: false };
  }
  return { ok: true, value };
}

function parseOptionalDateMs(value: unknown): OptionalMsResult {
  if (value === undefined || value === null) {
    return { ok: true, value: null };
  }
  if (
    typeof value !== "number" ||
    !Number.isSafeInteger(value) ||
    value < MIN_PG_DATE_MS ||
    value > MAX_PG_DATE_MS
  ) {
    return { ok: false };
  }
  const d = new Date(value);
  if (Number.isNaN(d.getTime())) {
    return { ok: false };
  }
  return { ok: true, value };
}

export async function handleRevenueCatWebhook(
  req: Request,
  deps: RevenueCatWebhookDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return new Response("method", { status: 405 });
  }

  const expected = (deps.getEnv("REVENUECAT_WEBHOOK_SECRET") ?? "").trim();
  const header = req.headers.get("Authorization") ?? "";
  if (!expected || !(await timingSafeEqualString(header, `Bearer ${expected}`))) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const parsedBody = await readJsonBodyWithLimit(req, MAX_RC_BODY_BYTES);
  if (!parsedBody.ok) {
    return Response.json({ error: parsedBody.error }, { status: parsedBody.status });
  }
  if (!isPlainObject(parsedBody.value)) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }
  const payload = parsedBody.value;

  const event = isPlainObject(payload.event) ? payload.event : payload;
  const type = readTrimmedString(event.type).toUpperCase();
  if (!HANDLED_REVENUECAT_EVENTS.has(type)) {
    return Response.json({ ignored: type });
  }

  if (
    hasNulByte(event.app_user_id) ||
    hasNulByte(event.original_app_user_id) ||
    hasNulByte(event.id) ||
    hasNulByte(event.product_id) ||
    arrayHasNulByte(event.aliases) ||
    arrayHasNulByte(event.transferred_from) ||
    arrayHasNulByte(event.transferred_to)
  ) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }

  const appUserID = readTrimmedString(event.app_user_id);
  const originalAppUserID = readTrimmedString(event.original_app_user_id);
  const rawAliases = readStringArray(event.aliases);
  const transferredFrom = readStringArray(event.transferred_from);
  const transferredTo = readStringArray(event.transferred_to);
  if (
    rawAliases.length > MAX_RC_ARRAY_LEN ||
    transferredFrom.length > MAX_RC_ARRAY_LEN ||
    transferredTo.length > MAX_RC_ARRAY_LEN
  ) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }

  const aliasSet = new Set<string>();
  const aliases: string[] = [];
  for (const candidate of [originalAppUserID, ...rawAliases]) {
    if (candidate && !aliasSet.has(candidate)) {
      aliasSet.add(candidate);
      aliases.push(candidate);
    }
  }

  // For TRANSFER events, NEVER fall back resolvedAppUserID to transferredFrom[0]
  // so source-only revocations (transferred_to = []) are not accidentally treated as targets.
  const resolvedAppUserID =
    type === "TRANSFER"
      ? appUserID || transferredTo[0] || ""
      : appUserID || originalAppUserID || aliases[0] || "";

  if (type === "TRANSFER") {
    if (transferredFrom.length === 0 && transferredTo.length === 0) {
      return Response.json({ error: "MISSING_TRANSFER_USERS" }, { status: 400 });
    }
  } else if (!resolvedAppUserID) {
    return Response.json({ error: "MISSING_APP_USER_ID" }, { status: 400 });
  }

  const eventId = readTrimmedString(event.id) || null;
  const parsedEventTimestampMs = parseOptionalPositiveTimestampMs(event.event_timestamp_ms);
  if (!parsedEventTimestampMs.ok) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }
  const eventTimestampMs = parsedEventTimestampMs.value;

  const parsedExpiresMs = parseOptionalDateMs(event.expiration_at_ms);
  if (!parsedExpiresMs.ok) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }
  let effectiveExpiresMs = parsedExpiresMs.value;

  const parsedGraceMs = parseOptionalDateMs(event.grace_period_expiration_at_ms);
  if (!parsedGraceMs.ok) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }
  if (type === "BILLING_ISSUE" && parsedGraceMs.value !== null) {
    effectiveExpiresMs =
      effectiveExpiresMs === null
        ? parsedGraceMs.value
        : Math.max(effectiveExpiresMs, parsedGraceMs.value);
  }

  let expiresAt: string | null = null;
  if (effectiveExpiresMs !== null) {
    const expiresDate = new Date(effectiveExpiresMs);
    if (Number.isNaN(expiresDate.getTime())) {
      return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
    }
    expiresAt = expiresDate.toISOString();
  }
  const productID = readTrimmedString(event.product_id);
  const allowTest = deps.getEnv("ALLOW_STORE_TEST_PURCHASES") === "true";
  const envName = readTrimmedString(event.environment).toUpperCase();
  if (envName && envName !== "PRODUCTION" && !allowTest) {
    return Response.json({ ignored: envName });
  }
  if (type === "NON_RENEWING_PURCHASE" && !productID) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }
  if (productID && !/^peelpage\.pro\.(weekly|monthly|annual|annual\.winback|yearly|lifetime)$/.test(productID)) {
    return Response.json({ ignored: "UNKNOWN_PRODUCT" });
  }

  const supabaseUrl = (deps.getEnv("SUPABASE_URL") ?? "").trim();
  const serviceRoleKey = (deps.getEnv("SUPABASE_SERVICE_ROLE_KEY") ?? "").trim();
  if (!supabaseUrl || !serviceRoleKey) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  try {
    const rpc = deps.createRpcClient(supabaseUrl, serviceRoleKey);
    const { data, error } = await rpc("service_apply_revenuecat", {
      p_app_user_id: resolvedAppUserID,
      p_event_type: type,
      p_expires_at: expiresAt,
      p_product_id: productID,
      p_event_id: eventId,
      p_event_timestamp_ms: eventTimestampMs,
      p_aliases: aliases.length > 0 ? aliases : null,
      p_transferred_from: transferredFrom.length > 0 ? transferredFrom : null,
      p_transferred_to: transferredTo.length > 0 ? transferredTo : null,
    });

    if (error) {
      return Response.json({ error: "WEBHOOK_PROCESSING_FAILED" }, { status: 500 });
    }

    const status =
      isPlainObject(data) && typeof data.status === "string" ? data.status : "applied";
    return Response.json({ ok: true, status });
  } catch {
    return Response.json({ error: "WEBHOOK_PROCESSING_FAILED" }, { status: 500 });
  }
}
