import fs from "fs";
import path from "path";
import {
  adminEmail,
  defaultAchievements,
  defaultQuests,
  defaultRewardRules,
  inferAchievementMetric,
  loadStore,
  saveStore,
  usingRemote,
} from "./store";
import {
  AdminError,
  type AchievementDef,
  type AnalyticsEvent,
  type AnalyticsOverview,
  type Announcement,
  type AuditRow,
  type CuratedTemplate,
  type EconomyRules,
  type LedgerRow,
  type Pack,
  type PackSalesStat,
  type Profile,
  type QuestDef,
  type RewardRules,
  type SeasonalEvent,
  type ShopItem,
} from "./types";

const uploads = path.join(process.cwd(), "data", "uploads");

function requireReason(reason: string) {
  if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的原因");
}

function integer(value: number, label: string) {
  if (!Number.isFinite(value) || !Number.isInteger(value)) throw new AdminError(`${label}需要是整数`);
  return value;
}

async function supabase(pathname: string, init: RequestInit = {}) {
  const root = (process.env.SUPABASE_URL || "").replace(/\/$/, "");
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
  const response = await fetch(`${root}${pathname}`, {
    ...init,
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
      ...(init.headers || {}),
    },
  });
  const text = await response.text();
  if (!response.ok) throw new AdminError(text || `请求失败 ${response.status}`);
  return text ? JSON.parse(text) : null;
}

async function getRemoteConfig<T>(configKey: string, fallback: T): Promise<T> {
  const rows = (await supabase(
    `/rest/v1/app_remote_config?config_key=eq.${encodeURIComponent(configKey)}&select=config_value`
  )) as Array<{ config_value: T }>;
  return rows[0]?.config_value ?? fallback;
}

async function upsertRemoteConfig(configKey: string, value: unknown, description: string) {
  await supabase("/rest/v1/app_remote_config?on_conflict=config_key", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify({ config_key: configKey, config_value: value, description }),
  });
}

// ============================================================
// Sticker Packs + E5 Creator & Sales Stats
// ============================================================
export async function listPacks(): Promise<Pack[]> {
  if (!usingRemote()) return loadStore().packs.slice().sort((a, b) => a.sort_order - b.sort_order);
  const rows = (await supabase("/rest/v1/sticker_packs?select=*,sticker_items(*)&order=sort_order.asc")) as Array<
    Pack & { sticker_items?: Pack["items"] }
  >;
  return rows.map((row) => ({
    ...row,
    cover_image_url: row.cover_image_url || "",
    available_from: row.available_from ?? null,
    available_until: row.available_until ?? null,
    author_name: row.author_name || "",
    author_url: row.author_url || "",
    items: row.sticker_items || row.items || [],
  }));
}

export async function listPackSales(): Promise<Record<string, PackSalesStat>> {
  const stats: Record<string, PackSalesStat> = {};
  if (!usingRemote()) {
    const store = loadStore();
    for (const user of store.users) {
      for (const packId of user.owned_pack_ids) {
        const cur = stats[packId] ?? { pack_id: packId, purchase_count: 0, total_fish: 0 };
        cur.purchase_count += 1;
        stats[packId] = cur;
      }
    }
    for (const row of store.ledger) {
      if (row.reason_type === "shop_purchase" && row.ref_id && stats[row.ref_id]) {
        stats[row.ref_id].total_fish += Math.abs(row.delta);
      }
    }
    return stats;
  }
  const pageSize = 1000;
  let offset = 0;
  while (true) {
    const rows = (await supabase(
      `/rest/v1/user_inventory?select=pack_id,paid_fish&order=id.asc&limit=${pageSize}&offset=${offset}`
    )) as Array<{
      pack_id: string;
      paid_fish: number;
    }>;
    for (const row of rows) {
      const cur = stats[row.pack_id] ?? { pack_id: row.pack_id, purchase_count: 0, total_fish: 0 };
      cur.purchase_count += 1;
      cur.total_fish += Number(row.paid_fish || 0);
      stats[row.pack_id] = cur;
    }
    if (rows.length < pageSize) break;
    offset += pageSize;
  }
  return stats;
}

export async function updatePack(input: Pack) {
  integer(input.regular_price_fish, "普通价");
  integer(input.pro_price_fish, "Pro 价");
  if (input.regular_price_fish < 0 || input.pro_price_fish < 0) throw new AdminError("价格不能是负数");
  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((item) => item.id === input.id);
    if (!pack) throw new AdminError("没有这个贴纸包");
    Object.assign(pack, input, { items: pack.items });
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/sticker_packs?id=eq.${input.id}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({
      title_i18n: input.title_i18n,
      description_i18n: input.description_i18n,
      badge_tag: input.badge_tag,
      regular_price_fish: input.regular_price_fish,
      pro_price_fish: input.pro_price_fish,
      is_pro_exclusive: input.is_pro_exclusive,
      status: input.status,
      sort_order: input.sort_order,
      available_from: input.available_from,
      available_until: input.available_until,
      cover_image_url: input.cover_image_url,
      author_name: input.author_name,
      author_url: input.author_url,
    }),
  });
}

export async function saveUpload(packId: string, bytes: Buffer, filename: string) {
  const safe = filename.replace(/[^a-zA-Z0-9._-]/g, "") || "sticker.png";
  const stamp = `${packId.slice(0, 8)}-${Date.now()}-${safe}`;
  fs.mkdirSync(uploads, { recursive: true });
  const full = path.join(uploads, stamp);
  fs.writeFileSync(full, bytes);
  const thumbName = `thumb-${stamp.replace(/\.[a-zA-Z0-9]+$/, "")}.png`;
  const thumb = path.join(uploads, thumbName);
  try {
    const sharpMod = await import("sharp");
    const sharpFn = sharpMod.default ?? sharpMod;
    const resized = await sharpFn(bytes)
      .rotate()
      .resize(256, 256, { fit: "inside", withoutEnlargement: true })
      .png({ compressionLevel: 9 })
      .toBuffer();
    fs.writeFileSync(thumb, resized);
  } catch {
    fs.copyFileSync(full, thumb);
  }
  const cover = `/api/uploads/${stamp}`;
  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((item) => item.id === packId);
    if (!pack) throw new AdminError("没有这个贴纸包");
    pack.cover_image_url = cover;
    if (pack.items[0]) pack.items[0].thumbnail_url = `/api/uploads/${thumbName}`;
    saveStore(store);
    return;
  }
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
  const root = (process.env.SUPABASE_URL || "").replace(/\/$/, "");
  const upload = await fetch(`${root}/storage/v1/object/stickers/${stamp}`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "image/png" },
    body: new Uint8Array(bytes),
  });
  if (!upload.ok) throw new AdminError(await upload.text());
  await supabase(`/rest/v1/sticker_packs?id=eq.${packId}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({ cover_image_url: `${root}/storage/v1/object/public/stickers/${stamp}` }),
  });
}

// ============================================================
// Shop Items CRUD (E4)
// ============================================================
export async function listShopItems(): Promise<ShopItem[]> {
  if (!usingRemote()) return loadStore().shopItems.slice().sort((a, b) => a.sort_order - b.sort_order);
  return (await supabase("/rest/v1/shop_items?select=*&order=sort_order.asc")) as ShopItem[];
}

export async function upsertShopItem(input: ShopItem) {
  if (!input.id.trim()) throw new AdminError("商品 ID 不能为空");
  integer(input.regular_price_fish, "普通价");
  integer(input.pro_price_fish, "Pro 价");
  if (input.regular_price_fish < 0 || input.pro_price_fish < 0) throw new AdminError("价格不能是负数");
  if (input.sale_price_fish !== null) {
    integer(input.sale_price_fish, "促销价");
    if (input.sale_price_fish < 0) throw new AdminError("促销价不能是负数");
  }
  if (input.max_owned !== null) {
    integer(input.max_owned, "持有上限");
    if (input.max_owned < 1) throw new AdminError("持有上限至少为 1");
  }
  try {
    JSON.parse(input.metadata_json || "{}");
  } catch {
    throw new AdminError("metadata_json 必须是合法的 JSON");
  }

  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.shopItems.findIndex((item) => item.id === input.id);
    if (idx >= 0) store.shopItems[idx] = input;
    else store.shopItems.push(input);
    saveStore(store);
    return;
  }

  await supabase("/rest/v1/shop_items?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(input),
  });
}

export async function deleteShopItem(id: string) {
  if (!id.trim()) throw new AdminError("缺少商品 ID");
  if (!usingRemote()) {
    const store = loadStore();
    store.shopItems = store.shopItems.filter((item) => item.id !== id);
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/shop_items?id=eq.${encodeURIComponent(id)}`, {
    method: "DELETE",
    headers: { Prefer: "return=minimal" },
  });
}

// ============================================================
// Users & Support
// ============================================================
export async function searchUser(query: string): Promise<{ user: Profile; ledger: LedgerRow[]; audit: AuditRow[] } | null> {
  const q = query.trim();
  if (!q || !/[a-zA-Z0-9]/.test(q)) return null;
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find(
      (item) => item.display_code.toLowerCase() === q.toLowerCase() || item.revenuecat_app_user_id === q
    );
    if (!user) return null;
    return {
      user,
      ledger: store.ledger.filter((row) => row.user_id === user.id).slice().reverse(),
      audit: store.audit.filter((row) => row.target_user_id === user.id).slice().reverse(),
    };
  }
  const escapedIlike = q.replace(/[\\%_]/g, "\\$&").replace(/\*/g, "");
  const encodedIlike = encodeURIComponent(escapedIlike);
  const encodedExact = encodeURIComponent(q);
  let rows = escapedIlike
    ? ((await supabase(`/rest/v1/user_profiles?display_code=ilike.${encodedIlike}&limit=1`)) as Array<
        Record<string, unknown>
      >)
    : [];
  if (!rows[0]) {
    rows = (await supabase(`/rest/v1/user_profiles?revenuecat_app_user_id=eq.${encodedExact}&limit=1`)) as Array<
      Record<string, unknown>
    >;
  }
  const row = rows[0];
  if (!row) return null;
  const id = String(row.id);
  const inventory = (await supabase(`/rest/v1/user_inventory?user_id=eq.${id}&select=pack_id`)) as Array<{ pack_id: string }>;
  const ledger = (await supabase(
    `/rest/v1/fish_ledger?user_id=eq.${id}&select=id,user_id,delta,balance_after,reason_type,ref_id,note,created_at&order=created_at.desc&limit=40`
  )) as LedgerRow[];
  const audit = (await supabase(
    `/rest/v1/admin_audit_logs?target_user_id=eq.${id}&select=id,admin_email,target_user_id,action_type,payload,created_at&order=created_at.desc&limit=20`
  )) as Array<AuditRow & { payload?: { note?: string } }>;
  return {
    user: {
      id,
      display_code: String(row.display_code),
      revenuecat_app_user_id: String(row.revenuecat_app_user_id),
      fish_balance: Number(row.fish_balance),
      is_pro: Boolean(row.is_pro),
      pro_source: String(row.pro_source || "none"),
      pro_expires_at: (row.pro_expires_at as string | null) ?? null,
      owned_pack_ids: inventory.map((item) => item.pack_id),
    },
    ledger,
    audit: audit.map((item) => ({ ...item, note: item.payload?.note || item.note || "" })),
  };
}

export async function adjustFish(userId: string, delta: number, reason: string) {
  requireReason(reason);
  integer(delta, "变动");
  if (delta === 0) throw new AdminError("变动不能是 0");
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("没有这个用户");
    const next = user.fish_balance + delta;
    if (next < 0) throw new AdminError("余额不能变成负数");
    user.fish_balance = next;
    const now = new Date().toISOString();
    store.ledger.push({
      id: crypto.randomUUID(),
      user_id: userId,
      delta,
      balance_after: next,
      reason_type: "admin_adjust",
      note: reason.trim(),
      created_at: now,
    });
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: adminEmail(),
      target_user_id: userId,
      action_type: delta > 0 ? "grant_fish" : "deduct_fish",
      note: reason.trim(),
      created_at: now,
    });
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/rpc/service_adjust_fish", {
    method: "POST",
    body: JSON.stringify({
      p_user_id: userId,
      p_delta: delta,
      p_note: reason.trim(),
      p_admin_email: adminEmail(),
    }),
  });
}

export async function grantPack(userId: string, packId: string, reason: string) {
  requireReason(reason);
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("没有这个用户");
    if (!store.packs.some((pack) => pack.id === packId)) throw new AdminError("没有这个贴纸包");
    if (!user.owned_pack_ids.includes(packId)) user.owned_pack_ids.push(packId);
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: adminEmail(),
      target_user_id: userId,
      action_type: "grant_pack",
      note: reason.trim(),
      created_at: new Date().toISOString(),
    });
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/rpc/service_grant_pack", {
    method: "POST",
    body: JSON.stringify({
      p_user_id: userId,
      p_pack_id: packId,
      p_note: reason.trim(),
      p_admin_email: adminEmail(),
    }),
  });
}

export async function grantPro(userId: string, days: number, reason: string) {
  requireReason(reason);
  integer(days, "天数");
  if (days < 1 || days > 366) throw new AdminError("临时 Pro 只能发 1 到 366 天");
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("没有这个用户");
    const start = user.pro_expires_at ? new Date(user.pro_expires_at) : new Date();
    const base = start.getTime() > Date.now() ? start : new Date();
    base.setUTCDate(base.getUTCDate() + days);
    user.is_pro = true;
    user.pro_source = "admin_grant";
    user.pro_expires_at = base.toISOString();
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: adminEmail(),
      target_user_id: userId,
      action_type: "grant_pro_temp",
      note: reason.trim(),
      created_at: new Date().toISOString(),
    });
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/rpc/service_grant_pro", {
    method: "POST",
    body: JSON.stringify({
      p_user_id: userId,
      p_days: days,
      p_note: reason.trim(),
      p_admin_email: adminEmail(),
    }),
  });
}

// ============================================================
// Economy & Reward Rules
// ============================================================
export async function loadRules(): Promise<EconomyRules> {
  if (!usingRemote()) return loadStore().rules;
  const rows = (await supabase(
    "/rest/v1/app_remote_config?config_key=eq.economy_rules&select=config_value"
  )) as Array<{ config_value: EconomyRules }>;
  if (!rows[0]) throw new AdminError("还没有经济规则");
  return rows[0].config_value;
}

export async function saveRules(rules: EconomyRules) {
  for (const [key, value] of Object.entries(rules)) {
    if (!Number.isFinite(value) || value < 0) throw new AdminError(`${key} 不能是负数`);
  }
  if (!usingRemote()) {
    const store = loadStore();
    store.rules = rules;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig("economy_rules", rules, "Fish rewards and the daily journal cap");
}

export async function loadRewardRules(): Promise<RewardRules> {
  if (!usingRemote()) return loadStore().rewardRules;
  return getRemoteConfig<RewardRules>("reward_rules", defaultRewardRules);
}

export async function saveRewardRules(rewardRules: RewardRules) {
  for (const [reason, rule] of Object.entries(rewardRules)) {
    integer(rule.amount, `${reason} 单次奖励`);
    integer(rule.daily_cap, `${reason} 每日上限`);
    if (rule.amount < 0 || rule.daily_cap < 0) throw new AdminError(`${reason} 不能是负数`);
  }
  if (!usingRemote()) {
    const store = loadStore();
    store.rewardRules = rewardRules;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig("reward_rules", rewardRules, "Generic reward amounts and daily caps by reason");
}

// ============================================================
// Quests & Achievements (E4)
// ============================================================
export async function loadQuests(): Promise<QuestDef[]> {
  if (!usingRemote()) return loadStore().quests;
  const remote = await getRemoteConfig<QuestDef[]>("quest_definitions", defaultQuests);
  return remote.length > 0 ? remote : defaultQuests;
}

export async function saveQuests(quests: QuestDef[]) {
  for (const q of quests) {
    if (!q.id.trim()) throw new AdminError("任务 ID 不能为空");
    integer(q.target_count, "目标次数");
    integer(q.reward_fish, "奖励鱼干");
    if (q.target_count < 1 || q.reward_fish < 0) throw new AdminError("任务数值不合法");
  }
  if (!usingRemote()) {
    const store = loadStore();
    store.quests = quests;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig("quest_definitions", quests, "Daily quest definitions");
}

export async function loadAchievements(): Promise<AchievementDef[]> {
  if (!usingRemote()) return loadStore().achievements;
  const remote = await getRemoteConfig<Array<Omit<AchievementDef, "metric"> & { metric?: string }>>(
    "achievement_definitions",
    defaultAchievements
  );
  const source = remote.length > 0 ? remote : defaultAchievements;
  return source.map((a) => ({
    ...a,
    metric: inferAchievementMetric(a.id, a.metric),
  }));
}

export async function saveAchievements(achievements: AchievementDef[]) {
  for (const a of achievements) {
    if (!a.id.trim()) throw new AdminError("成就 ID 不能为空");
    integer(a.threshold, "达成阈值");
    integer(a.reward_fish, "奖励鱼干");
    if (a.threshold < 1 || a.reward_fish < 0) throw new AdminError("成就数值不合法");
  }
  if (!usingRemote()) {
    const store = loadStore();
    store.achievements = achievements;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig("achievement_definitions", achievements, "Milestone achievement definitions");
}

// ============================================================
// Seasonal Events CRUD (E4)
// ============================================================
export async function listEvents(): Promise<SeasonalEvent[]> {
  if (!usingRemote()) return loadStore().events;
  return (await supabase("/rest/v1/seasonal_events?select=*&order=available_from.desc")) as SeasonalEvent[];
}

export async function upsertEvent(input: SeasonalEvent) {
  if (!input.id.trim() || !input.slug.trim()) throw new AdminError("活动 ID 和 slug 不能为空");
  if (new Date(input.available_until).getTime() <= new Date(input.available_from).getTime()) {
    throw new AdminError("结束时间必须晚于开始时间");
  }
  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.events.findIndex((item) => item.id === input.id);
    if (idx >= 0) store.events[idx] = input;
    else store.events.push(input);
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/seasonal_events?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(input),
  });
}

export async function deleteEvent(id: string) {
  if (!usingRemote()) {
    const store = loadStore();
    store.events = store.events.filter((item) => item.id !== id);
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/seasonal_events?id=eq.${encodeURIComponent(id)}`, {
    method: "DELETE",
    headers: { Prefer: "return=minimal" },
  });
}

// ============================================================
// Announcements & Penguin Letters CRUD (E4)
// ============================================================
export async function listAnnouncements(): Promise<Announcement[]> {
  if (!usingRemote()) return loadStore().announcements;
  return (await supabase("/rest/v1/announcements?select=*&order=starts_at.desc")) as Announcement[];
}

export async function upsertAnnouncement(input: Announcement) {
  integer(input.gift_fish, "附赠鱼干");
  if (input.gift_fish < 0) throw new AdminError("附赠鱼干不能是负数");
  if (!usingRemote()) {
    const store = loadStore();
    const id = input.id || crypto.randomUUID();
    const next = { ...input, id };
    const idx = store.announcements.findIndex((item) => item.id === id);
    if (idx >= 0) store.announcements[idx] = next;
    else store.announcements.unshift(next);
    saveStore(store);
    return;
  }
  const payload = input.id ? input : { ...input, id: crypto.randomUUID() };
  await supabase("/rest/v1/announcements?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(payload),
  });
}

export async function deleteAnnouncement(id: string) {
  if (!usingRemote()) {
    const store = loadStore();
    store.announcements = store.announcements.filter((item) => item.id !== id);
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/announcements?id=eq.${encodeURIComponent(id)}`, {
    method: "DELETE",
    headers: { Prefer: "return=minimal" },
  });
}

// ============================================================
// Admin-Curated Templates CRUD (E4, replaces D4)
// ============================================================
export async function listTemplates(): Promise<CuratedTemplate[]> {
  if (!usingRemote()) return loadStore().templates.slice().sort((a, b) => a.sort_order - b.sort_order);
  return (await supabase("/rest/v1/templates?select=*&order=sort_order.asc")) as CuratedTemplate[];
}

export async function upsertTemplate(input: CuratedTemplate) {
  if (!input.id.trim()) throw new AdminError("模板 ID 不能为空");
  integer(input.sort_order, "排序");
  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.templates.findIndex((item) => item.id === input.id);
    if (idx >= 0) store.templates[idx] = input;
    else store.templates.push(input);
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/templates?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(input),
  });
}

export async function deleteTemplate(id: string) {
  if (!usingRemote()) {
    const store = loadStore();
    store.templates = store.templates.filter((item) => item.id !== id);
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/templates?id=eq.${encodeURIComponent(id)}`, {
    method: "DELETE",
    headers: { Prefer: "return=minimal" },
  });
}

// ============================================================
// Privacy-Safe Analytics Overview (E4)
// ============================================================
export async function loadAnalyticsOverview(): Promise<AnalyticsOverview> {
  const packs = await listPacks();
  const packTitleMap = new Map(packs.map((p) => [p.id, p.title_i18n.zh || p.title_i18n.en || p.slug]));

  if (usingRemote()) {
    try {
      const rpc = (await supabase("/rest/v1/rpc/service_analytics_overview", {
        method: "POST",
        body: "{}",
      })) as {
        total_users?: number;
        pro_users?: number;
        total_fish_circulation?: number;
        total_pack_purchases?: number;
        total_events_7d?: number;
        event_counts?: Array<{ event_name: string; count: number }>;
        ledger_by_reason?: Array<{ reason_type: string; total_delta: number; tx_count: number }>;
        pack_sales?: Array<{ pack_id: string; count: number; total_fish: number }>;
      } | null;

      if (rpc && typeof rpc.total_users === "number") {
        const packSales = (rpc.pack_sales ?? []).map((s) => ({
          pack_id: s.pack_id,
          title: packTitleMap.get(s.pack_id) ?? s.pack_id,
          count: Number(s.count || 0),
          total_fish: Number(s.total_fish || 0),
        }));
        return {
          totalUsers: Number(rpc.total_users || 0),
          proUsers: Number(rpc.pro_users || 0),
          totalFishCirculation: Number(rpc.total_fish_circulation || 0),
          totalPackPurchases: Number(rpc.total_pack_purchases || 0),
          totalEvents7d: Number(rpc.total_events_7d || 0),
          eventCounts: (rpc.event_counts ?? []).map((e) => ({
            event_name: e.event_name,
            count: Number(e.count || 0),
          })),
          ledgerByReason: (rpc.ledger_by_reason ?? []).map((r) => ({
            reason_type: r.reason_type,
            total_delta: Number(r.total_delta || 0),
            tx_count: Number(r.tx_count || 0),
          })),
          packSales,
        };
      }
    } catch {
      // Fallback to full pagination below if migration 0010 RPC is not yet applied
    }
  }

  const packSalesMap = await listPackSales();
  let users: Array<{ is_pro: boolean; fish_balance: number }> = [];
  let ledger: Array<{ reason_type: string; delta: number }> = [];
  let events: AnalyticsEvent[] = [];

  if (!usingRemote()) {
    const store = loadStore();
    users = store.users;
    ledger = store.ledger;
    events = store.analyticsEvents;
  } else {
    const pageSize = 1000;
    const since7d = new Date(Date.now() - 7 * 86400_000).toISOString();

    for (let offset = 0; ; offset += pageSize) {
      const batch = (await supabase(
        `/rest/v1/user_profiles?select=is_pro,fish_balance&order=id.asc&limit=${pageSize}&offset=${offset}`
      )) as Array<{ is_pro: boolean; fish_balance: number }>;
      users.push(...batch);
      if (batch.length < pageSize) break;
    }

    for (let offset = 0; ; offset += pageSize) {
      const batch = (await supabase(
        `/rest/v1/fish_ledger?select=reason_type,delta&order=id.asc&limit=${pageSize}&offset=${offset}`
      )) as Array<{ reason_type: string; delta: number }>;
      ledger.push(...batch);
      if (batch.length < pageSize) break;
    }

    for (let offset = 0; ; offset += pageSize) {
      const batch = (await supabase(
        `/rest/v1/analytics_events?created_at=gte.${encodeURIComponent(since7d)}&select=id,user_id,event_name,properties,app_version,platform,created_at&order=id.asc&limit=${pageSize}&offset=${offset}`
      )) as AnalyticsEvent[];
      events.push(...batch);
      if (batch.length < pageSize) break;
    }
  }

  const eventMap = new Map<string, number>();
  for (const ev of events) {
    eventMap.set(ev.event_name, (eventMap.get(ev.event_name) ?? 0) + 1);
  }

  const ledgerMap = new Map<string, { total_delta: number; tx_count: number }>();
  for (const row of ledger) {
    const cur = ledgerMap.get(row.reason_type) ?? { total_delta: 0, tx_count: 0 };
    cur.total_delta += Number(row.delta || 0);
    cur.tx_count += 1;
    ledgerMap.set(row.reason_type, cur);
  }

  const packSales = Object.values(packSalesMap)
    .map((stat) => ({
      pack_id: stat.pack_id,
      title: packTitleMap.get(stat.pack_id) ?? stat.pack_id,
      count: stat.purchase_count,
      total_fish: stat.total_fish,
    }))
    .sort((a, b) => b.count - a.count);

  return {
    totalUsers: users.length,
    proUsers: users.filter((u) => u.is_pro).length,
    totalFishCirculation: users.reduce((sum, u) => sum + Number(u.fish_balance || 0), 0),
    totalPackPurchases: packSales.reduce((sum, s) => sum + s.count, 0),
    totalEvents7d: events.length,
    eventCounts: Array.from(eventMap.entries())
      .map(([event_name, count]) => ({ event_name, count }))
      .sort((a, b) => b.count - a.count),
    ledgerByReason: Array.from(ledgerMap.entries())
      .map(([reason_type, v]) => ({ reason_type, ...v }))
      .sort((a, b) => Math.abs(b.total_delta) - Math.abs(a.total_delta)),
    packSales,
  };
}

export function readUpload(name: string) {
  const safe = path.basename(name);
  const full = path.join(uploads, safe);
  if (!full.startsWith(uploads) || !fs.existsSync(full)) return null;
  return fs.readFileSync(full);
}
