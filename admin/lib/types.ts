export type StickerItem = {
  item_key: string;
  is_mood_eligible: boolean;
  sort_order: number;
  image_url?: string;
  thumbnail_url?: string;
};

export type Pack = {
  id: string;
  slug: string;
  category: string;
  title_i18n: Record<string, string>;
  description_i18n: Record<string, string>;
  cover_image_url: string;
  badge_tag: string | null;
  regular_price_fish: number;
  pro_price_fish: number;
  is_pro_exclusive: boolean;
  status: string;
  sort_order: number;
  available_from: string | null;
  available_until: string | null;
  author_name: string;
  author_url: string;
  items: StickerItem[];
};

export type PackSalesStat = {
  pack_id: string;
  purchase_count: number;
  total_fish: number;
};

export type ShopItemKind = "food" | "consumable" | "decor" | "outfit" | "gacha" | "bundle";

export const SHOP_ITEM_KINDS: ShopItemKind[] = [
  "food",
  "consumable",
  "decor",
  "outfit",
  "gacha",
  "bundle",
];

export type ShopItem = {
  id: string;
  kind: ShopItemKind;
  title_i18n: Record<string, string>;
  description_i18n: Record<string, string>;
  asset_key: string;
  regular_price_fish: number;
  pro_price_fish: number;
  sale_price_fish: number | null;
  sale_until: string | null;
  is_pro_exclusive: boolean;
  is_available: boolean;
  stackable: boolean;
  max_owned: number | null;
  sort_order: number;
  metadata_json: string;
};

export type Profile = {
  id: string;
  display_code: string;
  revenuecat_app_user_id: string;
  fish_balance: number;
  is_pro: boolean;
  pro_source: string;
  pro_expires_at: string | null;
  owned_pack_ids: string[];
};

export type LedgerRow = {
  id: string;
  user_id: string;
  delta: number;
  balance_after: number;
  reason_type: string;
  ref_id?: string | null;
  note: string;
  created_at: string;
};

export type AuditRow = {
  id: string;
  admin_email: string;
  target_user_id: string;
  action_type: string;
  note: string;
  created_at: string;
};

export type EconomyRules = {
  welcome_bonus_fish: number;
  daily_first_journal_fish: number;
  extra_journal_fish: number;
  daily_journal_fish_cap: number;
  streak_7_bonus_fish: number;
  pro_fish_multiplier: number;
};

export type RewardRule = {
  amount: number;
  daily_cap: number;
};

export type RewardRules = Record<string, RewardRule>;

export type QuestTriggerType =
  | "write_journal"
  | "place_sticker"
  | "care_penguin"
  | "mood_checkin"
  | "extra_journal";

export const QUEST_TRIGGER_TYPES: QuestTriggerType[] = [
  "write_journal",
  "place_sticker",
  "care_penguin",
  "mood_checkin",
  "extra_journal",
];

export type AchievementMetric =
  | "total_entries"
  | "unique_moods"
  | "streak_days"
  | "midnight_entry"
  | "owned_collection";

export const ACHIEVEMENT_METRICS: AchievementMetric[] = [
  "total_entries",
  "unique_moods",
  "streak_days",
  "midnight_entry",
  "owned_collection",
];

export type QuestDef = {
  id: string;
  title_i18n: Record<string, string>;
  description_i18n: Record<string, string>;
  trigger_type: string;
  target_count: number;
  reward_fish: number;
  is_active: boolean;
};

export type AchievementDef = {
  id: string;
  metric: AchievementMetric;
  title_i18n: Record<string, string>;
  description_i18n: Record<string, string>;
  badge_asset_key: string;
  threshold: number;
  reward_fish: number;
  is_active: boolean;
};

export type SeasonalEvent = {
  id: string;
  slug: string;
  title_i18n: Record<string, string>;
  description_i18n: Record<string, string>;
  available_from: string;
  available_until: string;
  tiers: unknown[];
  badge_asset_key: string;
  is_active: boolean;
};

export type AnnouncementKind = "announcement" | "penguin_letter" | "compensation";

export type Announcement = {
  id: string;
  kind: AnnouncementKind;
  title_i18n: Record<string, string>;
  body_i18n: Record<string, string>;
  gift_fish: number;
  gift_item_id: string | null;
  min_app_version: string | null;
  starts_at: string;
  ends_at: string | null;
  is_active: boolean;
};

export type CuratedTemplate = {
  id: string;
  category: string;
  title_i18n: Record<string, string>;
  description_i18n: Record<string, string>;
  preview_asset_key: string;
  prompt_i18n: Record<string, string>;
  canvas_json: Record<string, unknown>;
  is_pro_only: boolean;
  is_active: boolean;
  sort_order: number;
};

export type AnalyticsEvent = {
  id: string;
  user_id: string | null;
  event_name: string;
  properties: Record<string, unknown>;
  app_version: string | null;
  platform: string;
  created_at: string;
};

export type AnalyticsOverview = {
  totalUsers: number;
  proUsers: number;
  totalFishCirculation: number;
  totalPackPurchases: number;
  totalEvents7d: number;
  eventCounts: Array<{ event_name: string; count: number }>;
  ledgerByReason: Array<{ reason_type: string; total_delta: number; tx_count: number }>;
  packSales: Array<{ pack_id: string; title: string; count: number; total_fish: number }>;
};

export type Store = {
  packs: Pack[];
  shopItems: ShopItem[];
  users: Profile[];
  ledger: LedgerRow[];
  audit: AuditRow[];
  rules: EconomyRules;
  rewardRules: RewardRules;
  quests: QuestDef[];
  achievements: AchievementDef[];
  events: SeasonalEvent[];
  announcements: Announcement[];
  templates: CuratedTemplate[];
  analyticsEvents: AnalyticsEvent[];
};

export const LOCALES = ["en", "ja", "ko", "de", "fr", "es", "zh"] as const;

export class AdminError extends Error {}
