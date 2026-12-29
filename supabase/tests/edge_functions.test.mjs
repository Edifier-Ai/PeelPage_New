import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { handleRevenueCatWebhook } from "../functions/revenuecat-webhook/handler.ts";
import { handleClaimJournalReward, mapDomainError } from "../functions/claim-journal-reward/handler.ts";
import { handleGooglePlayRtdn } from "../functions/google-play-rtdn/handler.ts";
import { handleDeleteAccount } from "../functions/delete-account/handler.ts";
import { handleAppleAppStoreNotification } from "../functions/apple-app-store-notifications/handler.ts";
import { handleStoreAppleToken } from "../functions/store-apple-token/handler.ts";
import {
  lookupAppleTransaction,
  resetAppleJwtCacheForTests,
  signAppleAppStoreJwt,
} from "../functions/verify-pro-receipt/apple.ts";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FUNCTIONS_DIR = path.resolve(__dirname, "../functions");

function makeEnv(overrides = {}) {
  const base = {
    REVENUECAT_WEBHOOK_SECRET: "super-secret-rc-token",
    SUPABASE_URL: "https://example.supabase.co",
    SUPABASE_SERVICE_ROLE_KEY: "service-role-secret",
    SUPABASE_ANON_KEY: "anon-public-key",
    ...overrides,
  };
  return (key) => base[key];
}

// ============================================================
// Static import pinning & non-leak verification on index.ts
// ============================================================
test("Edge Function index.ts files pin exact @supabase/supabase-js version and do not leak error.message", () => {
  for (const fn of ["revenuecat-webhook", "claim-journal-reward", "verify-pro-receipt", "google-play-rtdn", "apple-app-store-notifications", "delete-account", "store-apple-token"]) {
    const content = fs.readFileSync(path.join(FUNCTIONS_DIR, fn, "index.ts"), "utf8");
    assert.match(
      content,
      /https:\/\/esm\.sh\/@supabase\/supabase-js@2\.\d+\.\d+/,
      `${fn}/index.ts must pin an exact @supabase/supabase-js@2.x.y version`,
    );
    assert.doesNotMatch(
      content,
      /@supabase\/supabase-js@2["']/,
      `${fn}/index.ts must not use unpinned @2 import`,
    );
    assert.doesNotMatch(
      content,
      /error\.message/,
      `${fn}/index.ts must not leak raw error.message`,
    );
  }
});

// ============================================================
// revenuecat-webhook tests
// ============================================================
test("revenuecat-webhook rejects non-POST and bad auth", async () => {
  const deps = {
    getEnv: makeEnv(),
    createRpcClient: () => {
      throw new Error("should not call rpc");
    },
  };

  const getRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", { method: "GET" }),
    deps,
  );
  assert.equal(getRes.status, 405);

  const noAuth = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", { method: "POST", body: "{}" }),
    deps,
  );
  assert.equal(noAuth.status, 401);

  const wrongAuth = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: { Authorization: "Bearer wrong-token" },
      body: "{}",
    }),
    deps,
  );
  assert.equal(wrongAuth.status, 401);
});

test("revenuecat-webhook rejects invalid/non-object JSON and missing app_user_id", async () => {
  const deps = {
    getEnv: makeEnv(),
    createRpcClient: () => {
      throw new Error("should not call rpc");
    },
  };
  const auth = { Authorization: "Bearer super-secret-rc-token" };

  const badJson = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", { method: "POST", headers: auth, body: "{broken" }),
    deps,
  );
  assert.equal(badJson.status, 400);
  assert.deepEqual(await badJson.json(), { error: "BAD_JSON" });

  for (const raw of ["null", "[]", '"hello"', "123"]) {
    const res = await handleRevenueCatWebhook(
      new Request("https://fn.local/rc", { method: "POST", headers: auth, body: raw }),
      deps,
    );
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: "BAD_PAYLOAD" });
  }

  const missingUser = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({ event: { type: "RENEWAL" } }),
    }),
    deps,
  );
  assert.equal(missingUser.status, 400);
  assert.deepEqual(await missingUser.json(), { error: "MISSING_APP_USER_ID" });
});

test("revenuecat-webhook ignores unknown event types and guards missing Supabase env", async () => {
  const auth = { Authorization: "Bearer super-secret-rc-token" };

  const ignored = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({ event: { type: "TEST", app_user_id: "u1" } }),
    }),
    { getEnv: makeEnv(), createRpcClient: () => () => ({ data: null, error: null }) },
  );
  assert.equal(ignored.status, 200);
  assert.deepEqual(await ignored.json(), { ignored: "TEST" });

  const misconfigured = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({ event: { type: "RENEWAL", app_user_id: "u1" } }),
    }),
    {
      getEnv: makeEnv({ SUPABASE_URL: "", SUPABASE_SERVICE_ROLE_KEY: "" }),
      createRpcClient: () => () => ({ data: null, error: null }),
    },
  );
  assert.equal(misconfigured.status, 500);
  assert.deepEqual(await misconfigured.json(), { error: "SERVER_MISCONFIGURED" });
});

test("revenuecat-webhook forwards event_id, event_timestamp_ms, aliases, original_app_user_id, and all lifecycle types", async () => {
  const auth = { Authorization: "Bearer super-secret-rc-token" };
  const calls = [];
  const deps = {
    getEnv: makeEnv(),
    createRpcClient: () => async (fn, params) => {
      calls.push({ fn, params });
      return { data: { status: "applied" }, error: null };
    },
  };

  // Alias + original_app_user_id resolution when app_user_id is omitted
  const renewalRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_rc_101",
          type: "CANCELLATION",
          original_app_user_id: "orig_user_1",
          aliases: ["alias_a", "orig_user_1", "alias_b"],
          expiration_at_ms: 1798761600000,
          event_timestamp_ms: 1765540000123,
          product_id: "peelpage.pro.annual",
        },
      }),
    }),
    deps,
  );
  assert.equal(renewalRes.status, 200);
  assert.deepEqual(await renewalRes.json(), { ok: true, status: "applied" });
  assert.equal(calls.length, 1);
  assert.equal(calls[0].fn, "service_apply_revenuecat");
  assert.deepEqual(calls[0].params, {
    p_app_user_id: "orig_user_1",
    p_event_type: "CANCELLATION",
    p_expires_at: new Date(1798761600000).toISOString(),
    p_product_id: "peelpage.pro.annual",
    p_event_id: "evt_rc_101",
    p_event_timestamp_ms: 1765540000123,
    p_aliases: ["orig_user_1", "alias_a", "alias_b"],
    p_transferred_from: null,
    p_transferred_to: null,
  });

  // BILLING_ISSUE chooses later grace_period_expiration_at_ms
  const billingRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_rc_102",
          type: "BILLING_ISSUE",
          app_user_id: "user_billing",
          expiration_at_ms: 1765540000000,
          grace_period_expiration_at_ms: 1766000000000,
          event_timestamp_ms: 1765540001000,
        },
      }),
    }),
    deps,
  );
  assert.equal(billingRes.status, 200);
  assert.equal(calls[1].params.p_event_type, "BILLING_ISSUE");
  assert.equal(calls[1].params.p_expires_at, new Date(1766000000000).toISOString());

  // SUBSCRIPTION_PAUSED handled
  const pausedRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_rc_103",
          type: "SUBSCRIPTION_PAUSED",
          app_user_id: "user_paused",
          event_timestamp_ms: 1765540002000,
        },
      }),
    }),
    deps,
  );
  assert.equal(pausedRes.status, 200);
  assert.equal(calls[2].params.p_event_type, "SUBSCRIPTION_PAUSED");

  // TRANSFER forwards transferred_from and transferred_to cleanly
  const transferRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_rc_104",
          type: "TRANSFER",
          transferred_from: ["old_user_1"],
          transferred_to: ["new_user_2"],
          event_timestamp_ms: 1765540003000,
        },
      }),
    }),
    deps,
  );
  assert.equal(transferRes.status, 200);
  assert.deepEqual(calls[3].params.p_transferred_from, ["old_user_1"]);
  assert.deepEqual(calls[3].params.p_transferred_to, ["new_user_2"]);
  assert.equal(calls[3].params.p_app_user_id, "new_user_2");

  // Source-only TRANSFER (transferred_to = []) MUST pass p_app_user_id = "" (NEVER fall back to transferred_from[0])
  const srcOnlyTransfer = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_rc_105_src_only",
          type: "TRANSFER",
          transferred_from: ["old_user_only"],
          transferred_to: [],
          event_timestamp_ms: 1765540004000,
        },
      }),
    }),
    deps,
  );
  assert.equal(srcOnlyTransfer.status, 200);
  assert.equal(calls[4].params.p_app_user_id, "");
  assert.deepEqual(calls[4].params.p_transferred_from, ["old_user_only"]);
  assert.equal(calls[4].params.p_transferred_to, null);

  // TRANSFER missing both arrays returns 400
  const badTransfer = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({ event: { type: "TRANSFER" } }),
    }),
    deps,
  );
  assert.equal(badTransfer.status, 400);
  assert.deepEqual(await badTransfer.json(), { error: "MISSING_TRANSFER_USERS" });
});

test("revenuecat-webhook rejects out-of-range expiration_at_ms, grace_period_expiration_at_ms, and event_timestamp_ms with 400 BAD_PAYLOAD", async () => {
  const auth = { Authorization: "Bearer super-secret-rc-token" };
  const deps = {
    getEnv: makeEnv(),
    createRpcClient: () => {
      throw new Error("should not call rpc for invalid timestamps");
    },
  };

  const invalidEvents = [
    { id: "e1", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: 1e20 },
    { id: "e2", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: -1e20 },
    { id: "e3", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: 9e15 },
    { id: "e4", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: "2026-12-12" },
    { id: "e5", type: "BILLING_ISSUE", app_user_id: "u1", grace_period_expiration_at_ms: 9e15 },
    { id: "e6", type: "RENEWAL", app_user_id: "u1", event_timestamp_ms: 1e20, expiration_at_ms: 1798761600000 },
    { id: "e7", type: "RENEWAL", app_user_id: "u1", event_timestamp_ms: 0, expiration_at_ms: 1798761600000 },
    { id: "e8", type: "RENEWAL", app_user_id: "u1", event_timestamp_ms: -100, expiration_at_ms: 1798761600000 },
    { id: "e9", type: "RENEWAL", app_user_id: "u1", event_timestamp_ms: "1765540000000" },
    // Iter 3: Postgres 16 4-digit ISO-8601 bounds & strict safe-integer checks
    { id: "e10", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: 8_640_000_000_000_000 },
    { id: "e11", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: -8_640_000_000_000_000 },
    { id: "e12", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: 253_402_300_800_000 }, // year 10000
    { id: "e13", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: -62_135_596_800_001 }, // year 0000
    { id: "e14", type: "RENEWAL", app_user_id: "u1", expiration_at_ms: 1798761600000.5 }, // float
    { id: "e15", type: "BILLING_ISSUE", app_user_id: "u1", grace_period_expiration_at_ms: 8_640_000_000_000_000 },
    { id: "e16", type: "BILLING_ISSUE", app_user_id: "u1", grace_period_expiration_at_ms: -8_640_000_000_000_000 },
    { id: "e17", type: "BILLING_ISSUE", app_user_id: "u1", grace_period_expiration_at_ms: 253_402_300_800_000 },
    { id: "e18", type: "BILLING_ISSUE", app_user_id: "u1", grace_period_expiration_at_ms: -62_135_596_800_001 },
    { id: "e19", type: "BILLING_ISSUE", app_user_id: "u1", grace_period_expiration_at_ms: 1798761600000.5 },
    { id: "e20", type: "RENEWAL", app_user_id: "u1", event_timestamp_ms: 1.5, expiration_at_ms: 1798761600000 },
    { id: "e21", type: "RENEWAL", app_user_id: "u1", event_timestamp_ms: 0.5, expiration_at_ms: 1798761600000 },
  ];

  for (const event of invalidEvents) {
    const res = await handleRevenueCatWebhook(
      new Request("https://fn.local/rc", {
        method: "POST",
        headers: auth,
        body: JSON.stringify({ event }),
      }),
      deps,
    );
    assert.equal(res.status, 400, `event ${event.id} must return 400`);
    assert.deepEqual(await res.json(), { error: "BAD_PAYLOAD" });
  }
});

test("revenuecat-webhook accepts exact Postgres 16 date boundaries and rejects NUL bytes in string fields", async () => {
  const auth = { Authorization: "Bearer super-secret-rc-token" };
  const calls = [];
  const okDeps = {
    getEnv: makeEnv(),
    createRpcClient: () => async (fn, params) => {
      calls.push({ fn, params });
      return { data: { status: "applied" }, error: null };
    },
  };

  // Exact lower bound: -62_135_596_800_000 -> 0001-01-01T00:00:00.000Z
  const minRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_min_pg_date",
          type: "RENEWAL",
          app_user_id: "u1",
          expiration_at_ms: -62_135_596_800_000,
          event_timestamp_ms: 1,
        },
      }),
    }),
    okDeps,
  );
  assert.equal(minRes.status, 200);
  assert.equal(calls[0].params.p_expires_at, "0001-01-01T00:00:00.000Z");

  // Exact upper bound: 253_402_300_799_999 -> 9999-12-31T23:59:59.999Z
  const maxRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", {
      method: "POST",
      headers: auth,
      body: JSON.stringify({
        event: {
          id: "evt_max_pg_date",
          type: "BILLING_ISSUE",
          app_user_id: "u1",
          grace_period_expiration_at_ms: 253_402_300_799_999,
          event_timestamp_ms: 2,
        },
      }),
    }),
    okDeps,
  );
  assert.equal(maxRes.status, 200);
  assert.equal(calls[1].params.p_expires_at, "9999-12-31T23:59:59.999Z");

  // NUL bytes in any forwarded string / string-array field must return 400 BAD_PAYLOAD without invoking RPC
  const rejectDeps = {
    getEnv: makeEnv(),
    createRpcClient: () => {
      throw new Error("should not call rpc when payload contains NUL bytes");
    },
  };
  const nulEvents = [
    { id: "nul_1", type: "RENEWAL", app_user_id: "u1\u0000" },
    { id: "nul_2", type: "RENEWAL", app_user_id: "u1", original_app_user_id: "orig\u0000" },
    { id: "nul_3\u0000", type: "RENEWAL", app_user_id: "u1" },
    { id: "nul_4", type: "RENEWAL", app_user_id: "u1", product_id: "peelpage.pro.monthly\u0000" },
    { id: "nul_5", type: "RENEWAL", app_user_id: "u1", aliases: ["good_alias", "bad\u0000alias"] },
    { id: "nul_6", type: "TRANSFER", transferred_from: ["src\u0000"], transferred_to: ["dst"] },
    { id: "nul_7", type: "TRANSFER", transferred_from: ["src"], transferred_to: ["dst\u0000"] },
  ];
  for (const event of nulEvents) {
    const res = await handleRevenueCatWebhook(
      new Request("https://fn.local/rc", {
        method: "POST",
        headers: auth,
        body: JSON.stringify({ event }),
      }),
      rejectDeps,
    );
    assert.equal(res.status, 400, `NUL event ${event.id} must return 400`);
    assert.deepEqual(await res.json(), { error: "BAD_PAYLOAD" });
  }
});

test("revenuecat-webhook sanitizes database and thrown errors without leaking internals", async () => {
  const auth = { Authorization: "Bearer super-secret-rc-token" };
  const payload = JSON.stringify({
    event: { id: "evt_err", type: "RENEWAL", app_user_id: "u1" },
  });

  const dbErrRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", { method: "POST", headers: auth, body: payload }),
    {
      getEnv: makeEnv(),
      createRpcClient: () => async () => ({
        data: null,
        error: { message: 'relation "public.secret_table" violates constraint pg_internal_42' },
      }),
    },
  );
  assert.equal(dbErrRes.status, 500);
  const body1 = await dbErrRes.json();
  assert.deepEqual(body1, { error: "WEBHOOK_PROCESSING_FAILED" });
  assert.ok(!JSON.stringify(body1).includes("secret_table"));

  const thrownRes = await handleRevenueCatWebhook(
    new Request("https://fn.local/rc", { method: "POST", headers: auth, body: payload }),
    {
      getEnv: makeEnv(),
      createRpcClient: () => async () => {
        throw new Error("ECONNREFUSED postgres://admin:pass@internal:5432");
      },
    },
  );
  assert.equal(thrownRes.status, 500);
  const body2 = await thrownRes.json();
  assert.deepEqual(body2, { error: "WEBHOOK_PROCESSING_FAILED" });
  assert.ok(!JSON.stringify(body2).includes("postgres://"));
});

// ============================================================
// claim-journal-reward tests
// ============================================================
test("claim-journal-reward validates HTTP method, Authorization, and Supabase env", async () => {
  const noopRpc = () => () => ({ data: { ok: true }, error: null });

  const getRes = await handleClaimJournalReward(
    new Request("https://fn.local/journal", { method: "GET" }),
    { getEnv: makeEnv(), createRpcClient: noopRpc },
  );
  assert.equal(getRes.status, 405);

  for (const headers of [{}, { Authorization: "Basic abc" }, { Authorization: "Bearer   " }]) {
    const res = await handleClaimJournalReward(
      new Request("https://fn.local/journal", { method: "POST", headers, body: "{}" }),
      { getEnv: makeEnv(), createRpcClient: noopRpc },
    );
    assert.equal(res.status, 401);
    assert.deepEqual(await res.json(), { error: "UNAUTHORIZED" });
  }

  const missingEnv = await handleClaimJournalReward(
    new Request("https://fn.local/journal", {
      method: "POST",
      headers: { Authorization: "Bearer jwt-token" },
      body: JSON.stringify({ date_key: "2026-12-12", entry_id: "entry-1234" }),
    }),
    { getEnv: makeEnv({ SUPABASE_URL: "", SUPABASE_ANON_KEY: "" }), createRpcClient: noopRpc },
  );
  assert.equal(missingEnv.status, 500);
  assert.deepEqual(await missingEnv.json(), { error: "SERVER_MISCONFIGURED" });
});

test("claim-journal-reward guards non-object JSON and invalid field types", async () => {
  const headers = { Authorization: "Bearer jwt-token" };
  const deps = {
    getEnv: makeEnv(),
    createRpcClient: () => {
      throw new Error("should not call rpc");
    },
  };

  for (const raw of ["{bad", "null", "[]", '"text"', "42", "true"]) {
    const res = await handleClaimJournalReward(
      new Request("https://fn.local/journal", { method: "POST", headers, body: raw }),
      deps,
    );
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: "BAD_BODY" });
  }

  // Invalid date_key types (including NUL byte)
  for (const body of [
    { date_key: 123, entry_id: "entry-1234" },
    { date_key: "  ", entry_id: "entry-1234" },
    { date_key: "2026-12-12\u0000", entry_id: "entry-1234" },
  ]) {
    const res = await handleClaimJournalReward(
      new Request("https://fn.local/journal", { method: "POST", headers, body: JSON.stringify(body) }),
      deps,
    );
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: "BAD_DATE" });
  }

  // Invalid entry_id types / too short / NUL byte
  for (const body of [
    { date_key: "2026-12-12", entry_id: 9999 },
    { date_key: "2026-12-12", entry_id: "abc" },
    { date_key: "2026-12-12", entry_id: "entry\u00001234" },
  ]) {
    const res = await handleClaimJournalReward(
      new Request("https://fn.local/journal", { method: "POST", headers, body: JSON.stringify(body) }),
      deps,
    );
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: "BAD_ENTRY_ID" });
  }

  // Invalid streak_days types & int32 overflow (> 2147483647)
  for (const streak of ["7", -1, 1.5, {}, 2147483648, 9007199254740991]) {
    const res = await handleClaimJournalReward(
      new Request("https://fn.local/journal", {
        method: "POST",
        headers,
        body: JSON.stringify({ date_key: "2026-12-12", entry_id: "entry-1234", streak_days: streak }),
      }),
      deps,
    );
    assert.equal(res.status, 400);
    assert.deepEqual(await res.json(), { error: "BAD_BODY" });
  }
});

test("claim-journal-reward forwards valid payload and sanitizes unexpected DB errors", async () => {
  const headers = { Authorization: "Bearer jwt-token" };
  let captured = null;
  const okRes = await handleClaimJournalReward(
    new Request("https://fn.local/journal", {
      method: "POST",
      headers,
      body: JSON.stringify({ date_key: "2026-12-12", entry_id: "entry-1234", streak_days: 3 }),
    }),
    {
      getEnv: makeEnv(),
      createRpcClient: (url, anonKey, authHeader) => async (fn, params) => {
        captured = { url, anonKey, authHeader, fn, params };
        return { data: { grants: [], fish_balance: 80, computed_streak: 1 }, error: null };
      },
    },
  );
  assert.equal(okRes.status, 200);
  assert.deepEqual(await okRes.json(), { grants: [], fish_balance: 80, computed_streak: 1 });
  assert.deepEqual(captured.params, {
    p_date_key: "2026-12-12",
    p_entry_id: "entry-1234",
    p_streak_days: 3,
  });

  // Allowlisted domain errors map accurately (including IDEMPOTENCY_CONFLICT -> 409)
  assert.deepEqual(mapDomainError("UNAUTHORIZED"), { code: "UNAUTHORIZED", status: 401 });
  assert.deepEqual(mapDomainError("BAD_DATE"), { code: "BAD_DATE", status: 400 });
  assert.deepEqual(mapDomainError("REWARD_EXPIRED"), { code: "REWARD_EXPIRED", status: 400 });
  assert.deepEqual(mapDomainError("ERROR: USER_NOT_FOUND"), { code: "USER_NOT_FOUND", status: 400 });
  assert.deepEqual(mapDomainError("IDEMPOTENCY_CONFLICT"), { code: "IDEMPOTENCY_CONFLICT", status: 409 });
  assert.deepEqual(mapDomainError("ERROR: IDEMPOTENCY_CONFLICT"), { code: "IDEMPOTENCY_CONFLICT", status: 409 });

  // End-to-end IDEMPOTENCY_CONFLICT returns HTTP 409
  const conflictRes = await handleClaimJournalReward(
    new Request("https://fn.local/journal", {
      method: "POST",
      headers,
      body: JSON.stringify({ date_key: "2026-12-12", entry_id: "entry-1234", streak_days: 2147483647 }),
    }),
    {
      getEnv: makeEnv(),
      createRpcClient: () => async () => ({
        data: null,
        error: { message: "IDEMPOTENCY_CONFLICT" },
      }),
    },
  );
  assert.equal(conflictRes.status, 409);
  assert.deepEqual(await conflictRes.json(), { error: "IDEMPOTENCY_CONFLICT" });

  // Unexpected DB error MUST NOT leak raw message even if it contains a keyword substring
  const leakRes = await handleClaimJournalReward(
    new Request("https://fn.local/journal", {
      method: "POST",
      headers,
      body: JSON.stringify({ date_key: "2026-12-12", entry_id: "entry-1234" }),
    }),
    {
      getEnv: makeEnv(),
      createRpcClient: () => async () => ({
        data: null,
        error: { message: 'permission denied for table public.user_profiles (internal BAD_DATE trace)' },
      }),
    },
  );
  assert.equal(leakRes.status, 500);
  const leakBody = await leakRes.json();
  assert.deepEqual(leakBody, { error: "CLAIM_FAILED" });
  assert.ok(!JSON.stringify(leakBody).includes("user_profiles"));
});

test("claim-journal-reward passes quick check-ins to the shared daily quota RPC", async () => {
  let forwarded;
  const res = await handleClaimJournalReward(
    new Request("https://fn.local/journal", {
      method: "POST",
      headers: { Authorization: "Bearer jwt-token" },
      body: JSON.stringify({ date_key: "2026-12-19", entry_id: "entry-quick", entry_kind: "quick_checkin" }),
    }),
    {
      getEnv: makeEnv(),
      createRpcClient: () => async (fn, params) => {
        forwarded = { fn, params };
        return { data: { grants: [] }, error: null };
      },
    },
  );
  assert.equal(res.status, 200);
  assert.deepEqual(forwarded, {
    fn: "claim_journal_reward",
    params: {
      p_date_key: "2026-12-19",
      p_entry_id: "entry-quick",
      p_entry_kind: "quick_checkin",
      p_streak_days: 0,
    },
  });
});

import { appleResult, lifetime, playResult, revenueCatResult, transactionInfo } from "../functions/verify-pro-receipt/store.ts";

const monthly = "peelpage.pro.monthly";
const future = new Date(Date.now() + 86400000);
const playSub = {
  externalAccountIdentifiers: { obfuscatedExternalAccountId: "alice" },
  lineItems: [{ productId: monthly, expiryTime: future.toISOString() }],
  subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
};

test("Play checks ownership, product, production environment and missing expiry", () => {
  const verify = data => playResult(data, "alice", monthly, "t", false);
  assert.equal(verify(playSub).active, true);
  assert.equal(verify({ ...playSub, externalAccountIdentifiers: {} }), null);
  assert.equal(verify({ ...playSub, testPurchase: {} }), null);
  assert.equal(verify({ ...playSub, lineItems: [{productId:monthly}] }), null);
  assert.equal(playResult(playSub, "bob", monthly, "t", true), null);
  assert.equal(playResult(playSub, "alice", "peelpage.pro.weekly", "t", true), null);
});

test("Play preserves prepaid time after cancellation, removes expired/held subscriptions", () => {
  for (const state of ["ACTIVE", "IN_GRACE_PERIOD", "CANCELED", "ON_HOLD", "EXPIRED", "PAUSED"]) {
    const sub = { ...playSub, subscriptionState: "SUBSCRIPTION_STATE_" + state };
    assert.equal(playResult(sub, "alice", monthly, "t", false).active,
      ["ACTIVE", "CANCELED", "IN_GRACE_PERIOD"].includes(state));
  }
  assert.equal(playResult({ ...playSub, subscriptionState: "SUBSCRIPTION_STATE_PENDING" },
    "alice", monthly, "t", false), null);
});

test("Play lifetime pending, confirmed, test and refunded purchases", () => {
  const verify = (purchaseState, purchaseType) => playResult({purchaseState, purchaseType,
    obfuscatedExternalAccountId: "alice"}, "alice", lifetime, "t", false);
  assert.equal(verify(0).active, true);
  assert.equal(verify(0, 0), null);
  assert.equal(verify(1).active, false);
  assert.equal(verify(2), null);
});

test("Apple store reply must match account, app, transaction, product and environment", () => {
  const base = { transactionId:"123", productId:monthly, type:"Auto-Renewable Subscription",
    environment:"Production", expiresDate:future.getTime(), bundleId:"app", appAccountToken:"alice" };
  const verify = change => appleResult({ ...base, ...change }, "alice", monthly, "123", "app", "Production");
  assert.equal(verify({}).active, true);
  for (const change of [{appAccountToken:"bob"},{environment:"Sandbox"},{bundleId:"other"},
    {transactionId:"456"},{productId:lifetime},{expiresDate:null},{type:"Non-Consumable"}]) {
    assert.equal(verify(change), null);
  }
  assert.equal(verify({revocationDate:1}).active, false);
  assert.equal(verify({expiresDate:1}).active, false);
  assert.deepEqual(transactionInfo("invalid"), {});
});

test("RevenueCat requires a known SKU, production purchase and valid subscription expiry", () => {
  const ent = {product_identifier:monthly,is_sandbox:false,expires_date:future.toISOString()};
  assert.equal(revenueCatResult(ent,"alice",false).active,true);
  for (const change of [{is_sandbox:true},{product_identifier:"other"},{product_identifier:"peelpage.pack.starter"},{expires_date:null}]) {
    assert.equal(revenueCatResult({...ent,...change},"alice",false),null);
  }
  const winbackEnt = {product_identifier:"peelpage.pro.annual.winback",is_sandbox:false,expires_date:future.toISOString()};
  assert.equal(revenueCatResult(winbackEnt,"alice",false).active,true);
  const winbackPlay = {
    externalAccountIdentifiers: { obfuscatedExternalAccountId: "alice" },
    lineItems: [{ productId: "peelpage.pro.annual.winback", expiryTime: future.toISOString() }],
    subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
  };
  assert.equal(playResult(winbackPlay, "alice", "peelpage.pro.annual.winback", "t-wb", false).active, true);
  assert.equal(playResult(winbackPlay, "alice", "peelpage.pack.starter", "t-sp", false), null);
});

// ============================================================
// google-play-rtdn & extended playResult tests
// ============================================================
function makePubSubEnvelope(payload, messageId = "msg-rtdn-1") {
  const encoded = Buffer.from(JSON.stringify(payload), "utf8").toString("base64");
  return JSON.stringify({
    message: { messageId, data: encoded, publishTime: new Date().toISOString() },
    subscription: "projects/peelpage/subscriptions/play-rtdn",
  });
}

test("Play result detects acknowledgement state, linkedPurchaseToken, autoRenewing, and RTDN product resolution", () => {
  const richSub = {
    ...playSub,
    acknowledgementState: "ACKNOWLEDGEMENT_STATE_PENDING",
    linkedPurchaseToken: "old-token-123",
    lineItems: [{
      productId: "peelpage.pro.annual",
      expiryTime: future.toISOString(),
      autoRenewingPlan: { autoRenewEnabled: true },
    }],
  };
  const resolved = playResult(richSub, null, null, "new-token-456", false);
  assert.equal(resolved.active, true);
  assert.equal(resolved.product, "peelpage.pro.annual");
  assert.equal(resolved.owner, "alice");
  assert.equal(resolved.needsAcknowledge, true);
  assert.equal(resolved.linkedPurchaseToken, "old-token-123");
  assert.equal(resolved.autoRenewing, true);

  const lifetimePendingAck = playResult(
    { purchaseState: 0, acknowledgementState: 0, obfuscatedExternalAccountId: "alice" },
    null,
    lifetime,
    "life-tok",
    false,
  );
  assert.equal(lifetimePendingAck.needsAcknowledge, true);
  assert.equal(lifetimePendingAck.owner, "alice");
});

test("google-play-rtdn enforces auth, handles subscription upgrade with linked token deactivation and voided refunds", async () => {
  const rtdnEnv = makeEnv({ GOOGLE_PLAY_RTDN_TOKEN: "rtdn-secret-xyz" });

  // Unauthenticated request rejected
  const unauthRes = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn", { method: "POST", body: "{}" }),
    {
      getEnv: rtdnEnv,
      lookupPlayPurchase: async () => null,
      createRpcClient: () => async () => ({ data: null, error: null }),
    },
  );
  assert.equal(unauthRes.status, 401);

  // Subscription upgrade notification verifies Play API, records new purchase, deactivates linked token, and acknowledges
  const rpcCalls = [];
  const ackCalls = [];
  const subNotifRes = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn", {
      method: "POST",
      headers: { "X-RTDN-Token": "rtdn-secret-xyz" },
      body: makePubSubEnvelope({
        packageName: "com.peelpage.penguinjournal",
        eventTimeMillis: "1798761600000",
        subscriptionNotification: {
          notificationType: 2,
          purchaseToken: "tok_new_annual",
          subscriptionId: "peelpage.pro.annual",
        },
      }, "msg-sub-1"),
    }),
    {
      getEnv: rtdnEnv,
      lookupPlayPurchase: async () => ({
        externalAccountIdentifiers: { obfuscatedExternalAccountId: "d1000000-0000-4000-8000-000000000077" },
        acknowledgementState: "ACKNOWLEDGEMENT_STATE_PENDING",
        linkedPurchaseToken: "tok_old_monthly",
        subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
        lineItems: [{ productId: "peelpage.pro.annual", expiryTime: future.toISOString() }],
      }),
      acknowledgePlayPurchase: async (p) => {
        ackCalls.push(p);
        return true;
      },
      createRpcClient: () => async (fn, params) => {
        rpcCalls.push({ fn, params });
        return { data: { status: "synced" }, error: null };
      },
    },
  );
  assert.equal(subNotifRes.status, 200);
  assert.equal(rpcCalls[0].fn, "service_check_rtdn_event");
  assert.equal(rpcCalls[1].fn, "service_record_store_purchase");
  assert.equal(rpcCalls[1].params.p_product_id, "peelpage.pro.annual");
  assert.equal(rpcCalls[1].params.p_active, true);
  assert.equal(rpcCalls[2].fn, "service_deactivate_store_receipt");
  assert.equal(rpcCalls[3].fn, "service_record_rtdn_event");
  assert.equal(rpcCalls[3].params.p_status, "processed");
  assert.equal(ackCalls.length, 1);
  assert.equal(ackCalls[0].productId, "peelpage.pro.annual");

  // Transient Play API failure (503) must NOT record messageId so Pub/Sub retry succeeds (NEW-02)
  const retryRpcCalls = [];
  let retryLookupCount = 0;
  const makeRetryReq = () => new Request("https://fn.local/rtdn", {
    method: "POST",
    headers: { "X-RTDN-Token": "rtdn-secret-xyz" },
    body: makePubSubEnvelope({
      packageName: "com.peelpage.penguinjournal",
      eventTimeMillis: "1798761600001",
      subscriptionNotification: {
        notificationType: 2,
        purchaseToken: "tok_retry_annual",
        subscriptionId: "peelpage.pro.annual",
      },
    }, "msg-sub-retry-1"),
  });
  const retryRecorded = new Set();
  const retryDeps = {
    getEnv: rtdnEnv,
    lookupPlayPurchase: async () => {
      retryLookupCount += 1;
      if (retryLookupCount === 1) return null;
      return {
        externalAccountIdentifiers: { obfuscatedExternalAccountId: "d1000000-0000-4000-8000-000000000077" },
        acknowledgementState: "ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED",
        subscriptionState: "SUBSCRIPTION_STATE_ACTIVE",
        lineItems: [{ productId: "peelpage.pro.annual", expiryTime: future.toISOString() }],
      };
    },
    createRpcClient: () => async (fn, params) => {
      retryRpcCalls.push({ fn, params });
      if (fn === "service_check_rtdn_event") {
        return { data: { status: retryRecorded.has(params.p_message_id) ? "duplicate" : "new" }, error: null };
      }
      if (fn === "service_record_rtdn_event") {
        retryRecorded.add(params.p_message_id);
        return { data: { status: "recorded" }, error: null };
      }
      return { data: { status: "synced" }, error: null };
    },
  };
  const firstAttempt = await handleGooglePlayRtdn(makeRetryReq(), retryDeps);
  assert.equal(firstAttempt.status, 503);
  assert.equal(retryRecorded.has("msg-sub-retry-1"), false);
  const secondAttempt = await handleGooglePlayRtdn(makeRetryReq(), retryDeps);
  assert.equal(secondAttempt.status, 200);
  assert.equal(retryRecorded.has("msg-sub-retry-1"), true);

  // Duplicate RTDN messageId must short-circuit before calling Play API
  let duplicatePlayCalls = 0;
  const dupRes = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn", {
      method: "POST",
      headers: { "X-RTDN-Token": "rtdn-secret-xyz" },
      body: makePubSubEnvelope({
        packageName: "com.peelpage.penguinjournal",
        eventTimeMillis: "1798761600000",
        subscriptionNotification: {
          notificationType: 2,
          purchaseToken: "tok_new_annual",
          subscriptionId: "peelpage.pro.annual",
        },
      }, "msg-sub-1"),
    }),
    {
      getEnv: rtdnEnv,
      lookupPlayPurchase: async () => {
        duplicatePlayCalls += 1;
        return null;
      },
      createRpcClient: () => async () => ({ data: { status: "duplicate" }, error: null }),
    },
  );
  assert.equal(dupRes.status, 200);
  assert.deepEqual(await dupRes.json(), { ok: true, status: "duplicate" });
  assert.equal(duplicatePlayCalls, 0);

  // Query-string ?token= must be rejected; OIDC without expected email must fail closed (500)
  const queryAuthRes = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn?token=rtdn-secret-xyz", { method: "POST", body: "{}" }),
    {
      getEnv: rtdnEnv,
      lookupPlayPurchase: async () => null,
      createRpcClient: () => async () => ({ data: null, error: null }),
    },
  );
  assert.equal(queryAuthRes.status, 401);

  const missingEmailOidcRes = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn", {
      method: "POST",
      headers: { Authorization: "Bearer fake-oidc" },
      body: "{}",
    }),
    {
      getEnv: makeEnv({
        GOOGLE_PLAY_RTDN_TOKEN: "",
        GOOGLE_PLAY_RTDN_AUDIENCE: "https://api-peelpage.poyocraft.com/functions/v1/google-play-rtdn",
        GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL: "",
      }),
      verifyOidcBearer: async () => true,
      lookupPlayPurchase: async () => null,
      createRpcClient: () => async () => ({ data: null, error: null }),
    },
  );
  assert.equal(missingEmailOidcRes.status, 500);

  // Voided purchase notification deactivates receipt even without Play lookup
  const voidCalls = [];
  const voidRes = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn", {
      method: "POST",
      headers: { Authorization: "Bearer rtdn-secret-xyz" },
      body: makePubSubEnvelope({
        packageName: "com.peelpage.penguinjournal",
        eventTimeMillis: "1798761700000",
        voidedPurchaseNotification: {
          purchaseToken: "tok_refunded_lifetime",
          orderId: "GPA.1234",
          productType: 2,
          refundType: 1,
        },
      }, "msg-void-1"),
    }),
    {
      getEnv: rtdnEnv,
      lookupPlayPurchase: async () => {
        throw new Error("should not call Play API on voidedPurchaseNotification");
      },
      createRpcClient: () => async (fn, params) => {
        voidCalls.push({ fn, params });
        return { data: { status: fn === "service_record_rtdn_event" ? "recorded" : "deactivated" }, error: null };
      },
    },
  );
  assert.equal(voidRes.status, 200);
  assert.deepEqual(await voidRes.json(), { ok: true, status: "deactivated" });
  assert.equal(voidCalls[0].fn, "service_check_rtdn_event");
  assert.equal(voidCalls[1].fn, "service_deactivate_store_receipt");
  assert.equal(voidCalls[2].fn, "service_record_rtdn_event");
});

test("starter pack one-time product verifies via playResult and RTDN dispatches service_record_starter_pack_purchase", async () => {
  const starterParsed = playResult(
    { purchaseState: 0, acknowledgementState: 0, obfuscatedExternalAccountId: "d1000000-0000-4000-8000-000000000088" },
    "d1000000-0000-4000-8000-000000000088",
    "peelpage.pack.starter",
    "starter-tok-1",
    false,
  );
  assert.equal(starterParsed.active, true);
  assert.equal(starterParsed.product, "peelpage.pack.starter");
  assert.equal(starterParsed.needsAcknowledge, true);

  const rtdnEnv = makeEnv({ GOOGLE_PLAY_RTDN_TOKEN: "rtdn-secret-xyz" });
  const rpcCalls = [];
  const ackCalls = [];
  const res = await handleGooglePlayRtdn(
    new Request("https://fn.local/rtdn", {
      method: "POST",
      headers: { "X-RTDN-Token": "rtdn-secret-xyz" },
      body: makePubSubEnvelope({
        packageName: "com.peelpage.penguinjournal",
        eventTimeMillis: "1798761800000",
        oneTimeProductNotification: {
          notificationType: 1,
          purchaseToken: "starter-tok-1",
          sku: "peelpage.pack.starter",
        },
      }, "msg-otp-starter-1"),
    }),
    {
      getEnv: rtdnEnv,
      lookupPlayPurchase: async ({ isLifetime, productId }) => {
        assert.equal(isLifetime, true);
        assert.equal(productId, "peelpage.pack.starter");
        return {
          purchaseState: 0,
          acknowledgementState: 0,
          obfuscatedExternalAccountId: "d1000000-0000-4000-8000-000000000088",
        };
      },
      acknowledgePlayPurchase: async (p) => {
        ackCalls.push(p);
        return true;
      },
      createRpcClient: () => async (fn, params) => {
        rpcCalls.push({ fn, params });
        return { data: { status: "synced", granted: true }, error: null };
      },
    },
  );
  assert.equal(res.status, 200);
  assert.equal(rpcCalls[0].fn, "service_check_rtdn_event");
  assert.equal(rpcCalls[1].fn, "service_record_starter_pack_purchase");
  assert.equal(rpcCalls[1].params.p_active, true);
  assert.equal(rpcCalls[2].fn, "service_record_rtdn_event");
  assert.equal(ackCalls.length, 1);
  assert.equal(ackCalls[0].productId, "peelpage.pack.starter");
  assert.equal(ackCalls[0].isLifetime, true);
});

test("delete-account requires POST, bearer token, confirm=true, and executes prepare + auth delete in order", async () => {
  const order = [];
  const baseDeps = {
    getEnv: makeEnv(),
    resolveUserId: async () => "user-delete-1",
    prepareDeletion: async (uid) => {
      order.push(`prepare:${uid}`);
      return { ok: true };
    },
    deleteAuthUser: async (uid) => {
      order.push(`auth:${uid}`);
      return { ok: true };
    },
  };

  const wrongMethod = await handleDeleteAccount(new Request("https://fn.local/delete-account", { method: "GET" }), baseDeps);
  assert.equal(wrongMethod.status, 405);

  const noAuth = await handleDeleteAccount(
    new Request("https://fn.local/delete-account", { method: "POST", body: JSON.stringify({ confirm: true }) }),
    baseDeps,
  );
  assert.equal(noAuth.status, 401);

  const noConfirm = await handleDeleteAccount(
    new Request("https://fn.local/delete-account", {
      method: "POST",
      headers: { Authorization: "Bearer tok" },
      body: JSON.stringify({ confirm: false }),
    }),
    baseDeps,
  );
  assert.equal(noConfirm.status, 400);

  const okRes = await handleDeleteAccount(
    new Request("https://fn.local/delete-account", {
      method: "POST",
      headers: { Authorization: "Bearer tok" },
      body: JSON.stringify({ confirm: true }),
    }),
    baseDeps,
  );
  assert.equal(okRes.status, 200);
  assert.deepEqual(await okRes.json(), { ok: true, status: "deleted" });
  assert.deepEqual(order, ["prepare:user-delete-1", "auth:user-delete-1"]);
});

function makeFakeJws(payload) {
  const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString("base64url");
  return `${b64({ alg: "ES256" })}.${b64(payload)}.fakesig`;
}

test("apple.ts dynamically signs verifiable ES256 App Store Server API JWTs from PKCS#8 .p8 keys and falls back to Sandbox for review", async () => {
  resetAppleJwtCacheForTests();
  const keyPair = await crypto.subtle.generateKey(
    { name: "ECDSA", namedCurve: "P-256" },
    true,
    ["sign", "verify"],
  );
  const pkcs8 = Buffer.from(await crypto.subtle.exportKey("pkcs8", keyPair.privateKey)).toString("base64");
  const pem = `-----BEGIN PRIVATE KEY-----\\n${pkcs8}\\n-----END PRIVATE KEY-----`;

  const jwt = await signAppleAppStoreJwt(
    {
      issuerId: "11111111-2222-4333-8444-555555555555",
      keyId: "ABC123DEF4",
      privateKeyPem: pem,
      bundleId: "com.peelpage.penguinjournal",
    },
    1_700_000_000,
  );
  const [h, p, s] = jwt.split(".");
  assert.deepEqual(JSON.parse(Buffer.from(h, "base64url").toString()), {
    alg: "ES256",
    kid: "ABC123DEF4",
    typ: "JWT",
  });
  const claims = JSON.parse(Buffer.from(p, "base64url").toString());
  assert.equal(claims.iss, "11111111-2222-4333-8444-555555555555");
  assert.equal(claims.aud, "appstoreconnect-v1");
  assert.equal(claims.bid, "com.peelpage.penguinjournal");
  assert.equal(claims.exp - claims.iat, 900);

  const validSig = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" },
    keyPair.publicKey,
    Buffer.from(s, "base64url"),
    new TextEncoder().encode(`${h}.${p}`),
  );
  assert.equal(validSig, true);

  // Production 404 falls back to Sandbox when ALLOW_APPLE_SANDBOX_FALLBACK is not false
  const urls = [];
  const env = makeEnv({
    APPLE_APP_STORE_ISSUER_ID: "11111111-2222-4333-8444-555555555555",
    APPLE_APP_STORE_KEY_ID: "ABC123DEF4",
    APPLE_APP_STORE_PRIVATE_KEY: pem,
    ALLOW_STORE_TEST_PURCHASES: "false",
  });
  const lookedUp = await lookupAppleTransaction({
    transactionId: "2000000123456",
    hintedEnvironment: "Production",
    getEnv: env,
    fetcher: async (url) => {
      urls.push(String(url));
      if (String(url).includes("api.storekit.apple.com")) {
        return new Response("not found", { status: 404 });
      }
      return Response.json({ signedTransactionInfo: makeFakeJws({ transactionId: "2000000123456" }) });
    },
  });
  assert.equal(lookedUp?.environment, "Sandbox");
  assert.equal(urls.length, 2);
  assert.ok(urls[0].startsWith("https://api.storekit.apple.com/"));
  assert.ok(urls[1].startsWith("https://api.storekit-sandbox.apple.com/"));
});

test("apple-app-store-notifications verifies renewals and starter pack refunds via authoritative Apple API lookup", async () => {
  const env = makeEnv({
    APPLE_APP_STORE_SERVER_API_BEARER: "legacy-bearer",
    APPLE_BUNDLE_ID: "com.peelpage.penguinjournal",
  });
  const ownerId = "a2000000-0000-4000-8000-000000000099";

  // 1. TEST notification
  const testRes = await handleAppleAppStoreNotification(
    new Request("https://fn.local/assn", {
      method: "POST",
      body: JSON.stringify({
        signedPayload: makeFakeJws({
          notificationType: "TEST",
          notificationUUID: "uuid-test-1",
          data: { bundleId: "com.peelpage.penguinjournal", environment: "Sandbox" },
        }),
      }),
    }),
    {
      getEnv: env,
      lookupTransaction: async () => { throw new Error("should not lookup for TEST"); },
      createRpcClient: () => () => { throw new Error("should not call rpc for TEST"); },
    },
  );
  assert.equal(testRes.status, 200);
  assert.equal((await testRes.json()).status, "test_received");

  // 2. DID_RENEW subscription sync
  const rpcCalls = [];
  const futureExpiryMs = Date.now() + 30 * 86_400_000;
  const renewRes = await handleAppleAppStoreNotification(
    new Request("https://fn.local/assn", {
      method: "POST",
      body: JSON.stringify({
        signedPayload: makeFakeJws({
          notificationType: "DID_RENEW",
          notificationUUID: "uuid-renew-1",
          data: {
            bundleId: "com.peelpage.penguinjournal",
            environment: "Production",
            signedTransactionInfo: makeFakeJws({ transactionId: "90001234" }),
          },
        }),
      }),
    }),
    {
      getEnv: env,
      lookupTransaction: async ({ transactionId }) => {
        assert.equal(transactionId, "90001234");
        return {
          environment: "Production",
          signedTransactionInfo: makeFakeJws({
            transactionId: "90001234",
            productId: "peelpage.pro.annual",
            bundleId: "com.peelpage.penguinjournal",
            environment: "Production",
            type: "Auto-Renewable Subscription",
            appAccountToken: ownerId,
            expiresDate: futureExpiryMs,
          }),
        };
      },
      createRpcClient: () => async (fn, params) => {
        rpcCalls.push({ fn, params });
        return { data: { status: "synced" }, error: null };
      },
    },
  );
  assert.equal(renewRes.status, 200);
  const renewSync = rpcCalls.find((c) => c.fn === "service_record_store_purchase");
  assert.ok(renewSync);
  assert.equal(renewSync.params.p_user_id, ownerId);
  assert.equal(renewSync.params.p_product_id, "peelpage.pro.annual");
  assert.equal(renewSync.params.p_active, true);

  // 3. REFUND on starter pack revokes active=false (server RPC reclaims rewards)
  const refundRes = await handleAppleAppStoreNotification(
    new Request("https://fn.local/assn", {
      method: "POST",
      body: JSON.stringify({
        signedPayload: makeFakeJws({
          notificationType: "REFUND",
          notificationUUID: "uuid-refund-1",
          data: {
            bundleId: "com.peelpage.penguinjournal",
            environment: "Production",
            signedTransactionInfo: makeFakeJws({ transactionId: "90005678" }),
          },
        }),
      }),
    }),
    {
      getEnv: env,
      lookupTransaction: async () => ({
        environment: "Production",
        signedTransactionInfo: makeFakeJws({
          transactionId: "90005678",
          productId: "peelpage.pack.starter",
          bundleId: "com.peelpage.penguinjournal",
          environment: "Production",
          type: "Non-Consumable",
          appAccountToken: ownerId,
          revocationDate: Date.now() - 1000,
        }),
      }),
      createRpcClient: () => async (fn, params) => {
        rpcCalls.push({ fn, params });
        return { data: { status: "deactivated", reclaimed_fish: 150 }, error: null };
      },
    },
  );
  assert.equal(refundRes.status, 200);
  const starterSync = rpcCalls.find((c) => c.fn === "service_record_starter_pack_purchase");
  assert.ok(starterSync);
  assert.equal(starterSync.params.p_active, false);

  // 4. Invalid JWS signature rejected (401), DID_FAIL_TO_RENEW preserves active grace period, and duplicate UUID short-circuits
  const invalidSigRes = await handleAppleAppStoreNotification(
    new Request("https://fn.local/assn", {
      method: "POST",
      body: JSON.stringify({ signedPayload: makeFakeJws({ notificationType: "TEST" }) }),
    }),
    {
      getEnv: env,
      verifySignedPayload: async () => false,
      lookupTransaction: async () => null,
      createRpcClient: () => async () => ({ data: null, error: null }),
    },
  );
  assert.equal(invalidSigRes.status, 401);

  const graceExpiryMs = Date.now() + 5 * 86_400_000;
  const graceCalls = [];
  const graceRes = await handleAppleAppStoreNotification(
    new Request("https://fn.local/assn", {
      method: "POST",
      body: JSON.stringify({
        signedPayload: makeFakeJws({
          notificationType: "DID_FAIL_TO_RENEW",
          subtype: "GRACE_PERIOD",
          notificationUUID: "uuid-grace-1",
          data: {
            bundleId: "com.peelpage.penguinjournal",
            environment: "Production",
            signedTransactionInfo: makeFakeJws({ transactionId: "90009999" }),
          },
        }),
      }),
    }),
    {
      getEnv: env,
      verifySignedPayload: async () => true,
      lookupTransaction: async () => ({
        environment: "Production",
        signedTransactionInfo: makeFakeJws({
          transactionId: "90009999",
          originalTransactionId: "90001000",
          productId: "peelpage.pro.annual",
          bundleId: "com.peelpage.penguinjournal",
          environment: "Production",
          type: "Auto-Renewable Subscription",
          appAccountToken: ownerId,
          expiresDate: Date.now() - 60_000,
        }),
      }),
      lookupSubscriptionStatus: async ({ originalTransactionId }) => {
        assert.equal(originalTransactionId, "90001000");
        return { environment: "Production", gracePeriodExpiresDateMs: graceExpiryMs, status: 4 };
      },
      createRpcClient: () => async (fn, params) => {
        graceCalls.push({ fn, params });
        return { data: { status: "synced" }, error: null };
      },
    },
  );
  assert.equal(graceRes.status, 200);
  const graceSync = graceCalls.find((c) => c.fn === "service_record_store_purchase");
  assert.ok(graceSync);
  assert.equal(graceSync.params.p_active, true);
  assert.equal(graceSync.params.p_expires_at, new Date(graceExpiryMs).toISOString());
});

test("delete-account revokes Apple refresh token when Apple credentials are configured and store-apple-token stores code", async () => {
  const revoked = [];
  const delRes = await handleDeleteAccount(
    new Request("https://fn.local/delete-account", {
      method: "POST",
      headers: { Authorization: "Bearer user-jwt", "Content-Type": "application/json" },
      body: JSON.stringify({ confirm: true, apple_authorization_code: "auth-code-123" }),
    }),
    {
      getEnv: makeEnv({
        APPLE_SIGNIN_CLIENT_ID: "com.peelpage.penguinjournal",
        APPLE_SIGNIN_CLIENT_SECRET: "siwa-secret",
      }),
      resolveUserId: async () => "user-apple-del-1",
      consumeAppleRefreshToken: async () => null,
      exchangeAppleAuthCode: async ({ code }) => code === "auth-code-123" ? "rt-apple-999" : null,
      revokeAppleToken: async (p) => {
        revoked.push(p);
        return true;
      },
      prepareDeletion: async () => ({ ok: true }),
      deleteAuthUser: async () => ({ ok: true }),
    },
  );
  assert.equal(delRes.status, 200);
  assert.deepEqual(await delRes.json(), { ok: true, status: "deleted", apple_revoked: true });
  assert.equal(revoked.length, 1);
  assert.equal(revoked[0].token, "rt-apple-999");

  const stored = [];
  const storeRes = await handleStoreAppleToken(
    new Request("https://fn.local/store-apple-token", {
      method: "POST",
      headers: { Authorization: "Bearer user-jwt", "Content-Type": "application/json" },
      body: JSON.stringify({ authorization_code: "auth-code-abc" }),
    }),
    {
      getEnv: makeEnv({
        APPLE_SIGNIN_CLIENT_ID: "com.peelpage.penguinjournal",
        APPLE_SIGNIN_CLIENT_SECRET: "siwa-secret",
      }),
      resolveUserId: async () => "user-apple-store-1",
      exchangeAuthCode: async () => "rt-stored-1",
      storeRefreshToken: async (uid, rt) => {
        stored.push({ uid, rt });
        return { ok: true };
      },
    },
  );
  assert.equal(storeRes.status, 200);
  assert.equal(stored.length, 1);
  assert.equal(stored[0].rt, "rt-stored-1");
});
