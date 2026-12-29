import crypto from "crypto";
import fs from "fs";
import path from "path";
import {
  DEFAULT_MONITOR_CONFIG,
  type AlertEventRow,
  type AlertStateRow,
  type BillingSnapshot,
  type MonitorConfig,
} from "./monitor-types";
import {
  AdminError,
  type AchievementDef,
  type AchievementMetric,
  type AdReportRow,
  type AnalyticsEvent,
  type Announcement,
  type AuditRow,
  type ClientOpsConfig,
  type CuratedTemplate,
  type EconomyRules,
  type LedgerRow,
  type LinkedAliasRow,
  type Pack,
  type PaywallConfig,
  type Profile,
  type QuestDef,
  type RewardRules,
  type SeasonalEvent,
  type ShopItem,
  type Store,
  type StoreReceiptRow,
  type UserOwnedItem,
  type UserReportRow,
} from "./types";

export function getDataDir(): string {
  const override = (process.env.ADMIN_DATA_DIR || "").trim();
  return override ? path.resolve(override) : path.join(process.cwd(), "data");
}

export function getStoreFilePath(): string {
  return path.join(getDataDir(), "store.json");
}

export function getUploadsDir(): string {
  return path.join(getDataDir(), "uploads");
}

export function getSharedSeedDir(): string {
  return path.join(process.cwd(), "..", "shared", "seed");
}

function readJsonFileSafe<T>(filePath: string, label: string): T | null {
  if (!fs.existsSync(filePath)) return null;
  try {
    const raw = fs.readFileSync(filePath, "utf8");
    return JSON.parse(raw) as T;
  } catch (error) {
    console.error(`[peelpage-admin] Failed to parse ${label} (${filePath}):`, error);
    return null;
  }
}

export const defaultRules: EconomyRules = {
  welcome_bonus_fish: 50,
  daily_first_journal_fish: 30,
  extra_journal_fish: 10,
  daily_journal_fish_cap: 60,
  pro_daily_journal_fish_cap: 75,
  quick_checkin_fish: 10,
  streak_7_bonus_fish: 100,
  pro_fish_multiplier: 1.25,
};

export const defaultPaywallConfig: PaywallConfig = {
  default_trial_days: 7,
  highlight_plan: "annual",
  show_weekly_option: false,
  show_lifetime_option: true,
  winback_cooldown_days: 30,
  annual_display: "$29.99",
  annual_winback_display: "$19.99",
  monthly_display: "$6.99",
  weekly_display: "$3.99",
  lifetime_display: "$99.99",
  starter_pack_display: "$1.99",
};

export const defaultPlatformAdOpsConfig = {
  ads_enabled: true,
  splash_ads_enabled: true,
  interstitial_ads_enabled: true,
  rewarded_ads_enabled: true,
  intro_ad_free_sessions: 3,
  hot_start_splash_cooldown_seconds: 60,
  interstitial_cooldown_seconds: 60,
  interstitial_daily_cap: 12,
};

export const defaultClientOpsConfig: ClientOpsConfig = {
  ...defaultPlatformAdOpsConfig,
  android: { ...defaultPlatformAdOpsConfig },
  ios: { ...defaultPlatformAdOpsConfig },
  min_supported_android_version_code: 1,
  min_supported_ios_build: 1,
  maintenance_mode: false,
  maintenance_message_i18n: {
    en: "PeelPage is undergoing brief maintenance. Your local journal remains safely available on this device.",
    ja: "PeelPageは現在メンテナンス中です。端末内の日記はそのままご利用いただけます。",
    ko: "PeelPage가 잠시 점검 중입니다. 기기에 저장된 일기는 안전하게 보관되어 있습니다.",
    de: "PeelPage wird kurz gewartet. Dein lokales Tagebuch bleibt sicher auf diesem Gerät verfügbar.",
    fr: "PeelPage est en courte maintenance. Votre journal local reste disponible sur cet appareil.",
    es: "PeelPage está en breve mantenimiento. Tu diario local sigue disponible de forma segura en este dispositivo.",
    zh: "PeelPage 正在进行短暂维护，本机手账内容不受影响。",
  },
};

export const defaultRewardRules: RewardRules = {
  quest: { amount: 15, daily_cap: 35 },
  achievement: { amount: 50, daily_cap: 500 },
  friend_greeting: { amount: 5, daily_cap: 15 },
  adventure_return: { amount: 30, daily_cap: 90 },
  seasonal_event: { amount: 80, daily_cap: 200 },
  gacha_refund: { amount: 20, daily_cap: 120 },
  mood_jar: { amount: 50, daily_cap: 50 },
  return_gift: { amount: 30, daily_cap: 30 },
  penguin_energized_bonus: { amount: 10, daily_cap: 10 },
  ad_fish_topup: { amount: 15, daily_cap: 15 },
  penguin_level_gift: { amount: 15, daily_cap: 300 },
  penguin_level_gift_double: { amount: 30, daily_cap: 300 },
};

export function inferAchievementMetric(id: string, explicit?: string): AchievementMetric {
  if (
    explicit === "total_entries" ||
    explicit === "unique_moods" ||
    explicit === "streak_days" ||
    explicit === "midnight_entry" ||
    explicit === "owned_collection"
  ) {
    return explicit;
  }
  const lower = id.toLowerCase();
  if (lower.includes("mood")) return "unique_moods";
  if (lower.includes("streak")) return "streak_days";
  if (lower.includes("night") || lower.includes("midnight")) return "midnight_entry";
  if (lower.includes("collect")) return "owned_collection";
  return "total_entries";
}

export const defaultQuests: QuestDef[] = [
  {
    id: "write_journal",
    title_i18n: {
      en: "Write a journal entry today",
      ja: "きょう1ページ書く",
      ko: "오늘 일기 1편 쓰기",
      de: "Heute einen Eintrag schreiben",
      fr: "Écrire une page aujourd'hui",
      es: "Escribir una entrada hoy",
      zh: "今天写 1 篇日记",
    },
    description_i18n: {
      en: "Save any journal entry or quick mood check-in today.",
      ja: "きょうの日記または10秒気分チェックを保存しよう。",
      ko: "오늘 일기나 빠른 기분 기록을 저장하세요.",
      de: "Speichere heute einen Eintrag oder Stimmungs-Check-in.",
      fr: "Enregistre une page ou une humeur rapide aujourd'hui.",
      es: "Guarda una entrada o estado rápido hoy.",
      zh: "今天保存任意一篇手账或 10 秒快速打卡。",
    },
    trigger_type: "write_journal",
    target_count: 1,
    reward_fish: 15,
    is_active: true,
  },
  {
    id: "place_sticker",
    title_i18n: {
      en: "Decorate a page with a sticker",
      ja: "ページにステッカーを貼る",
      ko: "페이지에 스티커 붙이기",
      de: "Seite mit Sticker verzieren",
      fr: "Ajouter un sticker sur une page",
      es: "Decorar con una pegatina",
      zh: "在手账页贴 1 张贴纸",
    },
    description_i18n: {
      en: "Peel and place at least one sticker on today's page.",
      ja: "きょうのページにステッカーを1枚以上貼ろう。",
      ko: "오늘 페이지에 스티커를 1장 이상 붙여보세요.",
      de: "Klebe mindestens einen Sticker auf die heutige Seite.",
      fr: "Ajoute au moins un sticker sur la page du jour.",
      es: "Coloca al menos una pegatina en la página de hoy.",
      zh: "在今天的手账页上贴至少 1 张贴纸。",
    },
    trigger_type: "place_sticker",
    target_count: 1,
    reward_fish: 10,
    is_active: true,
  },
  {
    id: "care_penguin",
    title_i18n: {
      en: "Feed or pet your penguin",
      ja: "ペンギンにごはん・なでなで",
      ko: "펭귄 돌봐주기",
      de: "Pinguin füttern oder streicheln",
      fr: "Nourrir ou caresser le pingouin",
      es: "Alimentar o acariciar al pingüino",
      zh: "喂食或摸摸小企鹅",
    },
    description_i18n: {
      en: "Visit the cottage to pet or feed your penguin today.",
      ja: "小屋でペンギンをなでるかおやつをあげよう。",
      ko: "오두막에서 펭귄을 쓰다듬거나 간식을 주세요.",
      de: "Streichle oder füttere deinen Pinguin heute im Iglu.",
      fr: "Caresse ou nourris ton pingouin au chalet aujourd'hui.",
      es: "Acaricia o alimenta a tu pingüino hoy en la cabaña.",
      zh: "今天去小屋摸摸或投喂一次小企鹅。",
    },
    trigger_type: "care_penguin",
    target_count: 1,
    reward_fish: 10,
    is_active: true,
  },
  {
    id: "mood_checkin",
    title_i18n: {
      en: "Log today's mood",
      ja: "きょうの気分を記録する",
      ko: "오늘의 기분 기록하기",
      de: "Heutige Stimmung festhalten",
      fr: "Noter ton humeur du jour",
      es: "Registrar tu estado de ánimo",
      zh: "记录今天的心情",
    },
    description_i18n: {
      en: "Drop a mood sticker into your jar for today.",
      ja: "きょうの気分ステッカーを瓶に入れよう。",
      ko: "오늘의 기분 스티커를 유리병에 담아보세요.",
      de: "Lege heute einen Stimmungssticker ins Glas.",
      fr: "Glisse une humeur du jour dans ton bocal.",
      es: "Guarda tu estado de ánimo de hoy en el frasco.",
      zh: "记录今天的心情贴纸并投进心情罐。",
    },
    trigger_type: "mood_checkin",
    target_count: 1,
    reward_fish: 10,
    is_active: true,
  },
  {
    id: "extra_journal",
    title_i18n: {
      en: "Write a second note today",
      ja: "きょう2つ目のメモを書く",
      ko: "오늘 두 번째 기록 남기기",
      de: "Zweite Notiz heute schreiben",
      fr: "Écrire une deuxième note",
      es: "Escribir una segunda nota",
      zh: "今天再写 1 篇记录",
    },
    description_i18n: {
      en: "Save 2 journal entries on the same day.",
      ja: "同じ日に2つの日記を保存しよう。",
      ko: "오늘 하루 동안 기록 2개를 저장하세요.",
      de: "Speichere heute 2 Einträge.",
      fr: "Enregistre 2 notes aujourd'hui.",
      es: "Guarda 2 entradas hoy.",
      zh: "同一天内保存 2 篇手账记录。",
    },
    trigger_type: "extra_journal",
    target_count: 2,
    reward_fish: 10,
    is_active: true,
  },
];

export const defaultAchievements: AchievementDef[] = [
  {
    id: "first_page",
    metric: "total_entries",
    title_i18n: {
      en: "First Page",
      ja: "はじめの一歩",
      ko: "첫 페이지",
      de: "Erste Seite",
      fr: "Première page",
      es: "Primera página",
      zh: "第一页",
    },
    description_i18n: {
      en: "Write your very first journal entry.",
      ja: "はじめての日記を書こう。",
      ko: "첫 번째 일기를 작성하세요.",
      de: "Schreibe deinen ersten Eintrag.",
      fr: "Écris ta toute première page.",
      es: "Escribe tu primera entrada.",
      zh: "写下你的第一篇手账。",
    },
    badge_asset_key: "stk_ach_first_page",
    threshold: 1,
    reward_fish: 20,
    is_active: true,
  },
  {
    id: "ten_pages",
    metric: "total_entries",
    title_i18n: {
      en: "Cozy Habit",
      ja: "10ページの思い出",
      ko: "10편의 기록",
      de: "10 Seiten",
      fr: "10 pages",
      es: "10 páginas",
      zh: "十页日记",
    },
    description_i18n: {
      en: "Save 10 journal entries.",
      ja: "日記を10件保存しよう。",
      ko: "일기 10편을 저장하세요.",
      de: "Speichere 10 Einträge.",
      fr: "Enregistre 10 pages.",
      es: "Guarda 10 entradas.",
      zh: "累计保存 10 篇手账。",
    },
    badge_asset_key: "stk_ach_ten_pages",
    threshold: 10,
    reward_fish: 50,
    is_active: true,
  },
  {
    id: "fifty_pages",
    metric: "total_entries",
    title_i18n: {
      en: "Paper Keeper",
      ja: "50ページの物語",
      ko: "50편의 이야기",
      de: "50 Seiten",
      fr: "50 pages",
      es: "50 páginas",
      zh: "五十页故事",
    },
    description_i18n: {
      en: "Save 50 journal entries.",
      ja: "日記を50件保存しよう。",
      ko: "일기 50편을 저장하세요.",
      de: "Speichere 50 Einträge.",
      fr: "Enregistre 50 pages.",
      es: "Guarda 50 entradas.",
      zh: "累计保存 50 篇手账。",
    },
    badge_asset_key: "stk_ach_fifty_pages",
    threshold: 50,
    reward_fish: 150,
    is_active: true,
  },
  {
    id: "hundred_pages",
    metric: "total_entries",
    title_i18n: {
      en: "Penguin Chronicler",
      ja: "100ページの旅",
      ko: "100편의 여정",
      de: "100 Seiten",
      fr: "100 pages",
      es: "100 páginas",
      zh: "百页手账家",
    },
    description_i18n: {
      en: "Save 100 journal entries.",
      ja: "日記を100件保存しよう。",
      ko: "일기 100편을 저장하세요.",
      de: "Speichere 100 Einträge.",
      fr: "Enregistre 100 pages.",
      es: "Guarda 100 entradas.",
      zh: "累计保存 100 篇手账。",
    },
    badge_asset_key: "stk_ach_hundred_pages",
    threshold: 100,
    reward_fish: 300,
    is_active: true,
  },
  {
    id: "five_moods",
    metric: "unique_moods",
    title_i18n: {
      en: "Mood Collector",
      ja: "5つの気分",
      ko: "5가지 기분",
      de: "5 Stimmungen",
      fr: "5 humeurs",
      es: "5 emociones",
      zh: "五彩心情",
    },
    description_i18n: {
      en: "Use 5 different mood stickers.",
      ja: "5種類の気分ステッカーを使おう。",
      ko: "5가지 다른 기분 스티커를 사용하세요.",
      de: "Nutze 5 verschiedene Stimmungen.",
      fr: "Utilise 5 humeurs différentes.",
      es: "Usa 5 estados distintos.",
      zh: "收集并使用 5 种不同心情贴纸。",
    },
    badge_asset_key: "stk_ach_five_moods",
    threshold: 5,
    reward_fish: 30,
    is_active: true,
  },
  {
    id: "streak_7",
    metric: "streak_days",
    title_i18n: {
      en: "7-Day Flame",
      ja: "7日連続",
      ko: "7일 연속",
      de: "7-Tage-Serie",
      fr: "Série de 7 jours",
      es: "Racha de 7 días",
      zh: "七日连胜",
    },
    description_i18n: {
      en: "Keep a 7-day writing streak.",
      ja: "7日連続で日記を続けよう。",
      ko: "7일 연속 일기를 이어가세요.",
      de: "Halte eine 7-Tage-Serie.",
      fr: "Tiens une série de 7 jours.",
      es: "Mantén 7 días seguidos.",
      zh: "达成连续 7 天写作连胜。",
    },
    badge_asset_key: "stk_ach_streak_7",
    threshold: 7,
    reward_fish: 50,
    is_active: true,
  },
  {
    id: "streak_30",
    metric: "streak_days",
    title_i18n: {
      en: "Winter Legend",
      ja: "30日連続",
      ko: "30일 연속",
      de: "30-Tage-Serie",
      fr: "Série de 30 jours",
      es: "Racha de 30 días",
      zh: "三十日传奇",
    },
    description_i18n: {
      en: "Keep a 30-day writing streak.",
      ja: "30日連続で日記を続けよう。",
      ko: "30일 연속 일기를 이어가세요.",
      de: "Halte eine 30-Tage-Serie.",
      fr: "Tiens une série de 30 jours.",
      es: "Mantén 30 días seguidos.",
      zh: "达成连续 30 天写作连胜。",
    },
    badge_asset_key: "stk_ach_streak_30",
    threshold: 30,
    reward_fish: 150,
    is_active: true,
  },
  {
    id: "night_owl",
    metric: "midnight_entry",
    title_i18n: {
      en: "Night Owl Penguin",
      ja: "夜ふかしペンギン",
      ko: "올빼미 펭귄",
      de: "Nachteule",
      fr: "Oiseau de nuit",
      es: "Búho nocturno",
      zh: "夜猫子企鹅",
    },
    description_i18n: {
      en: "Write a page after midnight.",
      ja: "深夜0時〜5時に日記を書こう。",
      ko: "자정 이후에 일기를 작성하세요.",
      de: "Schreibe nach Mitternacht.",
      fr: "Écris après minuit.",
      es: "Escribe después de medianoche.",
      zh: "在午夜 0 点至 5 点之间写一次手账。",
    },
    badge_asset_key: "stk_ach_night_owl",
    threshold: 1,
    reward_fish: 25,
    is_active: true,
  },
  {
    id: "collector",
    metric: "owned_collection",
    title_i18n: {
      en: "Cottage Collector",
      ja: "コレクター",
      ko: "수집가",
      de: "Sammler",
      fr: "Collectionneur",
      es: "Coleccionista",
      zh: "小屋收藏家",
    },
    description_i18n: {
      en: "Own 5 packs or shop items.",
      ja: "パックやアイテムを5つ集めよう。",
      ko: "팩이나 아이템을 5개 모으세요.",
      de: "Besitze 5 Pakete oder Items.",
      fr: "Possède 5 packs ou objets.",
      es: "Ten 5 paquetes u objetos.",
      zh: "拥有 5 件商店物品或贴纸包。",
    },
    badge_asset_key: "stk_ach_collector",
    threshold: 5,
    reward_fish: 40,
    is_active: true,
  },
];

function loadBundledShopItems(): ShopItem[] {
  const files = [
    "seed-items-penguin.json",
    "seed-items-progress.json",
    "seed-items-world.json",
  ];
  const seedDir = getSharedSeedDir();
  const byId = new Map<string, ShopItem>();
  for (const name of files) {
    const fullPath = path.join(seedDir, name);
    const parsed = readJsonFileSafe<{
      items?: Array<Partial<ShopItem> & { id: string; kind: ShopItem["kind"] }>;
    }>(fullPath, `seed file ${name}`);
    if (!parsed || !Array.isArray(parsed.items)) continue;
    for (const raw of parsed.items) {
      if (!raw || typeof raw.id !== "string" || !raw.id.trim()) continue;
      byId.set(raw.id, {
        id: raw.id,
        kind: raw.kind,
        title_i18n: raw.title_i18n ?? {},
        description_i18n: raw.description_i18n ?? {},
        asset_key: raw.asset_key ?? "",
        regular_price_fish: raw.regular_price_fish ?? 0,
        pro_price_fish: raw.pro_price_fish ?? 0,
        sale_price_fish: raw.sale_price_fish ?? null,
        sale_until: raw.sale_until ?? null,
        is_pro_exclusive: raw.is_pro_exclusive ?? false,
        is_available: raw.is_available ?? true,
        stackable: raw.stackable ?? false,
        max_owned: raw.max_owned ?? null,
        sort_order: raw.sort_order ?? 100,
        metadata_json: raw.metadata_json ?? "{}",
      });
    }
  }
  return Array.from(byId.values()).sort((a, b) => a.sort_order - b.sort_order);
}

function seedPacks(): Pack[] {
  const catalogPath = path.join(getSharedSeedDir(), "seed-catalog.json");
  const raw = readJsonFileSafe<{ packs?: Pack[] }>(catalogPath, "seed-catalog.json");
  if (!raw || !Array.isArray(raw.packs)) return [];
  return raw.packs.map((pack) => ({
    ...pack,
    cover_image_url: pack.cover_image_url ?? "",
    sale_price_fish: pack.sale_price_fish ?? null,
    sale_until: pack.sale_until ?? null,
    asset_version: pack.asset_version ?? 1,
    available_from: pack.available_from ?? null,
    available_until: pack.available_until ?? null,
    author_name: pack.author_name ?? "PeelPage Studio",
    author_url: pack.author_url ?? "",
  }));
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isFiniteNumber(value: unknown): value is number {
  return typeof value === "number" && Number.isFinite(value);
}

function sanitizeEconomyRules(raw: unknown, fallback: EconomyRules): EconomyRules {
  if (!isPlainObject(raw)) return { ...fallback };
  return {
    welcome_bonus_fish: isFiniteNumber(raw.welcome_bonus_fish)
      ? raw.welcome_bonus_fish
      : fallback.welcome_bonus_fish,
    daily_first_journal_fish: isFiniteNumber(raw.daily_first_journal_fish)
      ? raw.daily_first_journal_fish
      : fallback.daily_first_journal_fish,
    extra_journal_fish: isFiniteNumber(raw.extra_journal_fish)
      ? raw.extra_journal_fish
      : fallback.extra_journal_fish,
    daily_journal_fish_cap: isFiniteNumber(raw.daily_journal_fish_cap)
      ? raw.daily_journal_fish_cap
      : fallback.daily_journal_fish_cap,
    pro_daily_journal_fish_cap: isFiniteNumber(raw.pro_daily_journal_fish_cap)
      ? raw.pro_daily_journal_fish_cap
      : fallback.pro_daily_journal_fish_cap,
    quick_checkin_fish: isFiniteNumber(raw.quick_checkin_fish)
      ? raw.quick_checkin_fish
      : fallback.quick_checkin_fish,
    streak_7_bonus_fish: isFiniteNumber(raw.streak_7_bonus_fish)
      ? raw.streak_7_bonus_fish
      : fallback.streak_7_bonus_fish,
    pro_fish_multiplier: isFiniteNumber(raw.pro_fish_multiplier)
      ? raw.pro_fish_multiplier
      : fallback.pro_fish_multiplier,
  };
}

function sanitizeRewardRules(raw: unknown, fallback: RewardRules): RewardRules {
  const merged: RewardRules = {};
  for (const [key, rule] of Object.entries(fallback)) {
    merged[key] = { ...rule };
  }
  if (!isPlainObject(raw)) return merged;
  for (const [key, entry] of Object.entries(raw)) {
    if (key === "__proto__" || key === "constructor" || key === "prototype") continue;
    if (!isPlainObject(entry)) continue;
    if (!isFiniteNumber(entry.amount) || !isFiniteNumber(entry.daily_cap)) continue;
    merged[key] = {
      amount: entry.amount,
      daily_cap: entry.daily_cap,
    };
  }
  return merged;
}

function sanitizeUserItems(raw: unknown): Record<string, UserOwnedItem[]> {
  if (!isPlainObject(raw)) return {};
  const result: Record<string, UserOwnedItem[]> = {};
  for (const [userId, rows] of Object.entries(raw)) {
    if (userId === "__proto__" || userId === "constructor" || userId === "prototype") continue;
    if (!Array.isArray(rows)) continue;
    result[userId] = rows.filter(
      (row): row is UserOwnedItem =>
        isPlainObject(row) && typeof row.item_id === "string" && isFiniteNumber(row.quantity)
    );
  }
  return result;
}

function emptyStore(): Store {
  return {
    packs: seedPacks(),
    shopItems: loadBundledShopItems(),
    users: [],
    userItems: {},
    ledger: [],
    audit: [],
    rules: { ...defaultRules },
    rewardRules: sanitizeRewardRules(undefined, defaultRewardRules),
    paywallConfig: { ...defaultPaywallConfig },
    clientOpsConfig: {
      ...defaultClientOpsConfig,
      maintenance_message_i18n: { ...defaultClientOpsConfig.maintenance_message_i18n },
    },
    quests: defaultQuests,
    achievements: defaultAchievements,
    events: [],
    announcements: [],
    templates: [],
    analyticsEvents: [],
    storeReceipts: {},
    linkedAliases: {},
    userReports: [],
    adReports: [],
  };
}

export function loadStore(): Store {
  const base = emptyStore();
  const file = getStoreFilePath();
  const parsed = readJsonFileSafe<Partial<Store>>(file, "store.json");
  if (!isPlainObject(parsed)) {
    return base;
  }

  const rawPacks = Array.isArray(parsed.packs)
    ? parsed.packs.filter(
        (p): p is Pack => isPlainObject(p) && typeof p.id === "string" && p.id.length > 0
      )
    : base.packs;

  const rawAchievements = Array.isArray(parsed.achievements)
    ? parsed.achievements.filter(
        (a): a is AchievementDef =>
          isPlainObject(a) && typeof a.id === "string" && a.id.length > 0
      )
    : base.achievements;

  return {
    packs: rawPacks.map((p) => ({
      ...p,
      title_i18n: isPlainObject(p.title_i18n) ? (p.title_i18n as Record<string, string>) : {},
      description_i18n: isPlainObject(p.description_i18n)
        ? (p.description_i18n as Record<string, string>)
        : {},
      cover_image_url: typeof p.cover_image_url === "string" ? p.cover_image_url : "",
      author_name: typeof p.author_name === "string" ? p.author_name : "",
      author_url: typeof p.author_url === "string" ? p.author_url : "",
      items: Array.isArray(p.items)
        ? (p.items.filter(isPlainObject) as Pack["items"])
        : [],
    })),
    shopItems: Array.isArray(parsed.shopItems)
      ? parsed.shopItems.filter(
          (item): item is ShopItem =>
            isPlainObject(item) && typeof item.id === "string" && item.id.length > 0
        )
      : base.shopItems,
    users: Array.isArray(parsed.users)
      ? parsed.users
          .filter(
            (u): u is Profile => isPlainObject(u) && typeof u.id === "string" && u.id.length > 0
          )
          .map((u) => ({
            ...u,
            owned_pack_ids: Array.isArray(u.owned_pack_ids)
              ? u.owned_pack_ids.filter((id): id is string => typeof id === "string")
              : [],
          }))
      : [],
    userItems: sanitizeUserItems(parsed.userItems),
    ledger: Array.isArray(parsed.ledger)
      ? parsed.ledger.filter((row): row is LedgerRow => isPlainObject(row))
      : [],
    audit: Array.isArray(parsed.audit)
      ? parsed.audit
          .filter((row): row is AuditRow => isPlainObject(row))
          .map((row) => ({
            ...row,
            target_user_id: typeof row.target_user_id === "string" ? row.target_user_id : null,
          }))
      : [],
    rules: sanitizeEconomyRules(parsed.rules, base.rules),
    rewardRules: sanitizeRewardRules(parsed.rewardRules, base.rewardRules),
    paywallConfig: isPlainObject(parsed.paywallConfig)
      ? { ...defaultPaywallConfig, ...(parsed.paywallConfig as Partial<PaywallConfig>) }
      : base.paywallConfig,
    clientOpsConfig: isPlainObject(parsed.clientOpsConfig)
      ? {
          ...defaultClientOpsConfig,
          ...(parsed.clientOpsConfig as Partial<ClientOpsConfig>),
          maintenance_message_i18n: {
            ...defaultClientOpsConfig.maintenance_message_i18n,
            ...(isPlainObject(parsed.clientOpsConfig.maintenance_message_i18n)
              ? (parsed.clientOpsConfig.maintenance_message_i18n as Record<string, string>)
              : {}),
          },
        }
      : base.clientOpsConfig,
    quests: Array.isArray(parsed.quests)
      ? parsed.quests.filter(
          (q): q is QuestDef => isPlainObject(q) && typeof q.id === "string" && q.id.length > 0
        )
      : base.quests,
    achievements: rawAchievements.map((a) => ({
      ...a,
      metric: inferAchievementMetric(a.id, typeof a.metric === "string" ? a.metric : undefined),
    })),
    events: Array.isArray(parsed.events)
      ? parsed.events.filter((ev): ev is SeasonalEvent => isPlainObject(ev))
      : [],
    announcements: Array.isArray(parsed.announcements)
      ? parsed.announcements.filter((ann): ann is Announcement => isPlainObject(ann))
      : [],
    templates: Array.isArray(parsed.templates)
      ? parsed.templates.filter((tpl): tpl is CuratedTemplate => isPlainObject(tpl))
      : [],
    analyticsEvents: Array.isArray(parsed.analyticsEvents)
      ? parsed.analyticsEvents.filter((ev): ev is AnalyticsEvent => isPlainObject(ev))
      : [],
    monitorConfig: isPlainObject(parsed.monitorConfig)
      ? { ...DEFAULT_MONITOR_CONFIG, ...(parsed.monitorConfig as Partial<MonitorConfig>) }
      : { ...DEFAULT_MONITOR_CONFIG },
    monitorBudgetSnapshots: Array.isArray(parsed.monitorBudgetSnapshots)
      ? parsed.monitorBudgetSnapshots.filter((row): row is BillingSnapshot => isPlainObject(row))
      : [],
    monitorAlertStates: Array.isArray(parsed.monitorAlertStates)
      ? parsed.monitorAlertStates.filter((row): row is AlertStateRow => isPlainObject(row))
      : [],
    monitorAlertEvents: Array.isArray(parsed.monitorAlertEvents)
      ? parsed.monitorAlertEvents.filter((row): row is AlertEventRow => isPlainObject(row))
      : [],
    storeReceipts: isPlainObject(parsed.storeReceipts)
      ? (parsed.storeReceipts as Record<string, StoreReceiptRow[]>)
      : {},
    linkedAliases: isPlainObject(parsed.linkedAliases)
      ? (parsed.linkedAliases as Record<string, LinkedAliasRow[]>)
      : {},
    userReports: Array.isArray(parsed.userReports)
      ? parsed.userReports.filter((row): row is UserReportRow => isPlainObject(row))
      : [],
    adReports: Array.isArray(parsed.adReports)
      ? parsed.adReports.filter((row): row is AdReportRow => isPlainObject(row))
      : [],
  };
}

export function saveStore(store: Store) {
  const file = getStoreFilePath();
  const dir = path.dirname(file);
  fs.mkdirSync(dir, { recursive: true });
  const tmpFile = path.join(dir, `${path.basename(file)}.${process.pid}.${crypto.randomUUID()}.tmp`);
  try {
    fs.writeFileSync(tmpFile, JSON.stringify(store, null, 2), "utf8");
    fs.renameSync(tmpFile, file);
  } catch (error) {
    try {
      if (fs.existsSync(tmpFile)) fs.unlinkSync(tmpFile);
    } catch {
      // Ignore temp file cleanup error
    }
    throw error;
  }
}

export function hasRemoteConfig(): boolean {
  return Boolean(
    process.env.SUPABASE_URL?.trim() && process.env.SUPABASE_SERVICE_ROLE_KEY?.trim()
  );
}

export function allowLocalStoreInProduction(): boolean {
  const flag = (process.env.ADMIN_ALLOW_LOCAL_STORE || "").trim().toLowerCase();
  return flag === "1" || flag === "true";
}

export function usingRemote(): boolean {
  const remote = hasRemoteConfig();
  if (!remote && process.env.NODE_ENV === "production" && !allowLocalStoreInProduction()) {
    throw new AdminError("生产环境缺少 SUPABASE_URL 或 SUPABASE_SERVICE_ROLE_KEY，已阻断本地文件读写");
  }
  return remote;
}

export function adminEmail() {
  return process.env.ADMIN_EMAIL || "admin@poyocraft.com";
}
