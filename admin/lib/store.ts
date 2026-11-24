import fs from "fs";
import path from "path";
import type {
  AchievementDef,
  AnalyticsEvent,
  Announcement,
  CuratedTemplate,
  EconomyRules,
  Pack,
  QuestDef,
  RewardRules,
  SeasonalEvent,
  ShopItem,
  Store,
} from "./types";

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

export const defaultRewardRules: RewardRules = {
  quest: { amount: 15, daily_cap: 45 },
  friend_greeting: { amount: 5, daily_cap: 15 },
  adventure_return: { amount: 20, daily_cap: 60 },
  mood_jar: { amount: 50, daily_cap: 50 },
  return_gift: { amount: 30, daily_cap: 30 },
};

export const defaultShopItems: ShopItem[] = [
  {
    id: "food_small_fish",
    kind: "food",
    title_i18n: { en: "Crispy Anchovy", zh: "香酥小鱼干" },
    description_i18n: { en: "A classic crunchy snack for Pip.", zh: "企鹅最爱的日常小零食。" },
    asset_key: "stk_food_anchovy",
    regular_price_fish: 15,
    pro_price_fish: 10,
    sale_price_fish: null,
    sale_until: null,
    is_pro_exclusive: false,
    is_available: true,
    stackable: true,
    max_owned: 99,
    sort_order: 10,
    metadata_json: JSON.stringify({ hunger: 25, affection: 10 }),
  },
  {
    id: "food_hot_cocoa",
    kind: "food",
    title_i18n: { en: "Warm Cocoa", zh: "热可可" },
    description_i18n: { en: "Cozy mug with tiny marshmallows.", zh: "带棉花糖的暖心热可可。" },
    asset_key: "stk_food_cocoa",
    regular_price_fish: 30,
    pro_price_fish: 20,
    sale_price_fish: null,
    sale_until: null,
    is_pro_exclusive: false,
    is_available: true,
    stackable: true,
    max_owned: 99,
    sort_order: 20,
    metadata_json: JSON.stringify({ hunger: 40, affection: 20 }),
  },
  {
    id: "consumable_streak_freeze",
    kind: "consumable",
    title_i18n: { en: "Ice Streak Freeze", zh: "冰块冻结卡" },
    description_i18n: { en: "Protects your streak for one missed day.", zh: "断签一天时自动保护你的连续记录。" },
    asset_key: "stk_item_freeze",
    regular_price_fish: 50,
    pro_price_fish: 40,
    sale_price_fish: null,
    sale_until: null,
    is_pro_exclusive: false,
    is_available: true,
    stackable: true,
    max_owned: 2,
    sort_order: 30,
    metadata_json: JSON.stringify({ effect: "streak_freeze" }),
  },
  {
    id: "outfit_head_beret",
    kind: "outfit",
    title_i18n: { en: "Lavender Beret", zh: "薰衣草贝雷帽" },
    description_i18n: { en: "A soft artist beret for cozy days.", zh: "画家风的柔软贝雷帽。" },
    asset_key: "stk_outfit_head_beret",
    regular_price_fish: 120,
    pro_price_fish: 80,
    sale_price_fish: null,
    sale_until: null,
    is_pro_exclusive: false,
    is_available: true,
    stackable: false,
    max_owned: 1,
    sort_order: 40,
    metadata_json: JSON.stringify({ slot: "head" }),
  },
  {
    id: "decor_rug_cloud",
    kind: "decor",
    title_i18n: { en: "Fluffy Cloud Rug", zh: "云朵地毯" },
    description_i18n: { en: "Warm plush rug for the igloo floor.", zh: "放在冰屋地板上的软绵绵地毯。" },
    asset_key: "stk_decor_rug_cloud",
    regular_price_fish: 180,
    pro_price_fish: 120,
    sale_price_fish: null,
    sale_until: null,
    is_pro_exclusive: false,
    is_available: true,
    stackable: false,
    max_owned: 1,
    sort_order: 50,
    metadata_json: JSON.stringify({ slot: "rug" }),
  },
  {
    id: "gacha_antarctic_box",
    kind: "gacha",
    title_i18n: { en: "Antarctic Mystery Box", zh: "南极盲盒扭蛋" },
    description_i18n: { en: "Pull a random rare sticker or decor!", zh: "随机抽出限定贴纸或小屋家具。" },
    asset_key: "stk_item_gacha",
    regular_price_fish: 60,
    pro_price_fish: 45,
    sale_price_fish: null,
    sale_until: null,
    is_pro_exclusive: false,
    is_available: true,
    stackable: true,
    max_owned: null,
    sort_order: 60,
    metadata_json: JSON.stringify({ duplicate_refund: 15 }),
  },
];

export const defaultQuests: QuestDef[] = [
  {
    id: "q_write_today",
    title_i18n: { en: "Write today's page", zh: "写下今天的一页" },
    description_i18n: { en: "Save a journal entry or quick check-in", zh: "保存一篇手账或快速心情打卡" },
    trigger_type: "journal_save",
    target_count: 1,
    reward_fish: 15,
    is_active: true,
  },
  {
    id: "q_place_sticker",
    title_i18n: { en: "Peel & place a sticker", zh: "贴上一枚贴纸" },
    description_i18n: { en: "Decorate any page with a sticker", zh: "在手账页上贴一枚贴纸" },
    trigger_type: "sticker_place",
    target_count: 1,
    reward_fish: 10,
    is_active: true,
  },
  {
    id: "q_care_penguin",
    title_i18n: { en: "Care for your penguin", zh: "照顾小企鹅" },
    description_i18n: { en: "Pet or feed your penguin today", zh: "今天摸摸或喂食一次小企鹅" },
    trigger_type: "penguin_care",
    target_count: 1,
    reward_fish: 10,
    is_active: true,
  },
];

export const defaultAchievements: AchievementDef[] = [
  {
    id: "ach_entries_10",
    title_i18n: { en: "First Ten Pages", zh: "最初的十页" },
    description_i18n: { en: "Write 10 journal entries", zh: "累计写下 10 篇手账" },
    badge_asset_key: "stk_ach_entries_10",
    threshold: 10,
    reward_fish: 40,
    is_active: true,
  },
  {
    id: "ach_entries_50",
    title_i18n: { en: "Cozy Chronicler", zh: "温暖记录者" },
    description_i18n: { en: "Write 50 journal entries", zh: "累计写下 50 篇手账" },
    badge_asset_key: "stk_ach_entries_50",
    threshold: 50,
    reward_fish: 120,
    is_active: true,
  },
  {
    id: "ach_moods_5",
    title_i18n: { en: "Mood Explorer", zh: "情绪收集家" },
    description_i18n: { en: "Collect 5 distinct mood stickers", zh: "收集 5 种不同的心情贴纸" },
    badge_asset_key: "stk_ach_moods_5",
    threshold: 5,
    reward_fish: 30,
    is_active: true,
  },
];

export const defaultEvents: SeasonalEvent[] = [
  {
    id: "evt_aurora_lantern_s1",
    slug: "aurora-lantern",
    title_i18n: { en: "Aurora Lantern Festival", zh: "极光灯笼节", ja: "オーロラランタン祭" },
    description_i18n: {
      en: "Journal daily during the 14-day festival to earn lantern points and cozy cottage rewards.",
      zh: "在14天极光节期间写手账攒积分，解锁免费与 Pro 专属小屋好礼。",
    },
    available_from: new Date(Date.now() - 86400_000 * 3).toISOString(),
    available_until: new Date(Date.now() + 86400_000 * 11).toISOString(),
    tiers: [
      { index: 0, points_required: 30, free_fish: 20, pro_fish: 30 },
      { index: 1, points_required: 80, free_item_id: "food_hot_cocoa", pro_item_id: "decor_rug_cloud" },
    ],
    badge_asset_key: "stk_ui_event_lantern",
    is_active: true,
  },
];

export const defaultAnnouncements: Announcement[] = [
  {
    id: "d1000000-0000-4000-8000-000000000001",
    kind: "penguin_letter",
    title_i18n: { en: "A letter from Pip", zh: "来自小企鹅的问候信" },
    body_i18n: {
      en: "I tidied up the igloo and saved some crunchy fish for you!",
      zh: "我把冰屋收拾得暖呼呼的，还给你留了一点小鱼干！",
    },
    gift_fish: 30,
    gift_item_id: null,
    min_app_version: null,
    starts_at: new Date().toISOString(),
    ends_at: null,
    is_active: true,
  },
];

export const defaultTemplates: CuratedTemplate[] = [
  {
    id: "tpl_three_gratitudes",
    category: "mindfulness",
    title_i18n: { en: "Three Little Joys", zh: "三件感恩小事" },
    description_i18n: { en: "Gentle daily reflection with three small wins.", zh: "用三件微小的好事收尾今天。" },
    preview_asset_key: "stk_tpl_gratitude",
    prompt_i18n: { en: "1. \n2. \n3. ", zh: "今天值得开心的小事：\n1. \n2. \n3. " },
    canvas_json: { stickers: [] },
    is_pro_only: false,
    is_active: true,
    sort_order: 10,
  },
  {
    id: "tpl_cafe_note",
    category: "lifestyle",
    title_i18n: { en: "Cozy Cafe Log", zh: "咖啡馆探店" },
    description_i18n: { en: "Capture the drink, music, and mood.", zh: "记录今天喝到的饮品与角落氛围。" },
    preview_asset_key: "stk_tpl_cafe",
    prompt_i18n: { en: "Cafe:\nOrdered:\nFavorite moment:", zh: "店名：\n点了什么：\n最喜欢的一刻：" },
    canvas_json: { stickers: [] },
    is_pro_only: true,
    is_active: true,
    sort_order: 20,
  },
];

function seedAnalyticsEvents(now: string): AnalyticsEvent[] {
  return [
    {
      id: "e1000000-0000-4000-8000-000000000001",
      user_id: "b1000000-0000-4000-8000-000000000001",
      event_name: "editor_open",
      properties: { source: "today_card" },
      app_version: "1.1.0",
      platform: "ios",
      created_at: now,
    },
    {
      id: "e1000000-0000-4000-8000-000000000002",
      user_id: "b1000000-0000-4000-8000-000000000001",
      event_name: "penguin_feed",
      properties: { item_id: "food_small_fish" },
      app_version: "1.1.0",
      platform: "ios",
      created_at: now,
    },
    {
      id: "e1000000-0000-4000-8000-000000000003",
      user_id: "b1000000-0000-4000-8000-000000000002",
      event_name: "jar_open",
      properties: { month: "2026-11" },
      app_version: "1.1.0",
      platform: "ios",
      created_at: now,
    },
  ];
}

function seedPacks(): Pack[] {
  const raw = JSON.parse(fs.readFileSync(catalogPath, "utf8")) as { packs: Pack[] };
  return raw.packs.map((pack) => ({
    ...pack,
    cover_image_url: pack.cover_image_url ?? "",
    available_from: pack.available_from ?? null,
    available_until: pack.available_until ?? null,
    author_name: pack.author_name ?? "PeelPage Studio",
    author_url: pack.author_url ?? "",
  }));
}

function seed(): Store {
  const now = new Date().toISOString();
  return {
    packs: seedPacks(),
    shopItems: defaultShopItems,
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
    rewardRules: defaultRewardRules,
    quests: defaultQuests,
    achievements: defaultAchievements,
    events: defaultEvents,
    announcements: defaultAnnouncements,
    templates: defaultTemplates,
    analyticsEvents: seedAnalyticsEvents(now),
  };
}

export function loadStore(): Store {
  if (!fs.existsSync(file)) {
    const created = seed();
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, JSON.stringify(created, null, 2));
    return created;
  }
  const parsed = JSON.parse(fs.readFileSync(file, "utf8")) as Partial<Store>;
  const fallback = seed();
  return {
    packs: (parsed.packs ?? fallback.packs).map((p) => ({
      ...p,
      author_name: p.author_name ?? "",
      author_url: p.author_url ?? "",
    })),
    shopItems: parsed.shopItems ?? fallback.shopItems,
    users: parsed.users ?? fallback.users,
    ledger: parsed.ledger ?? fallback.ledger,
    audit: parsed.audit ?? fallback.audit,
    rules: parsed.rules ?? fallback.rules,
    rewardRules: parsed.rewardRules ?? fallback.rewardRules,
    quests: parsed.quests ?? fallback.quests,
    achievements: parsed.achievements ?? fallback.achievements,
    events: parsed.events ?? fallback.events,
    announcements: parsed.announcements ?? fallback.announcements,
    templates: parsed.templates ?? fallback.templates,
    analyticsEvents: parsed.analyticsEvents ?? fallback.analyticsEvents,
  };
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
