import fs from "fs";
import os from "os";
import path from "path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  getDataDir,
  getSharedSeedDir,
  getStoreFilePath,
  loadStore,
  saveStore,
  usingRemote,
} from "@/lib/store";
import { AdminError } from "@/lib/types";

const ORIGINAL_ENV = { ...process.env };

describe("local store hardening", () => {
  let tmpDir: string;

  beforeEach(() => {
    process.env = { ...ORIGINAL_ENV };
    tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "peelpage-store-test-"));
    process.env.ADMIN_DATA_DIR = tmpDir;
    delete process.env.SUPABASE_URL;
    delete process.env.SUPABASE_SERVICE_ROLE_KEY;
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    process.env = { ...ORIGINAL_ENV };
    fs.rmSync(tmpDir, { recursive: true, force: true });
    vi.restoreAllMocks();
  });

  it("loads canonical seed data from ../shared/seed/ and honors ADMIN_DATA_DIR", () => {
    const seedDir = getSharedSeedDir();
    expect(seedDir.endsWith(path.join("shared", "seed"))).toBe(true);
    expect(fs.existsSync(path.join(seedDir, "seed-catalog.json"))).toBe(true);
    expect(fs.existsSync(path.join(seedDir, "seed-items-penguin.json"))).toBe(true);
    expect(getDataDir()).toBe(path.resolve(tmpDir));

    const store = loadStore();
    expect(store.packs.length).toBeGreaterThan(0);
    expect(store.shopItems.length).toBeGreaterThan(0);
    expect(store.quests.length).toBe(5);
  });

  it("recovers safely without crashing when store.json contains corrupt JSON", () => {
    const errorSpy = vi.spyOn(console, "error").mockImplementation(() => {});
    const storeFile = getStoreFilePath();
    fs.mkdirSync(path.dirname(storeFile), { recursive: true });
    fs.writeFileSync(storeFile, "{corrupt json!!!", "utf8");

    const store = loadStore();
    expect(store.packs.length).toBeGreaterThan(0);
    expect(store.shopItems.length).toBeGreaterThan(0);
    expect(store.audit).toEqual([]);
    expect(errorSpy).toHaveBeenCalledTimes(1);
  });

  it("writes store.json atomically via same-directory temp file and leaves zero temp artifacts", () => {
    const renameSpy = vi.spyOn(fs, "renameSync");
    const store = loadStore();
    store.audit.push({
      id: "audit-1",
      admin_email: "admin@peelpage.app",
      target_user_id: null,
      action_type: "update_economy_rules",
      note: "atomic save test",
      created_at: new Date().toISOString(),
    });

    saveStore(store);

    expect(renameSpy).toHaveBeenCalledTimes(1);
    const [tmpPath, destPath] = renameSpy.mock.calls[0];
    expect(path.dirname(String(tmpPath))).toBe(path.dirname(String(destPath)));
    expect(String(tmpPath)).toContain(".tmp");
    expect(String(destPath)).toBe(getStoreFilePath());

    const filesInDir = fs.readdirSync(tmpDir);
    expect(filesInDir).toEqual(["store.json"]);

    const reloaded = loadStore();
    expect(reloaded.audit).toHaveLength(1);
    expect(reloaded.audit[0]?.target_user_id).toBeNull();
  });

  it("cleans up temp file if atomic rename fails", () => {
    const store = loadStore();
    vi.spyOn(fs, "renameSync").mockImplementation(() => {
      throw new Error("simulated rename failure");
    });

    expect(() => saveStore(store)).toThrow("simulated rename failure");
    const leftovers = fs.readdirSync(tmpDir).filter((name) => name.endsWith(".tmp"));
    expect(leftovers).toEqual([]);
  });

  it("blocks local store in production unless ADMIN_ALLOW_LOCAL_STORE is explicitly opted in", () => {
    vi.stubEnv("NODE_ENV", "production");
    delete process.env.ADMIN_ALLOW_LOCAL_STORE;
    expect(() => usingRemote()).toThrow(AdminError);

    process.env.ADMIN_ALLOW_LOCAL_STORE = "1";
    expect(usingRemote()).toBe(false);
  });

  it("recovers cleanly from valid JSON containing malformed inner fields", () => {
    const storeFile = getStoreFilePath();
    fs.mkdirSync(path.dirname(storeFile), { recursive: true });

    const cases: Array<{ name: string; payload: string; assert: () => void }> = [
      {
        name: "packs with null entry",
        payload: JSON.stringify({ packs: [null, 42, { id: "" }] }),
        assert: () => {
          const s = loadStore();
          expect(s.packs).toEqual([]);
        },
      },
      {
        name: "audit with null entry",
        payload: JSON.stringify({ audit: [null, "bad"] }),
        assert: () => {
          const s = loadStore();
          expect(s.audit).toEqual([]);
        },
      },
      {
        name: "achievements with empty object",
        payload: JSON.stringify({ achievements: [{}] }),
        assert: () => {
          const s = loadStore();
          expect(s.achievements).toEqual([]);
        },
      },
      {
        name: "rules as array",
        payload: JSON.stringify({ rules: [] }),
        assert: () => {
          const s = loadStore();
          expect(Array.isArray(s.rules)).toBe(false);
          expect(s.rules.welcome_bonus_fish).toBe(50);
          expect(s.rules.pro_fish_multiplier).toBe(1.25);
          expect(s.rules.pro_daily_journal_fish_cap).toBe(75);
        },
      },
      {
        name: "partial rules object merges defaults",
        payload: JSON.stringify({ rules: { welcome_bonus_fish: 99, extra_journal_fish: "bad" } }),
        assert: () => {
          const s = loadStore();
          expect(s.rules.welcome_bonus_fish).toBe(99);
          expect(s.rules.extra_journal_fish).toBe(10);
          expect(s.rules.pro_fish_multiplier).toBe(1.25);
          expect(s.rules.pro_daily_journal_fish_cap).toBe(75);
          expect(s.rules.daily_journal_fish_cap).toBe(60);
        },
      },
      {
        name: "rewardRules as array and malformed entries",
        payload: JSON.stringify({ rewardRules: ["bad"] }),
        assert: () => {
          const s = loadStore();
          expect(Object.hasOwn(s.rewardRules, "0")).toBe(false);
          expect(s.rewardRules.quest).toEqual({ amount: 15, daily_cap: 35 });
        },
      },
      {
        name: "rewardRules with invalid entry and valid custom entry",
        payload: JSON.stringify({
          rewardRules: {
            quest: { amount: "bad", daily_cap: 10 },
            custom_bonus: { amount: 25, daily_cap: 75 },
          },
        }),
        assert: () => {
          const s = loadStore();
          expect(s.rewardRules.quest).toEqual({ amount: 15, daily_cap: 35 });
          expect(s.rewardRules.custom_bonus).toEqual({ amount: 25, daily_cap: 75 });
        },
      },
    ];

    for (const tc of cases) {
      fs.writeFileSync(storeFile, tc.payload, "utf8");
      expect(() => tc.assert(), tc.name).not.toThrow();
    }
  });
});
