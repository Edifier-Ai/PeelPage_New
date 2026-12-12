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
});
