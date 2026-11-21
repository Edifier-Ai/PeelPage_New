import fs from "fs";
import path from "path";
import type { EconomyRules, Pack, Store } from "./types";

const file = path.join(process.cwd(), "data", "store.json");
const catalogPath = path.join(process.cwd(), "..", "shared", "seed-catalog.json");

export const defaultRules: EconomyRules = {
  welcome_bonus_fish: 50,
  daily_first_journal_fish: 30,
  extra_journal_fish: 10,
  daily_journal_fish_cap: 60,
  streak_7_bonus_fish: 100,
  pro_fish_multiplier: 1.5,
};

function seedPacks(): Pack[] {
  const raw = JSON.parse(fs.readFileSync(catalogPath, "utf8")) as { packs: Pack[] };
  return raw.packs.map((pack) => ({
    ...pack,
    cover_image_url: pack.cover_image_url ?? "",
    available_from: pack.available_from ?? null,
    available_until: pack.available_until ?? null,
  }));
}

function seed(): Store {
  const now = new Date().toISOString();
  return {
    packs: seedPacks(),
    users: [
      {
        id: "b1000000-0000-4000-8000-000000000001",
        display_code: "PG-8492A1",
        revenuecat_app_user_id: "rc_demo_8492",
        fish_balance: 320,
        is_pro: false,
        pro_source: "none",
        pro_expires_at: null,
        owned_pack_ids: ["a1000000-0000-4000-8000-000000000001"],
      },
      {
        id: "b1000000-0000-4000-8000-000000000002",
        display_code: "PG-PRO001",
        revenuecat_app_user_id: "rc_demo_pro",
        fish_balance: 80,
        is_pro: true,
        pro_source: "lifetime",
        pro_expires_at: null,
        owned_pack_ids: [
          "a1000000-0000-4000-8000-000000000001",
          "a1000000-0000-4000-8000-000000000002",
        ],
      },
    ],
    ledger: [
      {
        id: "c1000000-0000-4000-8000-000000000001",
        user_id: "b1000000-0000-4000-8000-000000000001",
        delta: 50,
        balance_after: 50,
        reason_type: "welcome_gift",
        note: "初次见面",
        created_at: now,
      },
      {
        id: "c1000000-0000-4000-8000-000000000002",
        user_id: "b1000000-0000-4000-8000-000000000001",
        delta: 270,
        balance_after: 320,
        reason_type: "journal_reward",
        note: "此前写作",
        created_at: now,
      },
      {
        id: "c1000000-0000-4000-8000-000000000003",
        user_id: "b1000000-0000-4000-8000-000000000002",
        delta: 50,
        balance_after: 50,
        reason_type: "welcome_gift",
        note: "初次见面",
        created_at: now,
      },
      {
        id: "c1000000-0000-4000-8000-000000000004",
        user_id: "b1000000-0000-4000-8000-000000000002",
        delta: 30,
        balance_after: 80,
        reason_type: "journal_reward",
        note: "一篇",
        created_at: now,
      },
    ],
    audit: [],
    rules: defaultRules,
  };
}

export function loadStore(): Store {
  if (!fs.existsSync(file)) {
    const created = seed();
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify(created, null, 2));
    return created;
  }
  return JSON.parse(fs.readFileSync(file, "utf8")) as Store;
}

export function saveStore(store: Store) {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(store, null, 2));
}

export function usingRemote() {
  return Boolean(process.env.SUPABASE_URL && process.env.SUPABASE_SERVICE_ROLE_KEY);
}

export function adminEmail() {
  return process.env.ADMIN_EMAIL || "admin@peelpage.app";
}
