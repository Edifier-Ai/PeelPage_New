import fs from "fs";
import path from "path";
import { expect, test, type Page } from "@playwright/test";

const ADMIN_EMAIL = process.env.E2E_ADMIN_EMAIL || "admin@peelpage.app";
const ADMIN_PASSWORD = process.env.E2E_ADMIN_PASSWORD || "e2e-admin-password-2026";
const E2E_DATA_DIR = process.env.PLAYWRIGHT_E2E_DATA_DIR || "";

const VALID_PNG_BYTES = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  "base64"
);

const HYDRATION_WARNING_PATTERN =
  /hydration|did not match|didn't match|server rendered html|text content does not match|react error #(?:418|423|425)/i;

function attachStrictErrorMonitor(page: Page) {
  const issues: string[] = [];

  page.on("pageerror", (error) => {
    issues.push(`[pageerror] ${error.message}`);
  });

  page.on("console", (msg) => {
    const type = msg.type();
    const text = msg.text();
    if (type === "error") {
      issues.push(`[console.error] ${text}`);
    } else if (type === "warning" && HYDRATION_WARNING_PATTERN.test(text)) {
      issues.push(`[hydration.warning] ${text}`);
    }
  });

  return {
    assertClean(contextLabel: string) {
      expect(issues, `Unexpected browser errors/hydration warnings (${contextLabel})`).toEqual([]);
    },
  };
}

async function signIn(page: Page) {
  await page.goto("/login");
  await page.locator('input[name="email"]').fill(ADMIN_EMAIL);
  await page.locator('input[name="password"]').fill(ADMIN_PASSWORD);
  await Promise.all([
    page.waitForURL(/\/packs/),
    page.locator('button[type="submit"]').click(),
  ]);
  await expect(page.getByRole("heading", { level: 1, name: "贴纸商店" })).toBeVisible();
}

test.describe.serial("PeelPage Admin E2E hardening verification", () => {
  test("unauthenticated GET /icon.png returns 200 without redirecting to /login", async ({
    request,
  }) => {
    const iconRes = await request.get("/icon.png", { maxRedirects: 0 });
    expect(iconRes.status()).toBe(200);
    expect(iconRes.headers()["content-type"]).toContain("image/png");

    const packsRes = await request.get("/packs", { maxRedirects: 0 });
    expect(packsRes.status()).toBe(307);
    expect(packsRes.headers()["location"]).toContain("/login");

    const apiRes = await request.get("/api/uploads?name=missing.png", { maxRedirects: 0 });
    expect(apiRes.status()).toBe(401);

    // Exact icon & login boundaries must not bypass middleware auth
    for (const guardedPath of ["/icon.png/extra", "/faviconXico", "/login-fake"]) {
      const res = await request.get(guardedPath, { maxRedirects: 0 });
      expect(res.status(), `status for unauthenticated ${guardedPath}`).toBe(307);
      expect(res.headers()["location"]).toContain("/login");
    }
  });

  test("login rejects bad credentials, accepts valid credentials, and renders all 10 admin pages with zero console/hydration errors", async ({
    page,
  }) => {
    const monitor = attachStrictErrorMonitor(page);

    await page.goto("/login");
    await expect(page.getByRole("heading", { level: 1, name: "PeelPage 运营后台" })).toBeVisible();

    // Bad credentials fail cleanly
    await page.locator('input[name="email"]').fill(ADMIN_EMAIL);
    await page.locator('input[name="password"]').fill("wrong-password-1");
    await Promise.all([
      page.waitForURL(/\/login\?error=1/),
      page.locator('button[type="submit"]').click(),
    ]);
    await expect(page.locator('p[role="alert"]')).toContainText("邮箱或密码错误");

    // Valid credentials succeed and reset failures
    await page.locator('input[name="email"]').fill(ADMIN_EMAIL);
    await page.locator('input[name="password"]').fill(ADMIN_PASSWORD);
    await Promise.all([
      page.waitForURL(/\/packs/),
      page.locator('button[type="submit"]').click(),
    ]);
    await expect(page.getByRole("heading", { level: 1, name: "贴纸商店" })).toBeVisible();

    // Visit ALL 9 existing admin pages + new /audit page
    const pages: Array<{ path: string; heading: string }> = [
      { path: "/packs", heading: "贴纸商店" },
      { path: "/items", heading: "商品目录" },
      { path: "/economy", heading: "经济数值" },
      { path: "/quests", heading: "任务与成就" },
      { path: "/events", heading: "季节活动" },
      { path: "/announcements", heading: "公告与企鹅来信" },
      { path: "/templates", heading: "精选模板" },
      { path: "/analytics", heading: "数据概览" },
      { path: "/users", heading: "用户与资产" },
      { path: "/audit", heading: "审计日志" },
    ];

    for (const target of pages) {
      const response = await page.goto(target.path, { waitUntil: "networkidle" });
      expect(response?.status(), `HTTP status for ${target.path}`).toBe(200);
      await expect(page.getByRole("heading", { level: 1, name: target.heading })).toBeVisible();
    }

    // Verify /templates placeholder is stk_act_movie (not stk_tpl_movie)
    await page.goto("/templates", { waitUntil: "networkidle" });
    await page.locator("details summary", { hasText: "+ 新增精选模板" }).click();
    const previewInput = page.locator('input[name="preview_asset_key"]').first();
    await expect(previewInput).toHaveAttribute("placeholder", "stk_act_movie");

    monitor.assertClean("login + all 10 pages + templates placeholder");
  });

  test("CRUD flows: pack author_url validation, /items ?kind= preservation, announcement IdempotencyKeyField, event duplicate slug, upload magic-byte rejection, and /audit log visibility", async ({
    page,
  }) => {
    const monitor = attachStrictErrorMonitor(page);
    await signIn(page);

    // 1. Pack update: reject javascript: URL server-side, then accept valid https: URL
    await page.goto("/packs", { waitUntil: "networkidle" });
    const firstPackCard = page.locator("article").first();
    const packForm = firstPackCard.locator("form").first();
    const firstPackId = await packForm.locator('input[name="id"]').inputValue();
    expect(firstPackId.length).toBeGreaterThan(0);

    // Bypass HTML5 type="url" check on the form to exercise real server-side URL validation
    await packForm.evaluate((form) => {
      (form as HTMLFormElement).noValidate = true;
    });
    await packForm.locator('input[name="author_url"]').fill("javascript:alert(1)");
    await Promise.all([
      page.waitForURL(/\/packs\?error=/),
      packForm.locator('button[type="submit"]').click(),
    ]);
    await expect(page.locator('p[role="alert"]')).toContainText("http:// 或 https://");

    const updatedCard = page.locator("article").first();
    const updatedPackForm = updatedCard.locator("form").first();
    await updatedPackForm.locator('input[name="author_url"]').fill("https://artist.peelpage.app");
    await Promise.all([
      page.waitForURL(/\/packs\?saved=1/),
      updatedPackForm.locator('button[type="submit"]').click(),
    ]);
    await expect(page.getByText("已保存")).toBeVisible();
    await expect(
      page.locator("article").first().locator('input[name="author_url"]')
    ).toHaveValue("https://artist.peelpage.app");

    // 2. /items?kind=decor preserves filter across create & delete
    await page.goto("/items?kind=decor", { waitUntil: "networkidle" });
    const newItemDetails = page.locator("details", { hasText: "+ 新增商品" }).first();
    await newItemDetails.locator("summary").first().click();
    const newItemForm = newItemDetails.locator("form");
    await newItemForm.locator('input[name="id"]').fill("decor_e2e_lantern");
    await newItemForm.locator('input[name="asset_key"]').fill("stk_act_movie");
    await newItemForm.locator('input[name="regular_price_fish"]').fill("30");
    await newItemForm.locator('input[name="pro_price_fish"]').fill("20");
    await newItemForm.locator('input[name="title_en"]').fill("E2E Lantern");
    await newItemForm.locator('input[name="title_zh"]').fill("测试灯笼");
    await Promise.all([
      page.waitForURL(/\/items\?kind=decor&saved=1/),
      newItemForm.locator('button[type="submit"]').click(),
    ]);
    await expect(page.getByRole("heading", { level: 2, name: "测试灯笼" })).toBeVisible();

    page.once("dialog", (dialog) => dialog.accept());
    const createdItemCard = page.locator("article", { hasText: "decor_e2e_lantern" });
    await Promise.all([
      page.waitForURL(/\/items\?kind=decor&saved=1/),
      createdItemCard.locator('button:has-text("删除")').click(),
    ]);
    await expect(page.locator("article", { hasText: "decor_e2e_lantern" })).toHaveCount(0);

    // 3. Announcement creation validates client-generated IdempotencyKeyField
    await page.goto("/announcements", { waitUntil: "networkidle" });
    const newAnnDetails = page.locator("details", { hasText: "+ 新建公告 / 企鹅来信" }).first();
    await newAnnDetails.locator("summary").first().click();
    const newAnnForm = newAnnDetails.locator("form");
    const idempotencyInput = newAnnForm.locator('input[name="idempotency_key"]');
    await expect(idempotencyInput).toHaveValue(/^[0-9a-f-]{8,}$/i);
    await newAnnForm.locator('input[name="gift_fish"]').fill("15");
    await newAnnForm.locator('input[name="title_en"]').fill("E2E Penguin Letter");
    await newAnnForm.locator('input[name="title_zh"]').fill("测试企鹅来信");
    await newAnnForm.locator('textarea[name="body_en"]').fill("Hello from E2E");
    await newAnnForm.locator('textarea[name="body_zh"]').fill("来自端到端测试的问候");
    await Promise.all([
      page.waitForURL(/\/announcements\?saved=1/),
      newAnnForm.locator('button[type="submit"]').click(),
    ]);
    await expect(page.getByRole("heading", { level: 2, name: "测试企鹅来信" })).toBeVisible();

    // 4. Event creation & duplicate slug rejection
    await page.goto("/events", { waitUntil: "networkidle" });
    const newEventDetails = page.locator("details", { hasText: "+ 新增季节活动" }).first();
    await newEventDetails.locator("summary").first().click();
    const newEventForm = newEventDetails.locator("form");
    await newEventForm.locator('input[name="id"]').fill("evt_e2e_1");
    await newEventForm.locator('input[name="slug"]').fill("e2e-aurora-fest");
    await newEventForm.getByLabel("开始时间（本地时区）").fill("2026-12-01T10:00");
    await newEventForm.getByLabel("结束时间（本地时区）").fill("2026-12-31T10:00");
    await newEventForm.locator('input[name="title_en"]').fill("E2E Aurora Fest");
    await newEventForm.locator('input[name="title_zh"]').fill("测试极光节");
    await Promise.all([
      page.waitForURL(/\/events\?saved=1/),
      newEventForm.locator('button[type="submit"]').click(),
    ]);
    await expect(page.getByRole("heading", { level: 2, name: "测试极光节" })).toBeVisible();

    const dupEventDetails = page.locator("details", { hasText: "+ 新增季节活动" }).first();
    await dupEventDetails.locator("summary").first().click();
    const dupEventForm = dupEventDetails.locator("form");
    await dupEventForm.locator('input[name="id"]').fill("evt_e2e_2");
    await dupEventForm.locator('input[name="slug"]').fill("e2e-aurora-fest");
    await dupEventForm.getByLabel("开始时间（本地时区）").fill("2026-12-02T10:00");
    await dupEventForm.getByLabel("结束时间（本地时区）").fill("2026-12-30T10:00");
    await dupEventForm.locator('input[name="title_en"]').fill("Duplicate Event");
    await dupEventForm.locator('input[name="title_zh"]').fill("重复活动");
    await Promise.all([
      page.waitForURL(/\/events\?error=/),
      dupEventForm.locator('button[type="submit"]').click(),
    ]);
    await expect(page.locator('p[role="alert"]')).toContainText("已被其他活动使用");

    // 5. Upload magic-byte rejection & orphan prevention via POST /api/uploads
    const uploadsDir = E2E_DATA_DIR ? path.join(E2E_DATA_DIR, "uploads") : "";
    const badMagicRes = await page.request.post("/api/uploads", {
      multipart: {
        id: firstPackId,
        file: {
          name: "disguised.png",
          mimeType: "image/png",
          buffer: Buffer.from("not-a-real-png-payload"),
        },
      },
    });
    expect(badMagicRes.status()).toBe(400);
    const badMagicJson = (await badMagicRes.json()) as { error?: string };
    expect(badMagicJson.error).toContain("PNG");

    const polyglotRes = await page.request.post("/api/uploads", {
      multipart: {
        id: firstPackId,
        file: {
          name: "polyglot.png",
          mimeType: "image/png",
          buffer: Buffer.concat([
            Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
            Buffer.from("<script>alert(1)</script>CORRUPT"),
          ]),
        },
      },
    });
    expect(polyglotRes.status()).toBe(400);

    const missingPackRes = await page.request.post("/api/uploads", {
      multipart: {
        id: "nonexistent-pack-e2e",
        file: {
          name: "valid.png",
          mimeType: "image/png",
          buffer: VALID_PNG_BYTES,
        },
      },
    });
    expect(missingPackRes.status()).toBe(400);
    if (uploadsDir) {
      expect(fs.existsSync(uploadsDir)).toBe(false);
    }

    const goodUploadRes = await page.request.post("/api/uploads", {
      multipart: {
        id: firstPackId,
        file: {
          name: "cover.png",
          mimeType: "image/png",
          buffer: VALID_PNG_BYTES,
        },
      },
    });
    expect(goodUploadRes.status()).toBe(200);
    const goodUploadJson = (await goodUploadRes.json()) as {
      ok?: boolean;
      filename?: string;
      coverUrl?: string;
    };
    expect(goodUploadJson.ok).toBe(true);
    expect(goodUploadJson.coverUrl).toMatch(/^\/api\/uploads\//);

    const fetchedCover = await page.request.get(goodUploadJson.coverUrl!);
    expect(fetchedCover.status()).toBe(200);
    expect(fetchedCover.headers()["content-type"]).toBe("image/png");

    // Traversal prefix on GET /api/uploads must return 404
    const traversalGet = await page.request.get(
      `/api/uploads?name=${encodeURIComponent(`../../${goodUploadJson.filename!}`)}`
    );
    expect(traversalGet.status()).toBe(404);

    // 6. /audit viewer displays recorded mutations, supports filtering, and safely handles prototype keys
    await page.goto("/audit", { waitUntil: "networkidle" });
    await expect(page.getByRole("heading", { level: 1, name: "审计日志" })).toBeVisible();
    await expect(page.locator("main")).toContainText("update_pack");
    await expect(page.locator("main")).toContainText("upsert_shop_item");
    await expect(page.locator("main")).toContainText("delete_shop_item");
    await expect(page.locator("main")).toContainText("upsert_announcement");
    await expect(page.locator("main")).toContainText("upsert_event");
    await expect(page.locator("main")).toContainText("upload_pack_cover");

    await page.goto("/audit?action=upload_pack_cover", { waitUntil: "networkidle" });
    await expect(page.locator("main")).toContainText(goodUploadJson.filename!);

    const protoAuditRes = await page.goto("/audit?action=toString", { waitUntil: "networkidle" });
    expect(protoAuditRes?.status()).toBe(200);
    await expect(page.getByRole("heading", { level: 1, name: "审计日志" })).toBeVisible();
    await expect(page.locator("main")).toContainText("update_pack");
    await expect(page.locator("main")).toContainText("upload_pack_cover");

    // 7. Seed a non-lifetime user and verify all 3 /users IdempotencyKeyField inputs hydrate cleanly
    if (E2E_DATA_DIR) {
      const storePath = path.join(E2E_DATA_DIR, "store.json");
      const rawStore = JSON.parse(fs.readFileSync(storePath, "utf8")) as {
        users?: Array<Record<string, unknown>>;
      };
      rawStore.users = rawStore.users ?? [];
      if (!rawStore.users.some((u) => u.display_code === "PG-E2E01")) {
        rawStore.users.push({
          id: "00000000-0000-0000-0000-00000000e2e1",
          display_code: "PG-E2E01",
          revenuecat_app_user_id: "rc_e2e_user_1",
          fish_balance: 500,
          is_pro: false,
          pro_source: "none",
          pro_expires_at: null,
          owned_pack_ids: [],
        });
        const tmpPath = `${storePath}.seed.tmp`;
        fs.writeFileSync(tmpPath, JSON.stringify(rawStore, null, 2), "utf8");
        fs.renameSync(tmpPath, storePath);
      }

      const userPageRes = await page.goto("/users?q=PG-E2E01", { waitUntil: "networkidle" });
      expect(userPageRes?.status()).toBe(200);
      await expect(page.getByRole("heading", { level: 2, name: "PG-E2E01" })).toBeVisible();

      const keyInputs = page.locator('input[name="idempotency_key"]');
      await expect(keyInputs).toHaveCount(3);
      const keyValues: string[] = [];
      for (let i = 0; i < 3; i += 1) {
        await expect(keyInputs.nth(i)).toHaveValue(/^[0-9a-f-]{8,}$/i);
        keyValues.push(await keyInputs.nth(i).inputValue());
      }
      expect(new Set(keyValues).size).toBe(3);

      // Submit a fish adjustment and confirm balance updates cleanly with zero hydration warnings
      const adjustForm = page.locator("form", { hasText: "调整小鱼干" }).first();
      await adjustForm.locator('input[name="delta"]').fill("25");
      await adjustForm.locator('input[name="reason"]').fill("端到端补发测试");
      await Promise.all([
        page.waitForURL(/\/users\?q=PG-E2E01&saved=1/),
        adjustForm.locator('button[type="submit"]').click(),
      ]);
      await expect(page.locator("main")).toContainText("525");
    }

    monitor.assertClean("CRUD flows + upload validation + /audit viewer + /users hydration");
  });

  test("login rate limiting cannot be bypassed by rotating spoofed X-Forwarded-For headers", async ({
    browser,
  }) => {
    const context = await browser.newContext();
    const page = await context.newPage();
    const monitor = attachStrictErrorMonitor(page);

    try {
      for (let attempt = 1; attempt <= 5; attempt += 1) {
        await context.setExtraHTTPHeaders({
          "x-forwarded-for": `203.0.113.${attempt}`,
          "x-real-ip": `198.51.100.${attempt}`,
        });
        await page.goto("/login");
        await page.locator('input[name="email"]').fill(ADMIN_EMAIL);
        await page.locator('input[name="password"]').fill(`bad-pass-${attempt}`);
        await Promise.all([
          page.waitForURL(/\/login\?error=1/),
          page.locator('button[type="submit"]').click(),
        ]);
        await expect(page.locator('p[role="alert"]')).toContainText("邮箱或密码错误");
      }

      // 6th attempt with yet another spoofed X-Forwarded-For header is still rate-limited
      await context.setExtraHTTPHeaders({
        "x-forwarded-for": "192.0.2.250",
        "x-real-ip": "192.0.2.251",
      });
      await page.goto("/login");
      await page.locator('input[name="email"]').fill(ADMIN_EMAIL);
      await page.locator('input[name="password"]').fill(ADMIN_PASSWORD);
      await Promise.all([
        page.waitForURL(/\/login\?error=rate/),
        page.locator('button[type="submit"]').click(),
      ]);
      await expect(page.locator('p[role="alert"]')).toContainText("登录尝试次数过多");

      monitor.assertClean("login rate limiting");
    } finally {
      await context.close();
    }
  });
});
