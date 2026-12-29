import { readJsonBodyWithLimit, timingSafeEqualString } from "../_shared/security.ts";
import { oneTimeProducts, playResult, starterPack, type StoreResult } from "../verify-pro-receipt/store.ts";

export type RpcResult = {
  data?: unknown;
  error?: { message?: string } | null;
};

export type RpcInvoker = (
  fn: string,
  params: Record<string, unknown>,
) => PromiseLike<RpcResult> | RpcResult;

export interface GooglePlayRtdnDeps {
  getEnv: (key: string) => string | undefined;
  verifyOidcBearer?: (bearerToken: string, audience: string, expectedEmail: string) => Promise<boolean>;
  lookupPlayPurchase: (params: {
    packageName: string;
    productId: string | null;
    purchaseToken: string;
    isLifetime: boolean;
  }) => Promise<Record<string, unknown> | null>;
  acknowledgePlayPurchase?: (params: {
    packageName: string;
    productId: string;
    purchaseToken: string;
    isLifetime: boolean;
  }) => Promise<boolean>;
  createRpcClient: (url: string, serviceRoleKey: string) => RpcInvoker;
  nowIso?: () => string;
}

const EXPECTED_PACKAGE = "com.peelpage.penguinjournal";
const MAX_RTDN_BODY_BYTES = 64 * 1024;
const encoder = new TextEncoder();

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(value));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function trimString(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

function parseEventTimeMs(value: unknown): number | null {
  if (typeof value === "number" && Number.isSafeInteger(value) && value > 0) return value;
  if (typeof value === "string" && /^\d+$/.test(value.trim())) {
    const parsed = Number(value.trim());
    return Number.isSafeInteger(parsed) && parsed > 0 ? parsed : null;
  }
  return null;
}

function decodeBase64Json(rawData: string): Record<string, unknown> | null {
  try {
    const normalized = rawData.replace(/-/g, "+").replace(/_/g, "/");
    const decoded = atob(normalized);
    const parsed: unknown = JSON.parse(decoded);
    return isPlainObject(parsed) ? parsed : null;
  } catch {
    return null;
  }
}

async function authorizeRequest(req: Request, deps: GooglePlayRtdnDeps): Promise<{ ok: boolean; status: number; error?: string }> {
  const expectedSharedToken = (deps.getEnv("GOOGLE_PLAY_RTDN_TOKEN") ?? "").trim();
  const oidcAudience = (deps.getEnv("GOOGLE_PLAY_RTDN_AUDIENCE") ?? "").trim();
  const oidcEmail = (deps.getEnv("GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL") ?? "").trim();

  const oidcConfigured = Boolean(oidcAudience && oidcEmail);
  if (!expectedSharedToken && !oidcConfigured) {
    return { ok: false, status: 500, error: "SERVER_MISCONFIGURED" };
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";

  if (oidcConfigured && bearer && deps.verifyOidcBearer) {
    const oidcValid = await deps.verifyOidcBearer(bearer, oidcAudience, oidcEmail).catch(() => false);
    if (oidcValid) return { ok: true, status: 200 };
  }

  if (expectedSharedToken) {
    const headerToken = (req.headers.get("X-RTDN-Token") ?? "").trim();
    for (const candidate of [headerToken, bearer]) {
      if (candidate && await timingSafeEqualString(candidate, expectedSharedToken)) {
        return { ok: true, status: 200 };
      }
    }
  }

  return { ok: false, status: 401, error: "UNAUTHORIZED" };
}

async function isDuplicateRtdn(rpc: RpcInvoker, messageId: string): Promise<boolean> {
  const res = await rpc("service_check_rtdn_event", { p_message_id: messageId });
  return isPlainObject(res.data) && res.data.status === "duplicate";
}

async function persistVerifiedPlayResult(
  rpc: RpcInvoker,
  result: StoreResult,
  checkedAt: string,
  deps: GooglePlayRtdnDeps,
  packageName: string,
): Promise<{ ok: boolean; receiptKey: string; status: string }> {
  const receiptKey = "android:" + (await sha256Hex(result.reference));
  if (!result.owner) {
    return { ok: false, receiptKey, status: "missing_owner" };
  }

  const isStarterPack = result.product === starterPack;
  const sync = isStarterPack
    ? await rpc("service_record_starter_pack_purchase", {
      p_user_id: result.owner,
      p_receipt_key: receiptKey,
      p_active: result.active,
      p_checked_at: checkedAt,
    })
    : await rpc("service_record_store_purchase", {
      p_user_id: result.owner,
      p_receipt_key: receiptKey,
      p_product_id: result.product,
      p_active: result.active,
      p_expires_at: result.expiry,
      p_checked_at: checkedAt,
    });
  if (sync.error) {
    return { ok: false, receiptKey, status: "sync_failed" };
  }

  if (!isStarterPack && result.linkedPurchaseToken) {
    const linkedKey = "android:" + (await sha256Hex(result.linkedPurchaseToken));
    await rpc("service_deactivate_store_receipt", {
      p_receipt_key: linkedKey,
      p_checked_at: checkedAt,
    });
  }

  if (result.active && result.needsAcknowledge && deps.acknowledgePlayPurchase) {
    await deps.acknowledgePlayPurchase({
      packageName,
      productId: result.product,
      purchaseToken: result.reference,
      isLifetime: oneTimeProducts.has(result.product),
    }).catch(() => false);
  }

  const syncStatus = isPlainObject(sync.data) && typeof sync.data.status === "string"
    ? sync.data.status
    : "synced";
  return { ok: true, receiptKey, status: syncStatus };
}

export async function handleGooglePlayRtdn(
  req: Request,
  deps: GooglePlayRtdnDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return Response.json({ error: "METHOD" }, { status: 405 });
  }

  const auth = await authorizeRequest(req, deps);
  if (!auth.ok) {
    return Response.json({ error: auth.error }, { status: auth.status });
  }

  const parsedBody = await readJsonBodyWithLimit(req, MAX_RTDN_BODY_BYTES);
  if (!parsedBody.ok) {
    return Response.json({ error: parsedBody.error }, { status: parsedBody.status });
  }
  if (!isPlainObject(parsedBody.value)) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }
  const envelope = parsedBody.value;

  const message = isPlainObject(envelope.message) ? envelope.message : null;
  const rawData = message ? trimString(message.data) : "";
  const messageId = message ? trimString(message.messageId) : "";
  if (!message || !rawData || !messageId) {
    return Response.json({ error: "BAD_PUBSUB_MESSAGE" }, { status: 400 });
  }

  const notification = decodeBase64Json(rawData);
  if (!notification) {
    return Response.json({ error: "BAD_NOTIFICATION_DATA" }, { status: 400 });
  }

  const packageName = trimString(notification.packageName);
  if (packageName !== EXPECTED_PACKAGE) {
    return Response.json({ ok: true, ignored: "PACKAGE_MISMATCH" });
  }

  const supabaseUrl = (deps.getEnv("SUPABASE_URL") ?? "").trim();
  const serviceRoleKey = (deps.getEnv("SUPABASE_SERVICE_ROLE_KEY") ?? "").trim();
  if (!supabaseUrl || !serviceRoleKey) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  const allowTest = (deps.getEnv("ALLOW_STORE_TEST_PURCHASES") ?? "").trim() === "true";
  const checkedAt = deps.nowIso ? deps.nowIso() : new Date().toISOString();
  const eventTimeMs = parseEventTimeMs(notification.eventTimeMillis);
  const rpc = deps.createRpcClient(supabaseUrl, serviceRoleKey);

  try {
    if (isPlainObject(notification.testNotification)) {
      await rpc("service_record_rtdn_event", {
        p_message_id: messageId,
        p_notification_type: "TEST",
        p_receipt_key: null,
        p_product_id: null,
        p_event_time_ms: eventTimeMs,
        p_status: "test_acknowledged",
      });
      return Response.json({ ok: true, status: "test_acknowledged" });
    }

    if (isPlainObject(notification.voidedPurchaseNotification)) {
      const voided = notification.voidedPurchaseNotification;
      const purchaseToken = trimString(voided.purchaseToken);
      if (!purchaseToken || purchaseToken.length > 4096) {
        return Response.json({ error: "BAD_TOKEN" }, { status: 400 });
      }
      if (await isDuplicateRtdn(rpc, messageId)) {
        return Response.json({ ok: true, status: "duplicate" });
      }
      const receiptKey = "android:" + (await sha256Hex(purchaseToken));
      const res = await rpc("service_deactivate_store_receipt", {
        p_receipt_key: receiptKey,
        p_checked_at: checkedAt,
      });
      if (res.error) return Response.json({ error: "RTDN_PROCESSING_FAILED" }, { status: 500 });
      const status = isPlainObject(res.data) && typeof res.data.status === "string"
        ? res.data.status
        : "deactivated";
      await rpc("service_record_rtdn_event", {
        p_message_id: messageId,
        p_notification_type: "VOIDED_" + String(voided.refundType ?? "UNKNOWN"),
        p_receipt_key: receiptKey,
        p_product_id: null,
        p_event_time_ms: eventTimeMs,
        p_status: "voided",
      });
      return Response.json({ ok: true, status });
    }

    if (isPlainObject(notification.subscriptionNotification)) {
      const sub = notification.subscriptionNotification;
      const purchaseToken = trimString(sub.purchaseToken);
      const subscriptionId = trimString(sub.subscriptionId) || null;
      const notifType = "SUB_" + String(sub.notificationType ?? "UNKNOWN");
      if (!purchaseToken || purchaseToken.length > 4096) {
        return Response.json({ error: "BAD_TOKEN" }, { status: 400 });
      }
      if (await isDuplicateRtdn(rpc, messageId)) {
        return Response.json({ ok: true, status: "duplicate" });
      }
      const playData = await deps.lookupPlayPurchase({
        packageName,
        productId: subscriptionId,
        purchaseToken,
        isLifetime: false,
      });
      if (!playData) return Response.json({ error: "STORE_UNAVAILABLE" }, { status: 503 });

      const preReceiptKey = "android:" + (await sha256Hex(purchaseToken));
      const parsed = playResult(playData, null, subscriptionId, purchaseToken, allowTest);
      if (!parsed) {
        await rpc("service_record_rtdn_event", {
          p_message_id: messageId,
          p_notification_type: notifType,
          p_receipt_key: preReceiptKey,
          p_product_id: subscriptionId,
          p_event_time_ms: eventTimeMs,
          p_status: "ignored_uneligible",
        });
        return Response.json({ ok: true, ignored: "UNELIGIBLE_OR_UNBOUND" });
      }
      const persisted = await persistVerifiedPlayResult(rpc, parsed, checkedAt, deps, packageName);
      if (!persisted.ok) {
        return Response.json({ error: "RTDN_PROCESSING_FAILED" }, { status: 500 });
      }
      await rpc("service_record_rtdn_event", {
        p_message_id: messageId,
        p_notification_type: notifType,
        p_receipt_key: persisted.receiptKey,
        p_product_id: parsed.product,
        p_event_time_ms: eventTimeMs,
        p_status: "processed",
      });
      return Response.json({ ok: true, status: persisted.status });
    }

    if (isPlainObject(notification.oneTimeProductNotification)) {
      const otp = notification.oneTimeProductNotification;
      const purchaseToken = trimString(otp.purchaseToken);
      const sku = trimString(otp.sku);
      const notifType = "OTP_" + String(otp.notificationType ?? "UNKNOWN");
      if (!purchaseToken || purchaseToken.length > 4096 || !oneTimeProducts.has(sku)) {
        return Response.json({ ok: true, ignored: "UNKNOWN_SKU" });
      }
      if (await isDuplicateRtdn(rpc, messageId)) {
        return Response.json({ ok: true, status: "duplicate" });
      }
      const playData = await deps.lookupPlayPurchase({
        packageName,
        productId: sku,
        purchaseToken,
        isLifetime: true,
      });
      if (!playData) return Response.json({ error: "STORE_UNAVAILABLE" }, { status: 503 });

      const preReceiptKey = "android:" + (await sha256Hex(purchaseToken));
      const parsed = playResult(playData, null, sku, purchaseToken, allowTest);
      if (!parsed) {
        await rpc("service_record_rtdn_event", {
          p_message_id: messageId,
          p_notification_type: notifType,
          p_receipt_key: preReceiptKey,
          p_product_id: sku,
          p_event_time_ms: eventTimeMs,
          p_status: "ignored_uneligible",
        });
        return Response.json({ ok: true, ignored: "UNELIGIBLE_OR_UNBOUND" });
      }
      const persisted = await persistVerifiedPlayResult(rpc, parsed, checkedAt, deps, packageName);
      if (!persisted.ok) {
        return Response.json({ error: "RTDN_PROCESSING_FAILED" }, { status: 500 });
      }
      await rpc("service_record_rtdn_event", {
        p_message_id: messageId,
        p_notification_type: notifType,
        p_receipt_key: persisted.receiptKey,
        p_product_id: parsed.product,
        p_event_time_ms: eventTimeMs,
        p_status: "processed",
      });
      return Response.json({ ok: true, status: persisted.status });
    }

    return Response.json({ ok: true, ignored: "UNSUPPORTED_NOTIFICATION" });
  } catch {
    return Response.json({ error: "RTDN_PROCESSING_FAILED" }, { status: 500 });
  }
}
