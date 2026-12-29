import { readJsonBodyWithLimit } from "../_shared/security.ts";
import {
  APPLE_BUNDLE_ID_DEFAULT,
  hasAppleVerificationCredentials,
  lookupAppleSubscriptionStatus,
  lookupAppleTransaction,
  type AppleEnvironment,
  type AppleSubscriptionGraceResult,
  type AppleTransactionLookupResult,
} from "../verify-pro-receipt/apple.ts";
import {
  appleResult,
  starterPack,
  transactionInfo,
} from "../verify-pro-receipt/store.ts";

export type RpcResult = {
  data?: unknown;
  error?: { message?: string } | null;
};

export type RpcInvoker = (
  fn: string,
  params: Record<string, unknown>,
) => PromiseLike<RpcResult> | RpcResult;

export interface AppleNotificationDeps {
  getEnv: (key: string) => string | undefined;
  verifySignedPayload?: (jws: string) => Promise<boolean>;
  lookupTransaction: (params: {
    transactionId: string;
    hintedEnvironment?: string | null;
    getEnv: (key: string) => string | undefined;
  }) => Promise<AppleTransactionLookupResult | null>;
  lookupSubscriptionStatus?: (params: {
    originalTransactionId: string;
    environment: AppleEnvironment;
    getEnv: (key: string) => string | undefined;
  }) => Promise<AppleSubscriptionGraceResult | null>;
  createRpcClient: (url: string, serviceRoleKey: string) => RpcInvoker;
  nowIso?: () => string;
}

const MAX_ASSN_BODY_BYTES = 64 * 1024;
const encoder = new TextEncoder();

export const HANDLED_APPLE_NOTIFICATION_TYPES = new Set([
  "SUBSCRIBED",
  "DID_RENEW",
  "EXPIRED",
  "DID_FAIL_TO_RENEW",
  "GRACE_PERIOD_EXPIRED",
  "REFUND",
  "REVOKE",
  "REFUND_REVERSED",
  "DID_CHANGE_RENEWAL_STATUS",
  "DID_CHANGE_RENEWAL_PREF",
  "OFFER_REDEEMED",
  "ONE_TIME_CHARGE",
  "RENEWAL_EXTENDED",
  "RENEWAL_EXTENSION",
]);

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

export async function handleAppleAppStoreNotification(
  req: Request,
  deps: AppleNotificationDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return Response.json({ error: "METHOD" }, { status: 405 });
  }

  const supabaseUrl = (deps.getEnv("SUPABASE_URL") ?? "").trim();
  const serviceRoleKey = (deps.getEnv("SUPABASE_SERVICE_ROLE_KEY") ?? "").trim();
  if (!supabaseUrl || !serviceRoleKey || !hasAppleVerificationCredentials(deps.getEnv)) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  const parsedBody = await readJsonBodyWithLimit(req, MAX_ASSN_BODY_BYTES);
  if (!parsedBody.ok) {
    return Response.json({ error: parsedBody.error }, { status: parsedBody.status });
  }
  if (!isPlainObject(parsedBody.value)) {
    return Response.json({ error: "BAD_PAYLOAD" }, { status: 400 });
  }

  const signedPayload = trimString(parsedBody.value.signedPayload);
  if (!signedPayload) {
    return Response.json({ error: "MISSING_SIGNED_PAYLOAD" }, { status: 400 });
  }

  if (deps.verifySignedPayload) {
    const sigOk = await deps.verifySignedPayload(signedPayload).catch(() => false);
    if (!sigOk) {
      return Response.json({ error: "INVALID_SIGNATURE" }, { status: 401 });
    }
  }

  const outer = transactionInfo(signedPayload);
  const notificationType = trimString(outer.notificationType).toUpperCase();
  const subtype = trimString(outer.subtype).toUpperCase();
  const notificationUUID = trimString(outer.notificationUUID);
  if (!notificationType) {
    return Response.json({ error: "BAD_SIGNED_PAYLOAD" }, { status: 400 });
  }

  const data = isPlainObject(outer.data) ? outer.data : {};
  const expectedBundleId = (deps.getEnv("APPLE_BUNDLE_ID") ?? "").trim() || APPLE_BUNDLE_ID_DEFAULT;
  const bundleId = trimString(data.bundleId);
  if (bundleId && bundleId !== expectedBundleId) {
    return Response.json({ error: "BUNDLE_MISMATCH" }, { status: 400 });
  }

  if (notificationType === "TEST") {
    return Response.json({ ok: true, status: "test_received", notification_uuid: notificationUUID });
  }

  const rpc = deps.createRpcClient(supabaseUrl, serviceRoleKey);

  if (!HANDLED_APPLE_NOTIFICATION_TYPES.has(notificationType)) {
    return Response.json({ ok: true, status: "ignored_type", notification_type: notificationType });
  }

  if (notificationUUID) {
    const dedup = await rpc("service_check_apple_notification", {
      p_notification_uuid: notificationUUID,
    }).catch(() => ({ data: null, error: null }));
    if (isPlainObject(dedup?.data) && dedup.data.status === "duplicate") {
      return Response.json({ ok: true, status: "duplicate", notification_uuid: notificationUUID });
    }
  }

  const txHint = transactionInfo(data.signedTransactionInfo);
  const transactionId = trimString(txHint.transactionId);
  if (!/^\d{1,32}$/.test(transactionId)) {
    return Response.json({ ok: true, status: "missing_transaction_id", notification_type: notificationType });
  }

  const hintedEnvironment = trimString(data.environment) || trimString(txHint.environment) || null;
  let authoritative: AppleTransactionLookupResult | null;
  try {
    authoritative = await deps.lookupTransaction({
      transactionId,
      hintedEnvironment,
      getEnv: deps.getEnv,
    });
  } catch {
    return Response.json({ error: "APPLE_API_UNAVAILABLE" }, { status: 503 });
  }

  if (!authoritative) {
    return Response.json({ ok: true, status: "transaction_not_found", notification_type: notificationType });
  }

  const authTx = transactionInfo(authoritative.signedTransactionInfo);
  let fallbackOwner: string | null = null;
  if (!trimString(authTx.appAccountToken)) {
    const lookupIds = [transactionId, trimString(authTx.originalTransactionId)].filter(Boolean);
    for (const candidateId of lookupIds) {
      const candidateKey = "ios:" + (await sha256Hex(candidateId));
      const found = await rpc("service_lookup_store_receipt_owner", {
        p_receipt_key: candidateKey,
      }).catch(() => ({ data: null, error: null }));
      if (isPlainObject(found?.data) && typeof found.data.user_id === "string" && found.data.user_id.trim()) {
        fallbackOwner = found.data.user_id.trim();
        break;
      }
    }
  }

  const parsed = appleResult(
    authTx,
    null,
    null,
    transactionId,
    expectedBundleId,
    authoritative.environment,
    fallbackOwner,
  );
  if (!parsed || !parsed.owner) {
    return Response.json({ ok: true, status: "unmapped_transaction", notification_type: notificationType });
  }

  let effectiveActive = parsed.active;
  let effectiveExpiry = parsed.expiry;

  // Preserve active entitlement during Apple billing grace period.
  if (
    !effectiveActive &&
    parsed.product !== starterPack &&
    (notificationType === "DID_FAIL_TO_RENEW" || subtype === "GRACE_PERIOD") &&
    deps.lookupSubscriptionStatus
  ) {
    const origId = trimString(authTx.originalTransactionId) || transactionId;
    const subStatus = await deps.lookupSubscriptionStatus({
      originalTransactionId: origId,
      environment: authoritative.environment,
      getEnv: deps.getEnv,
    }).catch(() => null);
    if (subStatus?.gracePeriodExpiresDateMs && subStatus.gracePeriodExpiresDateMs > Date.now()) {
      effectiveActive = true;
      effectiveExpiry = new Date(subStatus.gracePeriodExpiresDateMs).toISOString();
    }
  }

  const checkedAt = (deps.nowIso ?? (() => new Date().toISOString()))();
  const receiptKey = "ios:" + (await sha256Hex(parsed.reference));

  try {
    const isStarter = parsed.product === starterPack;
    const sync = isStarter
      ? await rpc("service_record_starter_pack_purchase", {
        p_user_id: parsed.owner,
        p_receipt_key: receiptKey,
        p_active: effectiveActive,
        p_checked_at: checkedAt,
      })
      : await rpc("service_record_store_purchase", {
        p_user_id: parsed.owner,
        p_receipt_key: receiptKey,
        p_product_id: parsed.product,
        p_active: effectiveActive,
        p_expires_at: effectiveExpiry,
        p_checked_at: checkedAt,
      });

    if (sync.error) {
      return Response.json({ error: "ENTITLEMENT_SYNC_FAILED" }, { status: 500 });
    }

    if (notificationUUID) {
      await rpc("service_record_apple_notification", {
        p_notification_uuid: notificationUUID,
        p_notification_type: notificationType,
        p_subtype: subtype || null,
        p_receipt_key: receiptKey,
        p_product_id: parsed.product,
        p_environment: authoritative.environment,
        p_status: "synced",
      }).catch(() => null);
    }

    return Response.json({
      ok: true,
      status: "synced",
      notification_type: notificationType,
      subtype: subtype || null,
      environment: authoritative.environment,
      product_id: parsed.product,
      active: effectiveActive,
    });
  } catch {
    return Response.json({ error: "NOTIFICATION_PROCESSING_FAILED" }, { status: 500 });
  }
}

export function createDefaultAppleNotificationDeps(): AppleNotificationDeps {
  return {
    getEnv: (key) => Deno.env.get(key),
    lookupTransaction: lookupAppleTransaction,
    lookupSubscriptionStatus: lookupAppleSubscriptionStatus,
    createRpcClient: () => {
      throw new Error("createRpcClient must be supplied by index.ts");
    },
  };
}
