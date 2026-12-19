import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { handleRevenueCatWebhook } from "../functions/revenuecat-webhook/handler.ts";
import { handleClaimJournalReward, mapDomainError } from "../functions/claim-journal-reward/handler.ts";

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
  for (const fn of ["revenuecat-webhook", "claim-journal-reward", "verify-pro-receipt"]) {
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
  for (const change of [{is_sandbox:true},{product_identifier:"other"},{expires_date:null}]) {
    assert.equal(revenueCatResult({...ent,...change},"alice",false),null);
  }
});
