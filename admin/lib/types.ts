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
  items: StickerItem[];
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

export type Store = {
  packs: Pack[];
  users: Profile[];
  ledger: LedgerRow[];
  audit: AuditRow[];
  rules: EconomyRules;
};

export const LOCALES = ["en", "ja", "ko", "de", "fr", "es", "zh"] as const;

export class AdminError extends Error {}
