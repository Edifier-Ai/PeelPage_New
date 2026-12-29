import type {
  AlertEventRow,
  AlertStateRow,
  BillingSnapshot,
  MonitorConfig,
} from "./monitor-types";

export type StickerItem = {
  id?: string;
  item_key: string;
  is_mood_eligible: boolean;
  sort_order: number;
  image_url?: string;
  thumbnail_url?: string;
  width_px?: number;
  height_px?: number;
};

export const PACK_STATUSES = ["published", "draft"] as const;
export type PackStatus = (typeof PACK_STATUSES)[number];

export const PACK_CATEGORIES = [
  "mood_set",
  "sticker_pack",
  "washi_tape",
  "polaroid_frame",
] as const;
export type PackCategory = (typeof PACK_CATEGORIES)[number];

export const PACK_CATEGORY_LABELS: Record<PackCategory, string> = {
  mood_set: "心情贴纸组",
  sticker_pack: "主题贴纸包",
  washi_tape: "和纸胶带",
  polaroid_frame: "拍立得相框",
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
  sale_price_fish?: number | null;
  sale_until?: string | null;
  is_pro_exclusive: boolean;
  status: string;
  sort_order: number;
  asset_version?: number;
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

export const SHOP_ITEM_KIND_LABELS: Record<ShopItemKind, string> = {
  food: "食物",
  consumable: "消耗品",
  decor: "小屋家具",
  outfit: "企鹅服饰",
  gacha: "扭蛋盲盒",
  bundle: "主题套装",
};

export function normalizeShopItemKindFilter(raw: unknown): ShopItemKind | null {
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  return SHOP_ITEM_KINDS.includes(trimmed as ShopItemKind) ? (trimmed as ShopItemKind) : null;
}

export function buildItemsPath(
  rawKind: unknown,
  query?: { saved?: string; error?: string }
): string {
  const params = new URLSearchParams();
  const kind = normalizeShopItemKindFilter(rawKind);
  if (kind) params.set("kind", kind);
  if (query?.saved) params.set("saved", query.saved);
  if (query?.error) params.set("error", query.error);
  const qs = params.toString();
  return qs ? `/items?${qs}` : "/items";
}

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
  available_from?: string | null;
  available_until?: string | null;
  stackable: boolean;
  max_owned: number | null;
  sort_order: number;
  metadata_json: string;
};

export function isGachaPoolPrize(item: { id: string; kind: string }): boolean {
  return item.id.startsWith("gacha_") && item.kind !== "gacha";
}

export type UserOwnedItem = {
  item_id: string;
  quantity: number;
  updated_at?: string;
};

export type StoreReceiptRow = {
  receipt_key: string;
  platform: string;
  product_id: string;
  status: string;
  expires_at: string | null;
  created_at: string;
  updated_at: string;
};

export type LinkedAliasRow = {
  alias_user_id: string;
  linked_via: string;
  created_at: string;
};

export type ReportStatus = "open" | "resolved" | "dismissed";

export type UserReportRow = {
  id: string;
  reporter_id: string | null;
  reported_user_id: string | null;
  reporter_code?: string | null;
  reported_code?: string | null;
  reported_penguin_name?: string | null;
  reason: string;
  status: ReportStatus;
  handled_by: string | null;
  handled_at: string | null;
  resolution_note: string | null;
  created_at: string;
};

export type AdReportRow = {
  id: string;
  reporter_id: string | null;
  reporter_code?: string | null;
  platform: "ios" | "android";
  network_name: string | null;
  placement_id: string | null;
  ad_format: string | null;
  reason: string;
  details: string | null;
  app_version: string | null;
  status: ReportStatus;
  handled_by: string | null;
  handled_at: string | null;
  resolution_note: string | null;
  created_at: string;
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
  target_user_id: string | null;
  action_type: string;
  note: string;
  payload?: Record<string, unknown>;
  created_at: string;
};

export type EconomyRules = {
  welcome_bonus_fish: number;
  daily_first_journal_fish: number;
  extra_journal_fish: number;
  daily_journal_fish_cap: number;
  pro_daily_journal_fish_cap?: number;
  quick_checkin_fish?: number;
  streak_7_bonus_fish: number;
  pro_fish_multiplier: number;
};

export type PaywallConfig = {
  default_trial_days: number;
  highlight_plan: "annual" | "monthly" | "lifetime";
  show_weekly_option: boolean;
  show_lifetime_option: boolean;
  winback_cooldown_days: number;
  annual_display?: string;
  annual_winback_display?: string;
  monthly_display?: string;
  weekly_display?: string;
  lifetime_display?: string;
  starter_pack_display?: string;
};

export type PlatformAdOpsConfig = {
  ads_enabled: boolean;
  splash_ads_enabled: boolean;
  interstitial_ads_enabled: boolean;
  rewarded_ads_enabled: boolean;
  intro_ad_free_sessions: number;
  hot_start_splash_cooldown_seconds: number;
  interstitial_cooldown_seconds: number;
  interstitial_daily_cap: number;
};

export type ClientOpsConfig = {
  ads_enabled: boolean;
  splash_ads_enabled: boolean;
  interstitial_ads_enabled: boolean;
  rewarded_ads_enabled: boolean;
  intro_ad_free_sessions: number;
  hot_start_splash_cooldown_seconds: number;
  interstitial_cooldown_seconds: number;
  interstitial_daily_cap: number;
  android?: PlatformAdOpsConfig;
  ios?: PlatformAdOpsConfig;
  min_supported_android_version_code: number;
  min_supported_ios_build: number;
  maintenance_mode: boolean;
  maintenance_message_i18n: Record<string, string>;
};

export type RewardRule = {
  amount: number;
  daily_cap: number;
};

export type RewardRules = Record<string, RewardRule>;

export type QuestTriggerType =
  | "journal_save"
  | "sticker_place"
  | "penguin_care"
  | "write_journal"
  | "place_sticker"
  | "care_penguin"
  | "mood_checkin"
  | "extra_journal";

export const QUEST_TRIGGER_TYPES: QuestTriggerType[] = [
  "journal_save",
  "sticker_place",
  "penguin_care",
  "write_journal",
  "place_sticker",
  "care_penguin",
  "mood_checkin",
  "extra_journal",
];

export const QUEST_TRIGGER_LABELS: Record<QuestTriggerType, string> = {
  journal_save: "写手账 (journal_save)",
  sticker_place: "贴贴纸 (sticker_place)",
  penguin_care: "照顾企鹅 (penguin_care)",
  write_journal: "写手账 (write_journal)",
  place_sticker: "贴贴纸 (place_sticker)",
  care_penguin: "照顾企鹅 (care_penguin)",
  mood_checkin: "心情投罐 (mood_checkin)",
  extra_journal: "同日多篇 (extra_journal)",
};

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

export const ACHIEVEMENT_METRIC_LABELS: Record<AchievementMetric, string> = {
  total_entries: "累计手账篇数 (total_entries)",
  unique_moods: "不同心情种类 (unique_moods)",
  streak_days: "连续记录天数 (streak_days)",
  midnight_entry: "深夜写作次数 (midnight_entry)",
  owned_collection: "收集物品数量 (owned_collection)",
};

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

export const ANNOUNCEMENT_KINDS: AnnouncementKind[] = [
  "announcement",
  "penguin_letter",
  "compensation",
];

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

export type CanvasDocumentJson = {
  version: number;
  canvasReferenceWidth: number;
  items: Array<Record<string, unknown>>;
};

export const DEFAULT_CANVAS_DOCUMENT: CanvasDocumentJson = {
  version: 1,
  canvasReferenceWidth: 390,
  items: [],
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
  available_from?: string | null;
  available_until?: string | null;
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

export type ItemSalesStat = {
  item_id: string;
  title: string;
  kind: ShopItemKind;
  is_gacha_prize: boolean;
  owned_users: number;
  total_quantity: number;
  purchase_count: number;
  total_fish: number;
};

export type GachaOverviewStat = {
  pullCount: number;
  grossFishSpent: number;
  refundCount: number;
  refundFish: number;
  netFishSpent: number;
  totalPrizesIssued: number;
};

export type AnalyticsOverview = {
  totalUsers: number;
  proUsers: number;
  totalFishCirculation: number;
  totalPackPurchases: number;
  totalItemPurchases: number;
  totalItemFishSpent: number;
  totalEvents7d: number;
  eventCounts: Array<{ event_name: string; count: number }>;
  ledgerByReason: Array<{ reason_type: string; total_delta: number; tx_count: number }>;
  packSales: Array<{ pack_id: string; title: string; count: number; total_fish: number }>;
  itemSales: ItemSalesStat[];
  gachaStats: GachaOverviewStat;
};

export type Store = {
  packs: Pack[];
  shopItems: ShopItem[];
  users: Profile[];
  userItems?: Record<string, UserOwnedItem[]>;
  ledger: LedgerRow[];
  audit: AuditRow[];
  rules: EconomyRules;
  rewardRules: RewardRules;
  paywallConfig?: PaywallConfig;
  clientOpsConfig?: ClientOpsConfig;
  quests: QuestDef[];
  achievements: AchievementDef[];
  events: SeasonalEvent[];
  announcements: Announcement[];
  templates: CuratedTemplate[];
  analyticsEvents: AnalyticsEvent[];
  monitorConfig?: MonitorConfig;
  monitorBudgetSnapshots?: BillingSnapshot[];
  monitorAlertStates?: AlertStateRow[];
  monitorAlertEvents?: AlertEventRow[];
  storeReceipts?: Record<string, StoreReceiptRow[]>;
  linkedAliases?: Record<string, LinkedAliasRow[]>;
  userReports?: UserReportRow[];
  adReports?: AdReportRow[];
};

export const LOCALES = ["en", "ja", "ko", "de", "fr", "es", "zh"] as const;

export const REASON_LABELS: Record<string, string> = {
  welcome_gift: "新手赠送",
  welcome_bonus: "新手赠送",
  journal_reward: "手账奖励",
  streak_bonus: "连续 7 天连胜",
  shop_purchase: "购买贴纸包",
  item_purchase: "购买市集道具",
  quest: "每日任务",
  achievement: "里程碑成就",
  friend_greeting: "好友问候",
  adventure_return: "企鹅探险归来",
  adventure_reward: "企鹅探险奖励",
  seasonal_event: "季节活动奖励",
  gacha_pull: "神秘扭蛋抽取",
  gacha_refund: "扭蛋重复返还",
  mood_jar: "月度心情罐",
  return_gift: "企鹅回归礼",
  announcement_gift: "企鹅来信赠礼",
  gift_sticker_pack: "赠送好友贴纸包",
  penguin_energized_bonus: "元气伴写加成",
  ad_fish_topup: "激励小鱼干补给",
  penguin_level_gift: "亲密升级谢礼",
  penguin_level_gift_double: "亲密升级双倍谢礼",
  starter_pack: "新手暖心礼盒",
  admin_adjust: "客服调账",
};

export function reasonLabel(reason: string): string {
  if (!reason) return "其他变动";
  return Object.hasOwn(REASON_LABELS, reason) ? REASON_LABELS[reason] : "自定义规则";
}

const SYSTEM_LEDGER_NOTES: Record<string, string> = {
  gacha: "",
  welcome: "",
  duplicate: "重复返还",
  fish_regular: "原价购买",
  fish_pro_discount: "Pro 折扣",
  pro_free: "Pro 免费",
  free_claim: "免费领取",
  sale: "限时促销",
  announcement: "系统公告",
  penguin_letter: "企鹅来信",
  compensation: "补偿信件",
};

export function formatLedgerNote(note: string | null | undefined): string {
  const trimmed = (note || "").trim();
  if (!trimmed) return "";
  if (Object.hasOwn(SYSTEM_LEDGER_NOTES, trimmed)) {
    return SYSTEM_LEDGER_NOTES[trimmed] ?? "";
  }
  if (trimmed.startsWith("gift:")) {
    return `赠予 ${trimmed.slice(5)}`;
  }
  return trimmed;
}

export const AUDIT_ACTION_LABELS: Record<string, string> = {
  grant_fish: "发放小鱼干",
  deduct_fish: "扣减小鱼干",
  grant_pack: "赠予贴纸包",
  grant_pro_temp: "发放限时 Pro",
  revoke_pro: "撤销 Pro 会员",
  handle_user_report: "处理用户举报",
  handle_ad_report: "处理广告举报",
  reset_penguin_name: "重置企鹅昵称",
  update_pack: "更新贴纸包",
  upload_pack_cover: "上传贴纸包封面",
  upsert_shop_item: "保存商品",
  delete_shop_item: "删除商品",
  update_economy_rules: "更新经济规则",
  update_reward_rules: "更新奖励规则",
  upsert_quest: "保存每日任务",
  delete_quest: "删除每日任务",
  upsert_achievement: "保存里程碑成就",
  delete_achievement: "删除里程碑成就",
  upsert_event: "保存季节活动",
  delete_event: "删除季节活动",
  upsert_announcement: "保存公告/来信",
  delete_announcement: "删除公告/来信",
  upsert_template: "保存精选模板",
  delete_template: "删除精选模板",
  toggle_entity: "切换启停状态",
  update_client_ops_config: "更新客户端运维开关",
  update_paywall_config: "更新付费墙展示策略",
  delete_user_account: "注销用户账号",
  update_monitor_config: "更新运维监控与预算阈值",
  override_budget_circuit: "手动解除预算熔断保护",
  manual_vm_control: "手动启停后端主机",
  auto_stop_budget_circuit: "触发预算超额自动停机保护",
  send_monitor_test_alert: "发送运维监控测试告警",
};

export function auditActionLabel(action: string): string {
  return Object.hasOwn(AUDIT_ACTION_LABELS, action) ? AUDIT_ACTION_LABELS[action] : "后台操作";
}

const numberFormatter = new Intl.NumberFormat("zh-Hans");

export function formatNumber(value: number): string {
  return numberFormatter.format(Number.isFinite(value) ? value : 0);
}

export function countFilledLocales(i18n: Record<string, string> | undefined): number {
  if (!i18n) return 0;
  return LOCALES.filter((locale) => Boolean(i18n[locale]?.trim())).length;
}

export class AdminError extends Error {
  public readonly retryableIdempotency: boolean;

  constructor(message: string, options?: { retryableIdempotency?: boolean }) {
    super(message);
    this.name = "AdminError";
    this.retryableIdempotency = Boolean(options?.retryableIdempotency);
  }
}


export type ActionResult = { ok: true; message?: string } | { ok: false; error: string };

export const LOCALE_LABELS: Record<(typeof LOCALES)[number], string> = {
  zh: "中文",
  en: "English",
  ja: "日本語",
  ko: "한국어",
  de: "Deutsch",
  fr: "Français",
  es: "Español",
};

export const LOCALE_TAB_ORDER = ["zh", "en", "ja", "ko", "de", "fr", "es"] as const;

export function displayTitle(i18n: Record<string, string> | undefined, fallback: string): string {
  return i18n?.zh || i18n?.en || fallback;
}
