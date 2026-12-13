import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "vitest";
import {
  ADMIN_COOKIE_NAME,
  claimActionIdempotencyKey,
  clearLoginFailures,
  createAdminSessionToken,
  extractCookieValue,
  isLoginRateLimited,
  recordLoginFailure,
  verifyAdminSessionToken,
} from "../lib/auth";
import { inferAchievementMetric, loadStore } from "../lib/store";

test("loadStore loads canonical shared/seed catalog and shop items cleanly", () => {
  const prevDir = process.env.ADMIN_DATA_DIR;
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "peel-admin-seed-test-"));
  process.env.ADMIN_DATA_DIR = tmpDir;
  let store: ReturnType<typeof loadStore>;
  try {
    store = loadStore();
  } finally {
    if (prevDir === undefined) delete process.env.ADMIN_DATA_DIR;
    else process.env.ADMIN_DATA_DIR = prevDir;
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
  assert.equal(store.packs.length, 15, "expected 15 sticker packs from shared/seed/seed-catalog.json");
  assert.equal(store.shopItems.length, 84, "expected 84 shop items from shared/seed/seed-items-*.json");

  const craftDesk = store.packs.find((p) => p.slug === "cozy_craft_desk");
  assert.ok(craftDesk, "cozy_craft_desk pack must exist");
  assert.ok(
    !craftDesk.description_i18n.de.includes("鶴"),
    "cozy_craft_desk German description must not contain Japanese kanji"
  );
  assert.ok(
    craftDesk.description_i18n.de.includes("Kranich-Schere"),
    "cozy_craft_desk German description must use Kranich-Schere"
  );

  const sardine = store.shopItems.find((i) => i.id === "food_sardine_toast");
  assert.ok(sardine, "food_sardine_toast item must exist");
  assert.equal(sardine.title_i18n.fr, "Tartine aux sardines");

  const teaBundle = store.shopItems.find((i) => i.id === "bundle_afternoon_tea");
  assert.ok(teaBundle, "bundle_afternoon_tea item must exist");
  assert.equal(
    teaBundle.description_i18n.de,
    "Leckerli-Korb mit Matcha, Erdbeerkuchen, Pfannkuchen & Pudding!"
  );
});

test("inferAchievementMetric maps canonical achievement IDs deterministically", () => {
  assert.equal(inferAchievementMetric("first_page"), "total_entries");
  assert.equal(inferAchievementMetric("five_moods"), "unique_moods");
  assert.equal(inferAchievementMetric("streak_30"), "streak_days");
  assert.equal(inferAchievementMetric("night_owl"), "midnight_entry");
  assert.equal(inferAchievementMetric("collector"), "owned_collection");
  assert.equal(inferAchievementMetric("custom_id", "streak_days"), "streak_days");
});

test("HMAC session tokens sign, verify, reject tampering and expiry", async () => {
  const token = await createAdminSessionToken("admin@peelpage.app", 60);
  const payload = await verifyAdminSessionToken(token);
  assert.ok(payload, "fresh session token should verify");
  assert.equal(payload.sub, "admin@peelpage.app");

  const dot = token.indexOf(".");
  const sig = token.slice(dot + 1);
  const tampered = `${token.slice(0, dot + 1)}${sig.startsWith("A") ? "B" : "A"}${sig.slice(1)}`;
  assert.equal(await verifyAdminSessionToken(tampered), null, "tampered token must be rejected");

  const expired = await createAdminSessionToken("admin@peelpage.app", -10);
  assert.equal(await verifyAdminSessionToken(expired), null, "expired token must be rejected");

  const extracted = extractCookieValue(`foo=1; ${ADMIN_COOKIE_NAME}=${encodeURIComponent(token)}; bar=2`, ADMIN_COOKIE_NAME);
  assert.equal(extracted, token);
});

test("login rate limiting and action idempotency enforce security windows", () => {
  const clientKey = "test-client-ip";
  const now = 1_700_000_000_000;
  clearLoginFailures(clientKey);
  assert.equal(isLoginRateLimited(clientKey, now), false);

  for (let i = 0; i < 4; i += 1) {
    recordLoginFailure(clientKey, now + i * 1000);
    assert.equal(isLoginRateLimited(clientKey, now + i * 1000), false);
  }
  recordLoginFailure(clientKey, now + 5000);
  assert.equal(isLoginRateLimited(clientKey, now + 5000), true);
  assert.equal(isLoginRateLimited(clientKey, now + 11 * 60 * 1000), false);
  clearLoginFailures(clientKey);

  assert.equal(claimActionIdempotencyKey("grant_fish", "nonce-001", now), true);
  assert.equal(claimActionIdempotencyKey("grant_fish", "nonce-001", now + 1000), false);
  assert.equal(claimActionIdempotencyKey("grant_fish", "nonce-001", now + 11 * 60 * 1000), true);
});
