import fs from "fs";
import os from "os";
import path from "path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  createPack,
  deletePack,
  deleteStickerItem,
  handleAdReport,
  handleUserReport,
  listAdReports,
  listAuditLogs,
  listPackSales,
  listUserReports,
  loadAnalyticsOverview,
  parseOptionalFiniteNumber,
  readUpload,
  recordAuditLog,
  revokePro,
  sanitizeSupabaseError,
  saveStickerItemUpload,
  saveUpload,
  searchUser,
  toFiniteNumber,
  updatePack,
  upsertAnnouncement,
  upsertEvent,
  validateOptionalHttpUrl,
} from "@/lib/backend";
import { getUploadsDir, loadStore, saveStore } from "@/lib/store";
import { AdminError, type Announcement, type Pack, type SeasonalEvent } from "@/lib/types";

const ORIGINAL_ENV = { ...process.env };

// Valid 1x1 transparent PNG (67 bytes)
const VALID_PNG_BYTES = Buffer.from(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  "base64"
);

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(body === null ? "" : JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function makeBaseEvent(overrides: Partial<SeasonalEvent> = {}): SeasonalEvent {
  return {
    id: "evt_winter_1",
    slug: "winter-festival",
    title_i18n: { en: "Winter Festival", zh: "冬日庆典" },
    description_i18n: { en: "Cozy winter", zh: "温暖冬日" },
    available_from: "2026-12-01T00:00:00.000Z",
    available_until: "2026-12-31T00:00:00.000Z",
    tiers: [
      {
        tier: 1,
        points_required: 30,
        free_reward_fish: 20,
        free_reward_item_id: null,
        pro_reward_fish: 40,
        pro_reward_item_id: null,
      },
    ],
    badge_asset_key: "stk_ui_event_lantern",
    is_active: true,
    ...overrides,
  };
}

function makeBaseAnnouncement(overrides: Partial<Announcement> = {}): Announcement {
  return {
    id: "",
    kind: "penguin_letter",
    title_i18n: { en: "Hello", zh: "你好" },
    body_i18n: { en: "Body", zh: "正文" },
    gift_fish: 20,
    gift_item_id: null,
    min_app_version: null,
    starts_at: "2026-12-10T00:00:00.000Z",
    ends_at: "2026-12-20T00:00:00.000Z",
    is_active: true,
    ...overrides,
  };
}

describe("backend local & Supabase mode hardening", () => {
  let tmpDir: string;

  beforeEach(() => {
    process.env = { ...ORIGINAL_ENV };
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "peelpage-backend-test-"));
    process.env.ADMIN_DATA_DIR = tmpDir;
    delete process.env.SUPABASE_URL;
    delete process.env.SUPABASE_SERVICE_ROLE_KEY;
    delete process.env.PUBLIC_STORAGE_BASE_URL;
    delete process.env.PUBLIC_STORAGE_TENANT_ID;
  });

  afterEach(() => {
    process.env = { ...ORIGINAL_ENV };
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  describe("analytics & pack sales in remote Supabase RPC mode", () => {
    beforeEach(() => {
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-service-role-key";
    });

    it("consumes enriched 0013 RPC fields with ZERO full-table scans of user_items, fish_ledger, or user_inventory", async () => {
      const requestedUrls: string[] = [];
      const fetchMock = vi.fn(async (input: string | URL | Request) => {
        const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
        requestedUrls.push(url);

        if (url.includes("/rest/v1/sticker_packs")) {
          return jsonResponse([
            {
              id: "pack-1",
              slug: "cozy-cafe",
              category: "cozy",
              title_i18n: { zh: "暖暖咖啡馆", en: "Cozy Cafe" },
              description_i18n: {},
              cover_image_url: "",
              badge_tag: null,
              regular_price_fish: 120,
              pro_price_fish: 60,
              is_pro_exclusive: false,
              status: "published",
              sort_order: 1,
              available_from: null,
              available_until: null,
              author_name: "Studio",
              author_url: "",
              sticker_items: [],
            },
          ]);
        }
        if (url.includes("/rest/v1/shop_items")) {
          return jsonResponse([
            {
              id: "food_salmon",
              kind: "food",
              title_i18n: { zh: "三文鱼", en: "Salmon" },
              description_i18n: {},
              asset_key: "stk_food_salmon",
              regular_price_fish: 20,
              pro_price_fish: 15,
              sale_price_fish: null,
              sale_until: null,
              is_pro_exclusive: false,
              is_available: true,
              stackable: true,
              max_owned: 99,
              sort_order: 1,
              metadata_json: "{}",
            },
            {
              id: "gacha_ice_tea",
              kind: "decor",
              title_i18n: { zh: "极光冰茶", en: "Ice Tea" },
              description_i18n: {},
              asset_key: "stk_gacha_ice_tea",
              regular_price_fish: 0,
              pro_price_fish: 0,
              sale_price_fish: null,
              sale_until: null,
              is_pro_exclusive: false,
              is_available: false,
              stackable: false,
              max_owned: 1,
              sort_order: 2,
              metadata_json: "{}",
            },
          ]);
        }
        if (url.includes("/rest/v1/rpc/service_analytics_overview")) {
          return jsonResponse({
            total_users: 420,
            pro_users: 84,
            total_fish_circulation: 98500,
            total_pack_purchases: 65,
            total_item_purchases: 310,
            total_gacha_pulls: 145,
            total_events_7d: 2500,
            total_item_fish_spent: 7400,
            total_gacha_prizes_issued: 112,
            event_counts: [{ event_name: "journal_save", count: 1800 }],
            ledger_by_reason: [
              { reason_type: "gacha_pull", total_delta: -4350, tx_count: 145 },
              { reason_type: "gacha_refund", total_delta: 495, tx_count: 33 },
              { reason_type: "item_purchase", total_delta: -7400, tx_count: 310 },
            ],
            pack_sales: [{ pack_id: "pack-1", count: 65, total_fish: 5400 }],
            item_sales: [
              {
                item_id: "food_salmon",
                count: 310,
                total_fish: 6200,
                owned_users: 190,
                total_quantity: 480,
              },
              {
                item_id: "gacha_ice_tea",
                count: 0,
                total_fish: 0,
                owned_users: 44,
                total_quantity: 44,
              },
            ],
          });
        }
        throw new Error(`Unexpected fetch URL: ${url}`);
      });
      vi.stubGlobal("fetch", fetchMock);

      const overview = await loadAnalyticsOverview();
      expect(overview.totalUsers).toBe(420);
      expect(overview.proUsers).toBe(84);
      expect(overview.totalPackPurchases).toBe(65);
      expect(overview.totalItemPurchases).toBe(310);
      expect(overview.totalItemFishSpent).toBe(7400);
      expect(overview.gachaStats).toEqual({
        pullCount: 145,
        grossFishSpent: 4350,
        refundCount: 33,
        refundFish: 495,
        netFishSpent: 3855,
        totalPrizesIssued: 112,
      });
      expect(overview.itemSales).toHaveLength(2);
      expect(overview.itemSales[0]).toMatchObject({
        item_id: "food_salmon",
        title: "三文鱼",
        owned_users: 190,
        total_quantity: 480,
        purchase_count: 310,
        total_fish: 6200,
      });
      expect(overview.itemSales[1]).toMatchObject({
        item_id: "gacha_ice_tea",
        is_gacha_prize: true,
        owned_users: 44,
        total_quantity: 44,
      });

      expect(requestedUrls.some((u) => u.includes("/rest/v1/user_items"))).toBe(false);
      expect(requestedUrls.some((u) => u.includes("/rest/v1/fish_ledger"))).toBe(false);
      expect(requestedUrls.some((u) => u.includes("/rest/v1/user_inventory"))).toBe(false);
    });

    it("degrades gracefully on pre-0013 RPC responses lacking ownership & top-level extended fields", async () => {
      const requestedUrls: string[] = [];
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          requestedUrls.push(url);
          if (url.includes("/rest/v1/sticker_packs")) return jsonResponse([]);
          if (url.includes("/rest/v1/shop_items")) return jsonResponse([]);
          if (url.includes("/rest/v1/rpc/service_analytics_overview")) {
            return jsonResponse({
              total_users: 10,
              pro_users: 2,
              total_fish_circulation: 500,
              total_pack_purchases: 3,
              total_item_purchases: 4,
              total_gacha_pulls: 5,
              total_events_7d: 12,
              event_counts: [],
              ledger_by_reason: [{ reason_type: "gacha_pull", total_delta: -150, tx_count: 5 }],
              pack_sales: [],
              item_sales: [
                { item_id: "food_salmon", count: 3, total_fish: 60 },
                { item_id: "food_berry", count: 1, total_fish: 15 },
              ],
            });
          }
          throw new Error(`Unexpected fetch URL: ${url}`);
        })
      );

      const overview = await loadAnalyticsOverview();
      expect(overview.totalItemPurchases).toBe(4);
      expect(overview.totalItemFishSpent).toBe(75);
      expect(overview.gachaStats.pullCount).toBe(5);
      expect(overview.gachaStats.totalPrizesIssued).toBe(0);
      expect(overview.itemSales[0]?.owned_users).toBe(0);
      expect(overview.itemSales[0]?.total_quantity).toBe(0);
      expect(requestedUrls.some((u) => u.includes("/rest/v1/user_items"))).toBe(false);
      expect(requestedUrls.some((u) => u.includes("/rest/v1/fish_ledger"))).toBe(false);
    });

    it("listPackSales() uses service_analytics_overview RPC and NEVER scans user_inventory", async () => {
      const requestedUrls: string[] = [];
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          requestedUrls.push(url);
          if (url.includes("/rest/v1/rpc/service_analytics_overview")) {
            return jsonResponse({
              pack_sales: [{ pack_id: "pack-alpha", count: 17, total_fish: 1700 }],
            });
          }
          throw new Error(`Unexpected fetch URL: ${url}`);
        })
      );

      const sales = await listPackSales();
      expect(sales["pack-alpha"]).toEqual({
        pack_id: "pack-alpha",
        purchase_count: 17,
        total_fish: 1700,
      });
      expect(requestedUrls.some((u) => u.includes("/rest/v1/user_inventory"))).toBe(false);
    });

    it("parses all-string and partial-string Postgres bigint/numeric RPC payloads accurately", async () => {
      expect(parseOptionalFiniteNumber(42)).toBe(42);
      expect(parseOptionalFiniteNumber(" 42 ")).toBe(42);
      expect(parseOptionalFiniteNumber("0")).toBe(0);
      expect(parseOptionalFiniteNumber("-900")).toBe(-900);
      expect(parseOptionalFiniteNumber("")).toBeNull();
      expect(parseOptionalFiniteNumber("   ")).toBeNull();
      expect(parseOptionalFiniteNumber(null)).toBeNull();
      expect(parseOptionalFiniteNumber(undefined)).toBeNull();
      expect(parseOptionalFiniteNumber(true)).toBeNull();
      expect(parseOptionalFiniteNumber(false)).toBeNull();
      expect(parseOptionalFiniteNumber(Number.NaN)).toBeNull();
      expect(parseOptionalFiniteNumber(Number.POSITIVE_INFINITY)).toBeNull();
      expect(parseOptionalFiniteNumber("Infinity")).toBeNull();
      expect(toFiniteNumber("NaN", 0)).toBe(0);

      // 1. All-string bigint RPC payload
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/sticker_packs")) return jsonResponse([]);
          if (url.includes("/rest/v1/shop_items")) return jsonResponse([]);
          if (url.includes("/rest/v1/rpc/service_analytics_overview")) {
            return jsonResponse({
              total_users: "42",
              pro_users: "9",
              total_fish_circulation: "12345",
              total_pack_purchases: "7",
              total_item_purchases: "12",
              total_item_fish_spent: "900",
              total_gacha_pulls: "9",
              total_gacha_prizes_issued: "14",
              total_events_7d: "88",
              event_counts: [{ event_name: "journal_save", count: "77" }],
              ledger_by_reason: [
                { reason_type: "gacha_pull", total_delta: "-270", tx_count: "9" },
                { reason_type: "gacha_refund", total_delta: "45", tx_count: "3" },
              ],
              pack_sales: [{ pack_id: "pack-str", count: "7", total_fish: "700" }],
              item_sales: [
                {
                  item_id: "food_salmon",
                  count: "12",
                  total_fish: "900",
                  owned_users: "10",
                  total_quantity: "25",
                },
              ],
            });
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      const allStrings = await loadAnalyticsOverview();
      expect(allStrings.totalUsers).toBe(42);
      expect(allStrings.proUsers).toBe(9);
      expect(allStrings.totalFishCirculation).toBe(12345);
      expect(allStrings.totalPackPurchases).toBe(7);
      expect(allStrings.totalItemPurchases).toBe(12);
      expect(allStrings.totalItemFishSpent).toBe(900);
      expect(allStrings.totalEvents7d).toBe(88);
      expect(allStrings.eventCounts).toEqual([{ event_name: "journal_save", count: 77 }]);
      expect(allStrings.gachaStats).toEqual({
        pullCount: 9,
        grossFishSpent: 270,
        refundCount: 3,
        refundFish: 45,
        netFishSpent: 225,
        totalPrizesIssued: 14,
      });

      const packSales = await listPackSales();
      expect(packSales["pack-str"]).toEqual({
        pack_id: "pack-str",
        purchase_count: 7,
        total_fish: 700,
      });

      // 2. Partial-string bigint RPC payload honors authoritative top-level string fields
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/sticker_packs")) return jsonResponse([]);
          if (url.includes("/rest/v1/shop_items")) return jsonResponse([]);
          if (url.includes("/rest/v1/rpc/service_analytics_overview")) {
            return jsonResponse({
              total_users: 42,
              pro_users: 5,
              total_fish_circulation: 1000,
              total_pack_purchases: 0,
              total_item_purchases: "12",
              total_item_fish_spent: "900",
              total_gacha_pulls: "9",
              total_gacha_prizes_issued: "14",
              total_events_7d: 0,
              event_counts: null,
              ledger_by_reason: null,
              pack_sales: null,
              item_sales: [
                { item_id: "food_salmon", count: "12", total_fish: "450" },
                { item_id: "food_berry", count: "3", total_fish: "50" },
              ],
            });
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      const partialStrings = await loadAnalyticsOverview();
      expect(partialStrings.totalItemPurchases).toBe(12);
      expect(partialStrings.totalItemFishSpent).toBe(900);
      expect(partialStrings.gachaStats.pullCount).toBe(9);
      expect(partialStrings.gachaStats.totalPrizesIssued).toBe(14);
    });

    it("handles null item_id and classifies deleted gacha_* prizes consistently without throwing", async () => {
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/sticker_packs")) return jsonResponse([]);
          if (url.includes("/rest/v1/shop_items")) return jsonResponse([]);
          if (url.includes("/rest/v1/rpc/service_analytics_overview")) {
            return jsonResponse({
              total_users: 5,
              pro_users: 1,
              total_fish_circulation: 200,
              total_pack_purchases: 0,
              total_events_7d: 0,
              event_counts: [],
              ledger_by_reason: [],
              pack_sales: [],
              item_sales: [
                { item_id: null, count: 1, total_fish: 10, owned_users: 1, total_quantity: 1 },
                {
                  item_id: "gacha_legacy_plushie",
                  count: 0,
                  total_fish: 0,
                  owned_users: 2,
                  total_quantity: 3,
                },
                {
                  item_id: "gacha_antarctic_box",
                  count: 4,
                  total_fish: 120,
                  owned_users: 0,
                  total_quantity: 0,
                },
              ],
            });
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      const overview = await loadAnalyticsOverview();
      const nullRow = overview.itemSales.find((row) => row.item_id === "unknown");
      expect(nullRow).toBeDefined();
      expect(nullRow?.is_gacha_prize).toBe(false);

      const legacyPrize = overview.itemSales.find((row) => row.item_id === "gacha_legacy_plushie");
      expect(legacyPrize).toMatchObject({
        item_id: "gacha_legacy_plushie",
        kind: "decor",
        is_gacha_prize: true,
        total_quantity: 3,
      });

      const gachaBox = overview.itemSales.find((row) => row.item_id === "gacha_antarctic_box");
      expect(gachaBox).toMatchObject({
        item_id: "gacha_antarctic_box",
        kind: "gacha",
        is_gacha_prize: false,
      });
      expect(overview.gachaStats.totalPrizesIssued).toBe(3);
    });
  });

  describe("analytics in local store.json mode", () => {
    it("computes ownership, item purchases, gacha prizes, and pack sales from store.json", async () => {
      const store = loadStore();
      const firstPack = store.packs[0]!;
      store.users = [
        {
          id: "u1",
          display_code: "PG-AAA111",
          revenuecat_app_user_id: "rc_1",
          fish_balance: 300,
          is_pro: true,
          pro_source: "lifetime",
          pro_expires_at: null,
          owned_pack_ids: [firstPack.id],
        },
      ];
      store.userItems = {
        u1: [
          { item_id: "gacha_ice_tea", quantity: 1 },
          { item_id: store.shopItems[0]!.id, quantity: 3 },
        ],
      };
      store.ledger = [
        {
          id: "l1",
          user_id: "u1",
          delta: -120,
          balance_after: 300,
          reason_type: "shop_purchase",
          ref_id: firstPack.id,
          note: "fish_regular",
          created_at: new Date().toISOString(),
        },
        {
          id: "l2",
          user_id: "u1",
          delta: -40,
          balance_after: 260,
          reason_type: "item_purchase",
          ref_id: store.shopItems[0]!.id,
          note: "fish_regular",
          created_at: new Date().toISOString(),
        },
        {
          id: "l3",
          user_id: "u1",
          delta: -30,
          balance_after: 230,
          reason_type: "gacha_pull",
          note: "gacha",
          created_at: new Date().toISOString(),
        },
      ];
      saveStore(store);

      const overview = await loadAnalyticsOverview();
      expect(overview.totalUsers).toBe(1);
      expect(overview.proUsers).toBe(1);
      expect(overview.totalPackPurchases).toBe(1);
      expect(overview.totalItemPurchases).toBe(1);
      expect(overview.totalItemFishSpent).toBe(40);
      expect(overview.gachaStats.pullCount).toBe(1);
      expect(overview.gachaStats.totalPrizesIssued).toBe(1);

      // Deleted/unmapped gacha_* prize is still counted in local mode too
      const storeWithLegacy = loadStore();
      storeWithLegacy.userItems = {
        u1: [{ item_id: "gacha_legacy_plushie", quantity: 2 }],
      };
      saveStore(storeWithLegacy);
      const legacyOverview = await loadAnalyticsOverview();
      expect(legacyOverview.gachaStats.totalPrizesIssued).toBe(2);
      expect(
        legacyOverview.itemSales.find((row) => row.item_id === "gacha_legacy_plushie")
      ).toMatchObject({
        item_id: "gacha_legacy_plushie",
        kind: "decor",
        is_gacha_prize: true,
        total_quantity: 2,
      });
    });
  });

  describe("updatePack validation", () => {
    it("enforces status enum and http(s) author_url scheme", async () => {
      const store = loadStore();
      const targetPack: Pack = { ...store.packs[0]! };

      await expect(updatePack({ ...targetPack, status: "archived" })).rejects.toThrow(AdminError);
      await expect(updatePack({ ...targetPack, author_url: "javascript:alert(1)" })).rejects.toThrow(
        AdminError
      );
      await expect(
        updatePack({ ...targetPack, author_url: "data:text/html,<script>alert(1)</script>" })
      ).rejects.toThrow(AdminError);
      await expect(updatePack({ ...targetPack, author_url: "vbscript:msgbox(1)" })).rejects.toThrow(
        AdminError
      );
      await expect(updatePack({ ...targetPack, author_url: "file:///etc/passwd" })).rejects.toThrow(
        AdminError
      );
      await expect(updatePack({ ...targetPack, author_url: "not a url" })).rejects.toThrow(
        AdminError
      );

      await updatePack({
        ...targetPack,
        status: "draft",
        author_url: "https://artist.peelpage.app/work",
      });
      const updated = loadStore().packs.find((p) => p.id === targetPack.id);
      expect(updated?.status).toBe("draft");
      expect(updated?.author_url).toBe("https://artist.peelpage.app/work");

      await updatePack({ ...targetPack, status: "published", author_url: "" });
      const cleared = loadStore().packs.find((p) => p.id === targetPack.id);
      expect(cleared?.author_url).toBe("");

      // ASCII control characters & internal whitespace must be rejected
      expect(() =>
        validateOptionalHttpUrl("https://example.com/\r\nSet-Cookie: evil=1", "URL")
      ).toThrow(AdminError);
      expect(() => validateOptionalHttpUrl("ht\ttps://example.com/path", "URL")).toThrow(
        AdminError
      );
      expect(() => validateOptionalHttpUrl("https://example.com/a\nb", "URL")).toThrow(AdminError);
      expect(() => validateOptionalHttpUrl("https://example.com/a\u0000b", "URL")).toThrow(
        AdminError
      );
      await expect(
        updatePack({ ...targetPack, author_url: "https://example.com/\r\nSet-Cookie: evil=1" })
      ).rejects.toThrow(AdminError);
    });
  });

  describe("announcement & event local/Supabase parity validation", () => {
    it("validates announcement kind and gift_item_id in local mode", async () => {
      const store = loadStore();
      const realItemId = store.shopItems[0]!.id;

      await expect(
        upsertAnnouncement(makeBaseAnnouncement({ kind: "invalid_kind" as Announcement["kind"] }))
      ).rejects.toThrow(AdminError);

      await expect(
        upsertAnnouncement(makeBaseAnnouncement({ gift_item_id: "nonexistent_item_xyz" }))
      ).rejects.toThrow(AdminError);

      const savedId = await upsertAnnouncement(makeBaseAnnouncement({ gift_item_id: realItemId }));
      expect(savedId).toBeTruthy();
      expect(loadStore().announcements.find((a) => a.id === savedId)?.gift_item_id).toBe(realItemId);
    });

    it("validates announcement gift_item_id in remote Supabase mode", async () => {
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";

      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/shop_items?id=eq.missing_item")) {
            return jsonResponse([]);
          }
          if (url.includes("/rest/v1/shop_items?id=eq.food_salmon")) {
            return jsonResponse([{ id: "food_salmon" }]);
          }
          if (url.includes("/rest/v1/announcements?on_conflict=id")) {
            return jsonResponse(null, 201);
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      await expect(
        upsertAnnouncement(makeBaseAnnouncement({ gift_item_id: "missing_item" }))
      ).rejects.toThrow(AdminError);

      const savedId = await upsertAnnouncement(
        makeBaseAnnouncement({ id: "ann-1", gift_item_id: "food_salmon" })
      );
      expect(savedId).toBe("ann-1");
    });

    it("enforces event slug uniqueness across distinct IDs in local and Supabase modes", async () => {
      await upsertEvent(makeBaseEvent({ id: "evt_1", slug: "aurora-night" }));

      // Same ID update with same slug succeeds
      await upsertEvent(makeBaseEvent({ id: "evt_1", slug: "aurora-night", is_active: false }));
      // Different ID with same slug fails
      await expect(
        upsertEvent(makeBaseEvent({ id: "evt_2", slug: "aurora-night" }))
      ).rejects.toThrow(AdminError);

      // Now test remote Supabase mode
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";

      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/seasonal_events?slug=eq.aurora-night")) {
            return jsonResponse([{ id: "evt_1" }]);
          }
          if (url.includes("/rest/v1/seasonal_events?on_conflict=id")) {
            return jsonResponse(null, 201);
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      await expect(
        upsertEvent(makeBaseEvent({ id: "evt_2", slug: "aurora-night" }))
      ).rejects.toThrow(AdminError);

      await expect(
        upsertEvent(makeBaseEvent({ id: "evt_1", slug: "aurora-night" }))
      ).resolves.toBeUndefined();
    });
  });

  describe("saveUpload magic-byte & pack-existence checks (zero orphan files)", () => {
    it("rejects invalid bytes and checks pack existence BEFORE writing local files", async () => {
      const store = loadStore();
      const existingPackId = store.packs[0]!.id;

      await expect(
        saveUpload(existingPackId, Buffer.from("not-an-image"), "fake.png")
      ).rejects.toThrow(AdminError);

      await expect(
        saveUpload("non-existent-pack-id", VALID_PNG_BYTES, "cover.png")
      ).rejects.toThrow(AdminError);

      // Verify zero orphan files were written
      const uploadsDir = getUploadsDir();
      expect(fs.existsSync(uploadsDir)).toBe(false);

      const uploaded = await saveUpload(existingPackId, VALID_PNG_BYTES, "cover.png");
      expect(uploaded.mime).toBe("image/png");
      expect(readUpload(uploaded.filename)).not.toBeNull();
      expect(readUpload("../store.json")).toBeNull();
    });

    it("verifies pack exists BEFORE calling Supabase Storage upload in remote mode", async () => {
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";
      const calledUrls: string[] = [];

      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          calledUrls.push(url);
          if (url.includes("/rest/v1/sticker_packs?id=eq.missing-pack")) {
            return jsonResponse([]);
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      await expect(saveUpload("missing-pack", VALID_PNG_BYTES, "cover.png")).rejects.toThrow(
        AdminError
      );
      expect(calledUrls.some((u) => u.includes("/storage/v1/object"))).toBe(false);
    });

    it("rejects polyglot PNG and corrupt JPEG payloads via sharp decode in both local and remote modes", async () => {
      const store = loadStore();
      const existingPackId = store.packs[0]!.id;
      const polyglotPng = Buffer.concat([
        Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
        Buffer.from("<script>alert(1)</script>CORRUPT"),
      ]);
      const corruptJpeg = Buffer.concat([
        Buffer.from([0xff, 0xd8, 0xff]),
        Buffer.from("NOT_A_JPEG_PAYLOAD"),
      ]);

      // Local mode: reject both with zero files written
      await expect(saveUpload(existingPackId, polyglotPng, "polyglot.png")).rejects.toThrow(
        AdminError
      );
      await expect(saveUpload(existingPackId, corruptJpeg, "corrupt.jpg")).rejects.toThrow(
        AdminError
      );
      expect(fs.existsSync(getUploadsDir())).toBe(false);

      // Remote Supabase mode: reject both with zero Storage calls made
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";
      const calledUrls: string[] = [];
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          calledUrls.push(url);
          if (url.includes("/rest/v1/sticker_packs")) {
            return jsonResponse([{ id: existingPackId }]);
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      await expect(saveUpload(existingPackId, polyglotPng, "polyglot.png")).rejects.toThrow(
        AdminError
      );
      await expect(saveUpload(existingPackId, corruptJpeg, "corrupt.jpg")).rejects.toThrow(
        AdminError
      );
      expect(calledUrls.some((u) => u.includes("/storage/v1/object"))).toBe(false);
    });

    it("sanitizes pack ID prefixes in filenames and hardens readUpload against traversal and subdirectories", async () => {
      const store = loadStore();
      const target = store.packs[0]!;
      target.id = "../pwned";
      saveStore(store);

      const uploaded = await saveUpload("../pwned", VALID_PNG_BYTES, "cover.png");
      expect(uploaded.filename.startsWith("pwned-")).toBe(true);
      expect(uploaded.filename).not.toContain("/");
      expect(uploaded.filename).not.toContain("..");
      expect(readUpload(uploaded.filename)).not.toBeNull();

      // Traversal prefix must return null even when target filename exists
      expect(readUpload(`../../${uploaded.filename}`)).toBeNull();
      expect(readUpload(`..\\${uploaded.filename}`)).toBeNull();
      expect(readUpload(`${uploaded.filename}\u0000.png`)).toBeNull();

      // Subdirectory inside uploads/ must return null instead of throwing EISDIR
      const subDir = path.join(getUploadsDir(), "subdir");
      fs.mkdirSync(subDir, { recursive: true });
      expect(readUpload("subdir")).toBeNull();
    });

    it("writes direct Cloudflare R2 public URLs when PUBLIC_STORAGE_BASE_URL is configured and rejects non-HTTPS values before upload", async () => {
      process.env.SUPABASE_URL = "https://api-peelpage.poyocraft.com";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";
      process.env.PUBLIC_STORAGE_BASE_URL = "https://assets.poyocraft.com/";
      process.env.PUBLIC_STORAGE_TENANT_ID = "stub";

      let patchedCoverUrl = "";
      const calledUrls: string[] = [];
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          calledUrls.push(url);
          if (url.includes("/rest/v1/sticker_packs?id=eq.pack-r2&select=id")) {
            return jsonResponse([{ id: "pack-r2" }]);
          }
          if (url.includes("/storage/v1/object/info/authenticated/stickers/")) {
            return jsonResponse({ version: "v-r2-uuid-1234" }, 200);
          }
          if (url.includes("/storage/v1/object/stickers/")) {
            return jsonResponse({ Key: "stickers/ok" }, 200);
          }
          if (url.includes("/rest/v1/sticker_packs?id=eq.pack-r2") && init?.method === "PATCH") {
            const body = JSON.parse(String(init.body)) as { cover_image_url: string };
            patchedCoverUrl = body.cover_image_url;
            return new Response(null, { status: 204 });
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      const uploaded = await saveUpload("pack-r2", VALID_PNG_BYTES, "cover.png");
      expect(uploaded.coverUrl).toBe(
        `https://assets.poyocraft.com/stub/stickers/${uploaded.filename}/v-r2-uuid-1234`
      );
      expect(patchedCoverUrl).toBe(uploaded.coverUrl);
      expect(calledUrls.some((u) => u.includes("api-peelpage.poyocraft.com/storage/v1/object/stickers/"))).toBe(true);

      // Without PUBLIC_STORAGE_BASE_URL, falls back to Supabase public storage URL
      delete process.env.PUBLIC_STORAGE_BASE_URL;
      const fallbackUploaded = await saveUpload("pack-r2", VALID_PNG_BYTES, "cover.png");
      expect(fallbackUploaded.coverUrl).toBe(
        `https://api-peelpage.poyocraft.com/storage/v1/object/public/stickers/${fallbackUploaded.filename}`
      );
      expect(patchedCoverUrl).toBe(fallbackUploaded.coverUrl);

      // Non-HTTPS PUBLIC_STORAGE_BASE_URL must fail before hitting Storage API
      process.env.PUBLIC_STORAGE_BASE_URL = "http://assets.poyocraft.com";
      const beforeCount = calledUrls.length;
      await expect(saveUpload("pack-r2", VALID_PNG_BYTES, "cover.png")).rejects.toThrow(AdminError);
      expect(calledUrls.length).toBe(beforeCount);
    });

    it("supports creating packs, uploading individual sticker items to R2, and deleting items/packs", async () => {
      const created = await createPack({
        slug: "new_year_2027_test",
        category: "sticker_pack",
        title_i18n: { en: "Hello 2027", zh: "2027 跨年" },
        description_i18n: { en: "New Year pack", zh: "跨年贴纸包" },
        cover_image_url: "",
        badge_tag: "new",
        regular_price_fish: 240,
        pro_price_fish: 180,
        sale_price_fish: 180,
        sale_until: "2027-01-05T00:00:00.000Z",
        is_pro_exclusive: false,
        status: "published",
        sort_order: 12,
        available_from: "2026-12-26T00:00:00.000Z",
        available_until: "2027-01-31T23:59:59.000Z",
        author_name: "PeelPage Studio",
        author_url: "",
      });
      expect(created.id).toBeTruthy();
      expect(created.slug).toBe("new_year_2027_test");

      const uploaded = await saveStickerItemUpload(created.id, "stk_ny27_test", VALID_PNG_BYTES, {
        sortOrder: 0,
      });
      expect(uploaded.itemKey).toBe("stk_ny27_test");
      expect(uploaded.imageUrl.startsWith("/api/uploads/")).toBe(true);
      expect(uploaded.thumbnailUrl.startsWith("/api/uploads/thumb-")).toBe(true);

      let packAfter = loadStore().packs.find((p) => p.id === created.id);
      expect(packAfter?.items.length).toBe(1);
      expect(packAfter?.asset_version).toBe(2);

      await deleteStickerItem(created.id, "stk_ny27_test");
      packAfter = loadStore().packs.find((p) => p.id === created.id);
      expect(packAfter?.items.length).toBe(0);

      await deletePack(created.id);
      expect(loadStore().packs.some((p) => p.id === created.id)).toBe(false);
    });
  });

  describe("PostgREST & Storage error sanitization", () => {
    it("maps Postgres codes and HTTP status codes without leaking raw SQL/JSON details", () => {
      const raw23505 = JSON.stringify({
        code: "23505",
        message: 'duplicate key value violates unique constraint "seasonal_events_slug_key"',
        details: "Key (slug)=(winter) already exists.",
      });
      const msg23505 = sanitizeSupabaseError(409, raw23505, "postgrest");
      expect(msg23505).toContain("冲突");
      expect(msg23505).not.toContain("seasonal_events_slug_key");
      expect(msg23505).not.toContain("23505");

      const raw23503 = JSON.stringify({
        code: "23503",
        message: 'insert or update on table "announcements" violates foreign key constraint',
      });
      const msg23503 = sanitizeSupabaseError(409, raw23503, "postgrest");
      expect(msg23503).not.toContain("announcements");

      expect(sanitizeSupabaseError(400, JSON.stringify({ code: "23514" }))).toContain("校验规则");
      expect(sanitizeSupabaseError(400, JSON.stringify({ code: "22P02" }))).toContain("格式");
      expect(sanitizeSupabaseError(403, JSON.stringify({ code: "42501" }))).toContain("权限");
      expect(sanitizeSupabaseError(406, JSON.stringify({ code: "PGRST116" }))).toContain("未找到");

      for (const status of [400, 401, 403, 404, 409, 413, 422, 429, 500, 503]) {
        const msg = sanitizeSupabaseError(
          status,
          '{"error":"internal_table_secret","stack":"Error at pg.js:12"}',
          "postgrest"
        );
        expect(msg.length).toBeGreaterThan(4);
        expect(msg).not.toContain("internal_table_secret");
        expect(msg).not.toContain("pg.js");
      }

      // Prototype property names must never resolve to Functions or Object.prototype
      for (const protoCode of ["__proto__", "constructor", "toString"]) {
        const msg = sanitizeSupabaseError(400, JSON.stringify({ code: protoCode }), "postgrest");
        expect(typeof msg).toBe("string");
        expect(msg).toBe("请求参数有误，请检查填写内容");
      }
    });

    it("sanitizes live Supabase Storage failure responses", async () => {
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";

      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/sticker_packs?id=eq.pack-1")) {
            return jsonResponse([{ id: "pack-1" }]);
          }
          if (url.includes("/storage/v1/object/stickers/")) {
            return new Response(
              JSON.stringify({
                statusCode: "413",
                error: "Payload too large",
                message: "bucket internal_bucket_xyz limit exceeded",
              }),
              { status: 413 }
            );
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      let caught: unknown;
      try {
        await saveUpload("pack-1", VALID_PNG_BYTES, "cover.png");
      } catch (error) {
        caught = error;
      }
      expect(caught).toBeInstanceOf(AdminError);
      expect((caught as Error).message).toContain("大小限制");
      expect((caught as Error).message).not.toContain("internal_bucket_xyz");
    });
  });

  describe("universal audit logging (local & Supabase)", () => {
    it("records and lists audit entries with nullable target_user_id in local mode", async () => {
      await recordAuditLog({
        adminEmail: "ops@peelpage.app",
        actionType: "update_pack",
        note: "updated pack price",
        payload: { pack_id: "p1", regular_price_fish: 80 },
      });
      await recordAuditLog({
        adminEmail: "ops@peelpage.app",
        actionType: "grant_fish",
        targetUserId: "00000000-0000-0000-0000-000000000001",
        note: "support refund",
        payload: { delta: 50 },
      });

      const all = await listAuditLogs();
      expect(all).toHaveLength(2);
      expect(all[0]?.action_type).toBe("grant_fish");
      expect(all[0]?.target_user_id).toBe("00000000-0000-0000-0000-000000000001");
      expect(all[1]?.action_type).toBe("update_pack");
      expect(all[1]?.target_user_id).toBeNull();

      const onlyPacks = await listAuditLogs({ actionType: "update_pack" });
      expect(onlyPacks).toHaveLength(1);
      expect(onlyPacks[0]?.payload?.pack_id).toBe("p1");
    });

    it("inserts and queries admin_audit_logs with null target_user_id in Supabase mode", async () => {
      process.env.SUPABASE_URL = "https://mock.supabase.co";
      process.env.SUPABASE_SERVICE_ROLE_KEY = "mock-key";

      let insertedBody: Record<string, unknown> | null = null;
      vi.stubGlobal(
        "fetch",
        vi.fn(async (input: string | URL | Request, init?: RequestInit) => {
          const url = typeof input === "string" ? input : input instanceof URL ? input.toString() : input.url;
          if (url.includes("/rest/v1/admin_audit_logs") && init?.method === "POST") {
            insertedBody = JSON.parse(String(init.body)) as Record<string, unknown>;
            return jsonResponse(null, 201);
          }
          if (url.includes("/rest/v1/admin_audit_logs?select=")) {
            return jsonResponse([
              {
                id: "aud-1",
                admin_email: "ops@peelpage.app",
                target_user_id: null,
                action_type: "upsert_template",
                payload: { note: "saved tpl", template_id: "tpl_1" },
                created_at: "2026-12-12T00:00:00.000Z",
              },
            ]);
          }
          throw new Error(`Unexpected URL: ${url}`);
        })
      );

      await recordAuditLog({
        adminEmail: "ops@peelpage.app",
        actionType: "upsert_template",
        note: "saved tpl",
        payload: { template_id: "tpl_1" },
      });
      expect(insertedBody).toMatchObject({
        admin_email: "ops@peelpage.app",
        target_user_id: null,
        action_type: "upsert_template",
      });

      const logs = await listAuditLogs({ actionType: "upsert_template", limit: 20 });
      expect(logs).toHaveLength(1);
      expect(logs[0]?.target_user_id).toBeNull();
      expect(logs[0]?.note).toBe("saved tpl");
    });
  });

  describe("moderation reports, Pro revocation, and user receipts/aliases", () => {
    it("surfaces store receipts and linked aliases on searchUser and revokes Pro with audit trail", async () => {
      const store = loadStore();
      store.users = [
        {
          id: "00000000-0000-0000-0000-000000000101",
          display_code: "PG-MOD01",
          revenuecat_app_user_id: "00000000-0000-0000-0000-000000000101",
          fish_balance: 120,
          is_pro: true,
          pro_source: "admin_grant",
          pro_expires_at: "2027-02-01T00:00:00.000Z",
          owned_pack_ids: [],
        },
      ];
      store.storeReceipts = {
        "00000000-0000-0000-0000-000000000101": [
          {
            receipt_key: "android:token_abc",
            platform: "android",
            product_id: "peelpage_pro_annual",
            status: "active",
            expires_at: "2027-02-01T00:00:00.000Z",
            created_at: "2026-12-20T00:00:00.000Z",
            updated_at: "2026-12-20T00:00:00.000Z",
          },
        ],
      };
      store.linkedAliases = {
        "00000000-0000-0000-0000-000000000101": [
          {
            alias_user_id: "00000000-0000-0000-0000-000000000999",
            linked_via: "google_link",
            created_at: "2026-12-20T00:00:00.000Z",
          },
        ],
      };
      saveStore(store);

      const found = await searchUser("PG-MOD01");
      expect(found).not.toBeNull();
      expect(found?.receipts).toHaveLength(1);
      expect(found?.receipts[0]?.product_id).toBe("peelpage_pro_annual");
      expect(found?.aliases).toHaveLength(1);
      expect(found?.aliases[0]?.linked_via).toBe("google_link");

      await revokePro("00000000-0000-0000-0000-000000000101", "误发回收", "ops@peelpage.app");
      const after = await searchUser("PG-MOD01");
      expect(after?.user.is_pro).toBe(false);
      expect(after?.user.pro_source).toBe("none");
      expect(after?.user.pro_expires_at).toBeNull();
      expect(after?.audit.some((a) => a.action_type === "revoke_pro")).toBe(true);
    });

    it("resolves user reports (with nickname reset) and ad reports with audit logs", async () => {
      const store = loadStore();
      store.userReports = [
        {
          id: "00000000-0000-0000-0000-000000000201",
          reporter_id: "00000000-0000-0000-0000-000000000101",
          reported_user_id: "00000000-0000-0000-0000-000000000102",
          reported_penguin_name: "BadName",
          reason: "inappropriate_name",
          status: "open",
          handled_by: null,
          handled_at: null,
          resolution_note: null,
          created_at: "2026-12-28T00:00:00.000Z",
        },
      ];
      store.adReports = [
        {
          id: "00000000-0000-0000-0000-000000000301",
          reporter_id: "00000000-0000-0000-0000-000000000101",
          platform: "android",
          network_name: "AdMob",
          placement_id: "b1h5r3u436g51t",
          ad_format: "interstitial",
          reason: "inappropriate_ad",
          details: "misleading install prompt",
          app_version: "2.2.3",
          status: "open",
          handled_by: null,
          handled_at: null,
          resolution_note: null,
          created_at: "2026-12-28T00:00:00.000Z",
        },
      ];
      saveStore(store);

      expect(await listUserReports("open")).toHaveLength(1);
      expect(await listAdReports("open")).toHaveLength(1);

      await handleUserReport({
        reportId: "00000000-0000-0000-0000-000000000201",
        status: "resolved",
        note: "核实违规并重置昵称",
        resetPenguinName: true,
        actorEmail: "ops@peelpage.app",
      });
      await handleAdReport({
        reportId: "00000000-0000-0000-0000-000000000301",
        status: "resolved",
        note: "已在 TopOn 后台屏蔽该广告主",
        actorEmail: "ops@peelpage.app",
      });

      expect(await listUserReports("open")).toHaveLength(0);
      const resolvedUsers = await listUserReports("resolved");
      expect(resolvedUsers).toHaveLength(1);
      expect(resolvedUsers[0]?.reported_penguin_name).toBe("Pip");

      expect(await listAdReports("open")).toHaveLength(0);
      const resolvedAds = await listAdReports("resolved");
      expect(resolvedAds).toHaveLength(1);
      expect(resolvedAds[0]?.resolution_note).toBe("已在 TopOn 后台屏蔽该广告主");
    });
  });
});
