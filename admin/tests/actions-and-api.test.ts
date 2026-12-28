import fs from "fs";
import os from "os";
import path from "path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

class RedirectSignal extends Error {
  constructor(public readonly location: string) {
    super(`NEXT_REDIRECT:${location}`);
  }
}

const mockState = {
  headers: new Headers(),
  cookies: new Map<string, string>(),
  revalidated: [] as string[],
};

vi.mock("next/navigation", () => ({
  redirect: (location: string) => {
    throw new RedirectSignal(location);
  },
}));

vi.mock("next/cache", () => ({
  revalidatePath: (target: string) => {
    mockState.revalidated.push(target);
  },
}));

vi.mock("next/headers", () => ({
  headers: async () => mockState.headers,
  cookies: async () => ({
    get: (name: string) => {
      const value = mockState.cookies.get(name);
      return value ? { name, value } : undefined;
    },
    set: (name: string, value: string) => {
      mockState.cookies.set(name, value);
    },
    delete: (name: string) => {
      mockState.cookies.delete(name);
    },
  }),
}));

import {
  adjustFishAction,
  deleteAchievementAction,
  deleteAnnouncementAction,
  deleteEventAction,
  deleteQuestAction,
  deleteShopItemAction,
  deleteTemplateAction,
  deleteUserAccountAction,
  grantPackAction,
  grantProAction,
  login,
  saveAchievementAction,
  saveAnnouncementAction,
  saveClientOpsConfigAction,
  saveEventAction,
  savePack,
  savePaywallConfigAction,
  saveQuestAction,
  saveRewardRulesAction,
  saveRulesAction,
  saveShopItemAction,
  saveTemplateAction,
  uploadCover,
} from "@/app/actions";
import { GET as uploadApiGet, POST as uploadApiPost } from "@/app/api/uploads/route";
import {
  ADMIN_COOKIE_NAME,
  clearLoginFailures,
  createAdminSessionToken,
} from "@/lib/auth";
import { listAuditLogs, MAX_UPLOAD_BYTES } from "@/lib/backend";
import { getUploadsDir, loadStore, saveStore } from "@/lib/store";

const ORIGINAL_ENV = { ...process.env };
const VALID_PNG_BYTES = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  "base64"
);

async function runAction(fn: () => Promise<unknown>): Promise<string> {
  try {
    await fn();
    throw new Error("Expected server action to call redirect()");
  } catch (error) {
    if (error instanceof RedirectSignal) {
      return error.location;
    }
    throw error;
  }
}

function makeFormData(entries: Record<string, string | File>): FormData {
  const fd = new FormData();
  for (const [k, v] of Object.entries(entries)) {
    fd.set(k, v);
  }
  return fd;
}

describe("Server Actions & /api/uploads audit logging, idempotency, filter preservation, and rate limiting", () => {
  let tmpDir: string;
  let sessionToken: string;

  beforeEach(async () => {
    process.env = { ...ORIGINAL_ENV };
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "peelpage-actions-test-"));
    process.env.ADMIN_DATA_DIR = tmpDir;
    process.env.ADMIN_EMAIL = "admin@peelpage.app";
    process.env.ADMIN_PASSWORD = "test-admin-password-123";
    process.env.ADMIN_SESSION_SECRET = "test-dedicated-session-secret-456";
    delete process.env.SUPABASE_URL;
    delete process.env.SUPABASE_SERVICE_ROLE_KEY;
    delete process.env.ADMIN_TRUST_PROXY;

    mockState.headers = new Headers();
    mockState.cookies.clear();
    mockState.revalidated = [];
    clearLoginFailures("direct");

    sessionToken = await createAdminSessionToken("admin@peelpage.app");
    mockState.cookies.set(ADMIN_COOKIE_NAME, sessionToken);
  });

  afterEach(() => {
    process.env = { ...ORIGINAL_ENV };
    clearLoginFailures("direct");
    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  it("records audit logs across ALL 16 previously unaudited Server Actions and POST /api/uploads without duplicates", async () => {
    const store = loadStore();
    const pack = store.packs[0]!;

    // 1. savePack
    expect(
      await runAction(() =>
        savePack(
          makeFormData({
            id: pack.id,
            regular: "120",
            pro: "60",
            status: "published",
            sort_order: "1",
            author_name: "PeelPage",
            author_url: "https://peelpage.app",
          })
        )
      )
    ).toBe("/packs?saved=1");

    // 2. uploadCover (server action)
    expect(
      await runAction(() =>
        uploadCover(
          makeFormData({
            id: pack.id,
            file: new File([VALID_PNG_BYTES], "cover.png", { type: "image/png" }),
          })
        )
      )
    ).toBe("/packs?saved=1");

    // 3. POST /api/uploads (API route — separate single audit log)
    const apiForm = makeFormData({
      id: pack.id,
      file: new File([VALID_PNG_BYTES], "api-cover.png", { type: "image/png" }),
    });
    const apiReq = new Request("http://127.0.0.1/api/uploads", {
      method: "POST",
      headers: { cookie: `${ADMIN_COOKIE_NAME}=${sessionToken}` },
      body: apiForm,
    });
    const apiRes = await uploadApiPost(apiReq);
    expect(apiRes.status).toBe(200);

    // 4 & 5. saveShopItemAction + deleteShopItemAction
    expect(
      await runAction(() =>
        saveShopItemAction(
          makeFormData({
            id: "food_audit_test",
            kind: "food",
            active_kind: "food",
            asset_key: "stk_food_salmon",
            regular_price_fish: "20",
            pro_price_fish: "15",
            sort_order: "10",
            is_available: "on",
            metadata_json: "{}",
            title_en: "Audit Snack",
            title_zh: "审计零食",
          })
        )
      )
    ).toBe("/items?kind=food&saved=1");

    expect(
      await runAction(() =>
        deleteShopItemAction(makeFormData({ id: "food_audit_test", active_kind: "food" }))
      )
    ).toBe("/items?kind=food&saved=1");

    // 6. saveRulesAction
    expect(
      await runAction(() =>
        saveRulesAction(
          makeFormData({
            welcome_bonus_fish: "50",
            daily_first_journal_fish: "30",
            extra_journal_fish: "10",
            daily_journal_fish_cap: "60",
            streak_7_bonus_fish: "100",
            pro_fish_multiplier: "1.5",
          })
        )
      )
    ).toBe("/economy?saved=1");

    // 7. saveRewardRulesAction
    const rewardForm = new FormData();
    for (const [reason, rule] of Object.entries(store.rewardRules)) {
      rewardForm.set(`amount_${reason}`, String(rule.amount));
      rewardForm.set(`cap_${reason}`, String(rule.daily_cap));
    }
    expect(await runAction(() => saveRewardRulesAction(rewardForm))).toBe("/economy?saved=1");

    // 8 & 9. saveQuestAction + deleteQuestAction
    expect(
      await runAction(() =>
        saveQuestAction(
          makeFormData({
            id: "q_audit_1",
            trigger_type: "write_journal",
            target_count: "1",
            reward_fish: "15",
            is_active: "on",
            title_en: "Audit Quest",
            title_zh: "审计任务",
          })
        )
      )
    ).toBe("/quests?saved=1");

    expect(await runAction(() => deleteQuestAction(makeFormData({ id: "q_audit_1" })))).toBe(
      "/quests?saved=1"
    );

    // 10 & 11. saveAchievementAction + deleteAchievementAction
    expect(
      await runAction(() =>
        saveAchievementAction(
          makeFormData({
            id: "ach_audit_1",
            metric: "total_entries",
            badge_asset_key: "stk_ach_first_page",
            threshold: "5",
            reward_fish: "25",
            is_active: "on",
            title_en: "Audit Achievement",
            title_zh: "审计成就",
          })
        )
      )
    ).toBe("/quests?saved=1");

    expect(
      await runAction(() => deleteAchievementAction(makeFormData({ id: "ach_audit_1" })))
    ).toBe("/quests?saved=1");

    // 12 & 13. saveEventAction + deleteEventAction
    expect(
      await runAction(() =>
        saveEventAction(
          makeFormData({
            id: "evt_audit_1",
            slug: "audit-event",
            available_from: "2026-12-01T00:00:00.000Z",
            available_until: "2026-12-31T00:00:00.000Z",
            tiers: "[]",
            is_active: "on",
            title_en: "Audit Event",
            title_zh: "审计活动",
          })
        )
      )
    ).toBe("/events?saved=1");

    expect(await runAction(() => deleteEventAction(makeFormData({ id: "evt_audit_1" })))).toBe(
      "/events?saved=1"
    );

    // 14 & 15. saveAnnouncementAction + deleteAnnouncementAction
    expect(
      await runAction(() =>
        saveAnnouncementAction(
          makeFormData({
            id: "",
            idempotency_key: crypto.randomUUID(),
            kind: "announcement",
            gift_fish: "10",
            is_active: "on",
            title_en: "Audit News",
            title_zh: "审计公告",
            body_en: "Hello",
            body_zh: "你好",
          })
        )
      )
    ).toBe("/announcements?saved=1");
    const createdAnnId = loadStore().announcements[0]!.id;

    expect(
      await runAction(() => deleteAnnouncementAction(makeFormData({ id: createdAnnId })))
    ).toBe("/announcements?saved=1");

    // 16 & 17. saveTemplateAction + deleteTemplateAction
    expect(
      await runAction(() =>
        saveTemplateAction(
          makeFormData({
            id: "tpl_audit_1",
            category: "daily",
            preview_asset_key: "stk_act_movie",
            sort_order: "10",
            is_active: "on",
            title_en: "Audit Template",
            title_zh: "审计模板",
          })
        )
      )
    ).toBe("/templates?saved=1");

    expect(
      await runAction(() => deleteTemplateAction(makeFormData({ id: "tpl_audit_1" })))
    ).toBe("/templates?saved=1");

    const logs = await listAuditLogs({ limit: 50 });
    expect(logs).toHaveLength(17);

    const actionTypes = logs.map((row) => row.action_type);
    const expectedActions = [
      "update_pack",
      "upload_pack_cover",
      "upsert_shop_item",
      "delete_shop_item",
      "update_economy_rules",
      "update_reward_rules",
      "upsert_quest",
      "delete_quest",
      "upsert_achievement",
      "delete_achievement",
      "upsert_event",
      "delete_event",
      "upsert_announcement",
      "delete_announcement",
      "upsert_template",
      "delete_template",
    ];
    for (const expected of expectedActions) {
      expect(actionTypes).toContain(expected);
    }

    const uploadLogs = logs.filter((row) => row.action_type === "upload_pack_cover");
    expect(uploadLogs).toHaveLength(2);
    expect(uploadLogs.map((l) => l.payload?.via).sort()).toEqual(["api", "server_action"]);
    expect(logs.every((row) => row.admin_email === "admin@peelpage.app")).toBe(true);
    expect(logs.every((row) => row.target_user_id === null)).toBe(true);
  });

  it("enforces non-empty valid idempotency_key on all 4 protected mutations", async () => {
    const store = loadStore();
    const packId = store.packs[0]!.id;
    store.users.push({
      id: "00000000-0000-0000-0000-000000000099",
      display_code: "PG-IDEM99",
      revenuecat_app_user_id: "rc_idem",
      fish_balance: 100,
      is_pro: false,
      pro_source: "none",
      pro_expires_at: null,
      owned_pack_ids: [],
    });
    saveStore(store);

    // Missing key rejected for adjustFishAction
    const noKeyFish = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000099",
          code: "PG-IDEM99",
          delta: "50",
          reason: "客服补发",
        })
      )
    );
    expect(noKeyFish).toContain("error=");
    expect(loadStore().users[0]?.fish_balance).toBe(100);

    // Valid key succeeds once, replay rejected
    const fishKey = crypto.randomUUID();
    const okFish = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000099",
          code: "PG-IDEM99",
          idempotency_key: fishKey,
          delta: "50",
          reason: "客服补发",
        })
      )
    );
    expect(okFish).toContain("saved=1");
    expect(loadStore().users[0]?.fish_balance).toBe(150);

    const replayFish = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000099",
          code: "PG-IDEM99",
          idempotency_key: fishKey,
          delta: "50",
          reason: "客服补发",
        })
      )
    );
    expect(replayFish).toContain("error=");
    expect(loadStore().users[0]?.fish_balance).toBe(150);

    // Short key rejected for grantPackAction & grantProAction & new saveAnnouncementAction
    expect(
      await runAction(() =>
        grantPackAction(
          makeFormData({
            userId: "00000000-0000-0000-0000-000000000099",
            code: "PG-IDEM99",
            idempotency_key: "1234",
            packId,
            reason: "活动赠予",
          })
        )
      )
    ).toContain("error=");

    expect(
      await runAction(() =>
        grantProAction(
          makeFormData({
            userId: "00000000-0000-0000-0000-000000000099",
            code: "PG-IDEM99",
            idempotency_key: "   ",
            days: "7",
            reason: "活动赠予",
          })
        )
      )
    ).toContain("error=");

    expect(
      await runAction(() =>
        saveAnnouncementAction(
          makeFormData({
            id: "",
            kind: "announcement",
            gift_fish: "0",
            title_en: "No Key",
            title_zh: "无令牌",
            body_en: "Body",
            body_zh: "正文",
          })
        )
      )
    ).toContain("error=");
    expect(loadStore().announcements).toHaveLength(0);
  });

  it("preserves validated ?kind= filter on /items error redirects and strips malicious values", async () => {
    const errLoc = await runAction(() =>
      saveShopItemAction(
        makeFormData({
          id: "",
          active_kind: "decor",
        })
      )
    );
    expect(errLoc).toMatch(/^\/items\?kind=decor&error=/);

    const injectedLoc = await runAction(() =>
      saveShopItemAction(
        makeFormData({
          id: "",
          active_kind: "decor&evil=1",
        })
      )
    );
    expect(injectedLoc).toMatch(/^\/items\?error=/);
    expect(injectedLoc).not.toContain("evil");
  });

  it("blocks login brute force even when attacker rotates spoofed X-Forwarded-For headers", async () => {
    for (let attempt = 1; attempt <= 5; attempt += 1) {
      mockState.headers = new Headers({
        "x-forwarded-for": `203.0.113.${attempt}`,
        "x-real-ip": `198.51.100.${attempt}`,
      });
      const loc = await runAction(() =>
        login(
          makeFormData({
            email: "admin@peelpage.app",
            password: "wrong-password",
          })
        )
      );
      expect(loc).toBe("/login?error=1");
    }

    mockState.headers = new Headers({
      "x-forwarded-for": "192.0.2.250",
      "x-real-ip": "192.0.2.251",
    });
    const rateLimitedLoc = await runAction(() =>
      login(
        makeFormData({
          email: "admin@peelpage.app",
          password: "test-admin-password-123",
        })
      )
    );
    expect(rateLimitedLoc).toBe("/login?error=rate");
  });

  it("rejects fabricated non-existent announcement IDs without creating records and allows editing existing announcements", async () => {
    const fabricatedId = crypto.randomUUID();
    const fabricatedLoc = await runAction(() =>
      saveAnnouncementAction(
        makeFormData({
          id: fabricatedId,
          kind: "announcement",
          gift_fish: "50",
          title_en: "Only English",
          body_en: "Only English body",
        })
      )
    );
    expect(decodeURIComponent(fabricatedLoc)).toContain("未找到该公告");
    expect(loadStore().announcements).toHaveLength(0);

    // Real creation with valid idempotency_key succeeds
    const createLoc = await runAction(() =>
      saveAnnouncementAction(
        makeFormData({
          id: "",
          idempotency_key: crypto.randomUUID(),
          kind: "announcement",
          gift_fish: "25",
          is_active: "on",
          title_en: "Real Announcement",
          title_zh: "真实公告",
          body_en: "Hello",
          body_zh: "你好",
        })
      )
    );
    expect(createLoc).toBe("/announcements?saved=1");
    const created = loadStore().announcements[0]!;

    // Editing the real existing announcement without idempotency_key succeeds
    const editLoc = await runAction(() =>
      saveAnnouncementAction(
        makeFormData({
          id: created.id,
          kind: "announcement",
          gift_fish: "30",
          is_active: "on",
          title_en: "Updated Announcement",
          title_zh: "已更新公告",
          body_en: "Updated body",
          body_zh: "已更新正文",
        })
      )
    );
    expect(editLoc).toBe("/announcements?saved=1");
    expect(loadStore().announcements).toHaveLength(1);
    expect(loadStore().announcements[0]?.gift_fish).toBe(30);
  });

  it("does not burn idempotency keys on pre-write validation failures while still blocking genuine replays", async () => {
    const store = loadStore();
    store.users.push({
      id: "00000000-0000-0000-0000-000000000101",
      display_code: "PG-RETRY1",
      revenuecat_app_user_id: "rc_retry1",
      fish_balance: 100,
      is_pro: false,
      pro_source: "none",
      pro_expires_at: null,
      owned_pack_ids: [],
    });
    saveStore(store);

    // 1. adjustFishAction with delta="0" fails validation without burning fishKey1
    const fishKey1 = crypto.randomUUID();
    const zeroDeltaLoc = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000101",
          code: "PG-RETRY1",
          idempotency_key: fishKey1,
          delta: "0",
          reason: "客服调账测试",
        })
      )
    );
    expect(decodeURIComponent(zeroDeltaLoc)).toContain("变动不能为 0");
    expect(loadStore().users[0]?.fish_balance).toBe(100);

    // Retry with delta="50" and the SAME fishKey1 succeeds
    const fixedDeltaLoc = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000101",
          code: "PG-RETRY1",
          idempotency_key: fishKey1,
          delta: "50",
          reason: "客服调账测试",
        })
      )
    );
    expect(fixedDeltaLoc).toContain("saved=1");
    expect(loadStore().users[0]?.fish_balance).toBe(150);

    // Replaying fishKey1 after a successful mutation IS still rejected
    const replayFishLoc = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000101",
          code: "PG-RETRY1",
          idempotency_key: fishKey1,
          delta: "50",
          reason: "客服调账测试",
        })
      )
    );
    expect(decodeURIComponent(replayFishLoc)).toContain("请勿重复提交同一笔操作");
    expect(loadStore().users[0]?.fish_balance).toBe(150);

    // 2. adjustFishAction negative-balance pre-write failure does not burn fishKey2
    const fishKey2 = crypto.randomUUID();
    const negBalLoc = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000101",
          code: "PG-RETRY1",
          idempotency_key: fishKey2,
          delta: "-9999",
          reason: "客服调账测试",
        })
      )
    );
    expect(decodeURIComponent(negBalLoc)).toContain("不能为负数");
    expect(loadStore().users[0]?.fish_balance).toBe(150);

    const fixedNegLoc = await runAction(() =>
      adjustFishAction(
        makeFormData({
          userId: "00000000-0000-0000-0000-000000000101",
          code: "PG-RETRY1",
          idempotency_key: fishKey2,
          delta: "-20",
          reason: "客服调账测试",
        })
      )
    );
    expect(fixedNegLoc).toContain("saved=1");
    expect(loadStore().users[0]?.fish_balance).toBe(130);

    // 3. saveAnnouncementAction with nonexistent gift_item_id does not burn annKey
    const annKey = crypto.randomUUID();
    const badItemLoc = await runAction(() =>
      saveAnnouncementAction(
        makeFormData({
          id: "",
          idempotency_key: annKey,
          kind: "announcement",
          gift_fish: "10",
          gift_item_id: "nonexistent_item_xyz",
          title_en: "Retry Ann",
          title_zh: "重试公告",
          body_en: "Body",
          body_zh: "正文",
        })
      )
    );
    expect(decodeURIComponent(badItemLoc)).toContain("不存在");
    expect(loadStore().announcements).toHaveLength(0);

    // Retry with gift_item_id="" and the SAME annKey succeeds
    const fixedAnnLoc = await runAction(() =>
      saveAnnouncementAction(
        makeFormData({
          id: "",
          idempotency_key: annKey,
          kind: "announcement",
          gift_fish: "10",
          gift_item_id: "",
          title_en: "Retry Ann",
          title_zh: "重试公告",
          body_en: "Body",
          body_zh: "正文",
        })
      )
    );
    expect(fixedAnnLoc).toBe("/announcements?saved=1");
    expect(loadStore().announcements).toHaveLength(1);

    // Replaying annKey after creation IS still rejected
    const replayAnnLoc = await runAction(() =>
      saveAnnouncementAction(
        makeFormData({
          id: "",
          idempotency_key: annKey,
          kind: "announcement",
          gift_fish: "10",
          gift_item_id: "",
          title_en: "Retry Ann",
          title_zh: "重试公告",
          body_en: "Body",
          body_zh: "正文",
        })
      )
    );
    expect(decodeURIComponent(replayAnnLoc)).toContain("请勿重复提交同一笔操作");
    expect(loadStore().announcements).toHaveLength(1);
  });

  it("rejects oversized uploads before buffering, rejects polyglot PNGs, and returns 404 on traversal/subdir GET", async () => {
    const store = loadStore();
    const packId = store.packs[0]!.id;

    // 1. Oversized file rejected BEFORE arrayBuffer() is called in uploadCover
    const oversizedFile = new File([new Uint8Array(MAX_UPLOAD_BYTES + 1)], "huge.png", {
      type: "image/png",
    });
    const arrayBufferSpy = vi.spyOn(oversizedFile, "arrayBuffer");
    const coverErrLoc = await runAction(() =>
      uploadCover(makeFormData({ id: packId, file: oversizedFile }))
    );
    expect(decodeURIComponent(coverErrLoc)).toContain("5MB");
    expect(arrayBufferSpy).not.toHaveBeenCalled();

    // 2. Oversized file rejected with 400 in POST /api/uploads
    const apiHugeForm = makeFormData({
      id: packId,
      file: new File([new Uint8Array(MAX_UPLOAD_BYTES + 1)], "huge.png", { type: "image/png" }),
    });
    const apiHugeRes = await uploadApiPost(
      new Request("http://127.0.0.1/api/uploads", {
        method: "POST",
        headers: { cookie: `${ADMIN_COOKIE_NAME}=${sessionToken}` },
        body: apiHugeForm,
      })
    );
    expect(apiHugeRes.status).toBe(400);

    // 3. Polyglot PNG rejected with 400 and zero files written
    const polyglotPng = Buffer.concat([
      Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      Buffer.from("<script>alert(1)</script>CORRUPT"),
    ]);
    const polyRes = await uploadApiPost(
      new Request("http://127.0.0.1/api/uploads", {
        method: "POST",
        headers: { cookie: `${ADMIN_COOKIE_NAME}=${sessionToken}` },
        body: makeFormData({
          id: packId,
          file: new File([polyglotPng], "polyglot.png", { type: "image/png" }),
        }),
      })
    );
    expect(polyRes.status).toBe(400);
    expect(fs.existsSync(getUploadsDir())).toBe(false);

    // 4. Valid upload succeeds, then traversal & subdir GETs return 404 (never 200 or 500)
    const okRes = await uploadApiPost(
      new Request("http://127.0.0.1/api/uploads", {
        method: "POST",
        headers: { cookie: `${ADMIN_COOKIE_NAME}=${sessionToken}` },
        body: makeFormData({
          id: packId,
          file: new File([VALID_PNG_BYTES], "valid.png", { type: "image/png" }),
        }),
      })
    );
    expect(okRes.status).toBe(200);
    const { filename } = (await okRes.json()) as { filename: string };

    const traversalRes = await uploadApiGet(
      new Request(`http://127.0.0.1/api/uploads?name=${encodeURIComponent(`../../${filename}`)}`, {
        headers: { cookie: `${ADMIN_COOKIE_NAME}=${sessionToken}` },
      })
    );
    expect(traversalRes.status).toBe(404);

    fs.mkdirSync(path.join(getUploadsDir(), "subdir"), { recursive: true });
    const subdirRes = await uploadApiGet(
      new Request("http://127.0.0.1/api/uploads?name=subdir", {
        headers: { cookie: `${ADMIN_COOKIE_NAME}=${sessionToken}` },
      })
    );
    expect(subdirRes.status).toBe(404);
  });

  it("preserves pro_daily_journal_fish_cap/quick_checkin_fish, saves remote ops & paywall configs, and deletes user accounts with audit logs", async () => {
    expect(
      await runAction(() =>
        saveRulesAction(
          makeFormData({
            welcome_bonus_fish: "50",
            daily_first_journal_fish: "30",
            extra_journal_fish: "10",
            daily_journal_fish_cap: "60",
            streak_7_bonus_fish: "100",
            pro_fish_multiplier: "1.25",
          })
        )
      )
    ).toBe("/economy?saved=1");
    expect(loadStore().rules.pro_daily_journal_fish_cap).toBe(75);
    expect(loadStore().rules.quick_checkin_fish).toBe(10);

    expect(
      await runAction(() =>
        saveRulesAction(
          makeFormData({
            welcome_bonus_fish: "50",
            daily_first_journal_fish: "30",
            extra_journal_fish: "10",
            daily_journal_fish_cap: "60",
            pro_daily_journal_fish_cap: "85",
            quick_checkin_fish: "12",
            streak_7_bonus_fish: "100",
            pro_fish_multiplier: "1.25",
          })
        )
      )
    ).toBe("/economy?saved=1");
    expect(loadStore().rules.pro_daily_journal_fish_cap).toBe(85);
    expect(loadStore().rules.quick_checkin_fish).toBe(12);

    expect(
      await runAction(() =>
        saveClientOpsConfigAction(
          makeFormData({
            ads_enabled: "on",
            splash_ads_enabled: "on",
            interstitial_ads_enabled: "",
            rewarded_ads_enabled: "on",
            intro_ad_free_sessions: "4",
            hot_start_splash_cooldown_seconds: "90",
            interstitial_cooldown_seconds: "120",
            interstitial_daily_cap: "8",
            min_supported_android_version_code: "7",
            min_supported_ios_build: "7",
            maintenance_mode: "on",
            maintenance_message_zh: "临时维护通知",
          })
        )
      )
    ).toBe("/ops?saved=1");
    const opsCfg = loadStore().clientOpsConfig;
    expect(opsCfg?.interstitial_ads_enabled).toBe(false);
    expect(opsCfg?.intro_ad_free_sessions).toBe(4);
    expect(opsCfg?.interstitial_daily_cap).toBe(8);
    expect(opsCfg?.maintenance_mode).toBe(true);
    expect(opsCfg?.maintenance_message_i18n.zh).toBe("临时维护通知");

    expect(
      await runAction(() =>
        savePaywallConfigAction(
          makeFormData({
            show_weekly_option: "on",
            show_lifetime_option: "",
            highlight_plan: "monthly",
            default_trial_days: "14",
            winback_cooldown_days: "21",
          })
        )
      )
    ).toBe("/ops?saved=1");
    const paywallCfg = loadStore().paywallConfig;
    expect(paywallCfg?.show_weekly_option).toBe(true);
    expect(paywallCfg?.show_lifetime_option).toBe(false);
    expect(paywallCfg?.winback_cooldown_days).toBe(21);

    const store = loadStore();
    const targetId = "00000000-0000-0000-0000-000000000777";
    store.users.push({
      id: targetId,
      display_code: "PG-DEL777",
      revenuecat_app_user_id: targetId,
      fish_balance: 50,
      is_pro: false,
      pro_source: "none",
      pro_expires_at: null,
      owned_pack_ids: [],
    });
    saveStore(store);

    const delLoc = await runAction(() =>
      deleteUserAccountAction(
        makeFormData({
          userId: targetId,
          code: "PG-DEL777",
          idempotency_key: crypto.randomUUID(),
          reason: "GDPR 邮件申请删号",
        })
      )
    );
    expect(delLoc).toContain("saved=1");
    expect(loadStore().users.some((u) => u.id === targetId)).toBe(false);
    const logs = await listAuditLogs({ actionType: "delete_user_account" });
    expect(logs).toHaveLength(1);
    expect(logs[0]?.target_user_id).toBeNull();
  });
});
