import fs from "fs";
import path from "path";
import {
  defaultAchievements,
  defaultQuests,
  defaultRewardRules,
  inferAchievementMetric,
  loadStore,
  saveStore,
  usingRemote,
} from "./store";
import {
  ACHIEVEMENT_METRICS,
  AdminError,
  isGachaPoolPrize,
  QUEST_TRIGGER_TYPES,
  SHOP_ITEM_KINDS,
  type AchievementDef,
  type AchievementMetric,
  type AnalyticsEvent,
  type AnalyticsOverview,
  type Announcement,
  type AuditRow,
  type CuratedTemplate,
  type EconomyRules,
  type ItemSalesStat,
  type LedgerRow,
  type Pack,
  type PackSalesStat,
  type Profile,
  type QuestDef,
  type QuestTriggerType,
  type RewardRules,
  type SeasonalEvent,
  type ShopItem,
  type UserOwnedItem,
} from "./types";

const uploads = path.join(process.cwd(), "data", "uploads");
const MAX_UPLOAD_BYTES = 5 * 1024 * 1024;
const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type DetectedImageFormat = {
  mime: "image/png" | "image/jpeg" | "image/webp";
  ext: "png" | "jpg" | "webp";
};

export function detectImageFormat(bytes: Buffer): DetectedImageFormat | null {
  if (
    bytes.length >= 8 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47 &&
    bytes[4] === 0x0d &&
    bytes[5] === 0x0a &&
    bytes[6] === 0x1a &&
    bytes[7] === 0x0a
  ) {
    return { mime: "image/png", ext: "png" };
  }
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return { mime: "image/jpeg", ext: "jpg" };
  }
  if (
    bytes.length >= 12 &&
    bytes.subarray(0, 4).toString("ascii") === "RIFF" &&
    bytes.subarray(8, 12).toString("ascii") === "WEBP"
  ) {
    return { mime: "image/webp", ext: "webp" };
  }
  return null;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requireReason(reason: string) {
  if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的原因");
}

function integer(value: number, label: string) {
  if (!Number.isFinite(value) || !Number.isInteger(value)) {
    throw new AdminError(`${label}必须是整数`);
  }
  return value;
}

function validateTimeWindow(
  startIso: string | null,
  endIso: string | null,
  startLabel: string,
  endLabel: string
) {
  const startMs = startIso ? new Date(startIso).getTime() : null;
  const endMs = endIso ? new Date(endIso).getTime() : null;
  if (startMs !== null && Number.isNaN(startMs)) {
    throw new AdminError(`${startLabel}格式不合法`);
  }
  if (endMs !== null && Number.isNaN(endMs)) {
    throw new AdminError(`${endLabel}格式不合法`);
  }
  if (startMs !== null && endMs !== null && endMs <= startMs) {
    throw new AdminError(`${endLabel}必须晚于${startLabel}`);
  }
}

export function isActiveProUser(user: {
  is_pro: boolean;
  pro_source?: string;
  pro_expires_at: string | null;
}): boolean {
  if (user.pro_source === "lifetime") return true;
  if (!user.is_pro) return false;
  if (!user.pro_expires_at) return true;
  const expMs = new Date(user.pro_expires_at).getTime();
  return !Number.isNaN(expMs) && expMs > Date.now();
}

export function isLifetimeProUser(user: {
  is_pro: boolean;
  pro_source?: string;
  pro_expires_at: string | null;
}): boolean {
  return user.pro_source === "lifetime" || (user.is_pro && !user.pro_expires_at);
}

function sleep(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function isTransientStatus(status: number): boolean {
  return status === 429 || status === 502 || status === 503 || status === 504;
}

async function supabase(
  pathname: string,
  init: RequestInit = {},
  options: { retryable?: boolean; timeoutMs?: number } = {}
) {
  const root = (process.env.SUPABASE_URL || "").trim().replace(/\/$/, "");
  const key = (process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();
  if (!root || !key) {
    throw new AdminError("缺少 Supabase 连接配置");
  }
  const method = (init.method || "GET").toUpperCase();
  const canRetry = Boolean(options.retryable) || method === "GET" || method === "HEAD";
  const maxAttempts = canRetry ? 3 : 1;
  const timeoutMs = options.timeoutMs ?? 10_000;
  const retryDelaysMs = [250, 600];

  let lastError: unknown = null;
  for (let attempt = 0; attempt < maxAttempts; attempt += 1) {
    try {
      const response = await fetch(`${root}${pathname}`, {
        ...init,
        signal: init.signal ?? AbortSignal.timeout(timeoutMs),
        headers: {
          apikey: key,
          Authorization: `Bearer ${key}`,
          "Content-Type": "application/json",
          ...(init.headers || {}),
        },
      });
      const text = await response.text();
      if (!response.ok) {
        if (attempt + 1 < maxAttempts && isTransientStatus(response.status)) {
          await sleep(retryDelaysMs[attempt] ?? 600);
          continue;
        }
        throw new AdminError(text || `请求失败 (${response.status})`);
      }
      return text ? JSON.parse(text) : null;
    } catch (error) {
      if (error instanceof AdminError) {
        throw error;
      }
      lastError = error;
      if (attempt + 1 < maxAttempts) {
        await sleep(retryDelaysMs[attempt] ?? 600);
        continue;
      }
    }
  }
  const detail = lastError instanceof Error ? lastError.message : "网络异常";
  throw new AdminError(`连接 Supabase 失败（${detail}），请稍后重试`);
}

async function getRemoteConfigEntry<T>(
  configKey: string
): Promise<{ exists: boolean; value: T | undefined }> {
  const rows = (await supabase(
    `/rest/v1/app_remote_config?config_key=eq.${encodeURIComponent(configKey)}&select=config_value`
  )) as Array<{ config_value: T }>;
  if (rows.length === 0) {
    return { exists: false, value: undefined };
  }
  return { exists: true, value: rows[0]?.config_value };
}

async function upsertRemoteConfig(configKey: string, value: unknown, description: string) {
  await supabase("/rest/v1/app_remote_config?on_conflict=config_key", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify({ config_key: configKey, config_value: value, description }),
  });
}

// ============================================================
// Sticker Packs + Creator & Sales Stats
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
  integer(input.sort_order, "排序");
  if (input.regular_price_fish < 0 || input.pro_price_fish < 0) throw new AdminError("价格不能是负数");
  validateTimeWindow(input.available_from, input.available_until, "开始上架时间", "结束上架时间");

  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((item) => item.id === input.id);
    if (!pack) throw new AdminError("未找到该贴纸包");
    Object.assign(pack, input, { items: pack.items });
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/sticker_packs?id=eq.${encodeURIComponent(input.id)}`, {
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
  if (!packId.trim()) throw new AdminError("缺少贴纸包 ID");
  if (bytes.byteLength === 0) throw new AdminError("上传文件不能为空");
  if (bytes.byteLength > MAX_UPLOAD_BYTES) throw new AdminError("封面文件大小不能超过 5MB");

  const format = detectImageFormat(bytes);
  if (!format) {
    throw new AdminError("仅支持有效的 PNG、JPEG 或 WebP 图片");
  }

  const baseName =
    filename
      .replace(/\.[a-zA-Z0-9]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "")
      .slice(0, 48) || "cover";
  const stamp = `${packId.slice(0, 8)}-${Date.now()}-${baseName}.${format.ext}`;

  if (usingRemote()) {
    const key = (process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();
    const root = (process.env.SUPABASE_URL || "").trim().replace(/\/$/, "");
    let uploadResponse: Response;
    try {
      uploadResponse = await fetch(`${root}/storage/v1/object/stickers/${stamp}`, {
        method: "POST",
        signal: AbortSignal.timeout(15_000),
        headers: {
          apikey: key,
          Authorization: `Bearer ${key}`,
          "Content-Type": format.mime,
          "x-upsert": "true",
        },
        body: new Uint8Array(bytes),
      });
    } catch (error) {
      const detail = error instanceof Error ? error.message : "网络中断";
      throw new AdminError(`上传至对象存储失败（${detail}）`);
    }
    if (!uploadResponse.ok) {
      throw new AdminError((await uploadResponse.text()) || `上传失败 (${uploadResponse.status})`);
    }
    await supabase(`/rest/v1/sticker_packs?id=eq.${encodeURIComponent(packId)}`, {
      method: "PATCH",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify({
        cover_image_url: `${root}/storage/v1/object/public/stickers/${stamp}`,
      }),
    });
    return;
  }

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
  const store = loadStore();
  const pack = store.packs.find((item) => item.id === packId);
  if (!pack) throw new AdminError("未找到该贴纸包");
  pack.cover_image_url = `/api/uploads/${stamp}`;
  if (pack.items[0]) pack.items[0].thumbnail_url = `/api/uploads/${thumbName}`;
  saveStore(store);
}

// ============================================================
// Shop Items CRUD
// ============================================================
export async function listShopItems(): Promise<ShopItem[]> {
  if (!usingRemote()) return loadStore().shopItems.slice().sort((a, b) => a.sort_order - b.sort_order);
  return (await supabase("/rest/v1/shop_items?select=*&order=sort_order.asc")) as ShopItem[];
}

export async function upsertShopItem(input: ShopItem) {
  if (!input.id.trim()) throw new AdminError("商品 ID 不能为空");
  if (!SHOP_ITEM_KINDS.includes(input.kind)) throw new AdminError("商品分类不合法");
  integer(input.regular_price_fish, "普通价");
  integer(input.pro_price_fish, "Pro 价");
  integer(input.sort_order, "排序");
  if (input.regular_price_fish < 0 || input.pro_price_fish < 0) throw new AdminError("价格不能是负数");
  if (input.sale_price_fish !== null) {
    integer(input.sale_price_fish, "促销价");
    if (input.sale_price_fish < 0) throw new AdminError("促销价不能是负数");
  }
  if (input.sale_until !== null && Number.isNaN(new Date(input.sale_until).getTime())) {
    throw new AdminError("促销截止时间格式不合法");
  }
  if (input.max_owned !== null) {
    integer(input.max_owned, "持有上限");
    if (input.max_owned < 1) throw new AdminError("持有上限至少为 1");
  }
  if (
    isGachaPoolPrize(input) &&
    input.is_available &&
    (input.regular_price_fish <= 0 ||
      input.pro_price_fish <= 0 ||
      (input.sale_price_fish !== null && input.sale_price_fish <= 0))
  ) {
    throw new AdminError("扭蛋奖池专属物品不可按 0 小鱼干直接上架普通商店");
  }

  let parsedMetadata: unknown;
  try {
    parsedMetadata = JSON.parse(input.metadata_json || "{}");
  } catch {
    throw new AdminError("metadata_json 必须是合法的 JSON 对象");
  }
  if (!isPlainObject(parsedMetadata)) {
    throw new AdminError("metadata_json 必须是 JSON 对象（例如 {}），不能为数组或原始值");
  }
  const normalizedInput: ShopItem = {
    ...input,
    metadata_json: JSON.stringify(parsedMetadata),
  };

  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.shopItems.findIndex((item) => item.id === normalizedInput.id);
    if (idx >= 0) store.shopItems[idx] = normalizedInput;
    else store.shopItems.push(normalizedInput);
    saveStore(store);
    return;
  }

  await supabase("/rest/v1/shop_items?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(normalizedInput),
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
export async function searchUser(query: string): Promise<{
  user: Profile;
  items: UserOwnedItem[];
  ledger: LedgerRow[];
  audit: AuditRow[];
} | null> {
  const q = query.trim();
  if (!q || !/[a-zA-Z0-9]/.test(q)) return null;
  const isUuidQuery = UUID_PATTERN.test(q);

  if (!usingRemote()) {
    const store = loadStore();
    const lower = q.toLowerCase();
    const user = store.users.find(
      (item) =>
        item.id.toLowerCase() === lower ||
        item.display_code.toLowerCase() === lower ||
        item.revenuecat_app_user_id === q
    );
    if (!user) return null;
    const ownedItems = (store.userItems?.[user.id] ?? []).filter((row) => row.quantity > 0);
    return {
      user,
      items: ownedItems,
      ledger: store.ledger.filter((row) => row.user_id === user.id).slice().reverse(),
      audit: store.audit.filter((row) => row.target_user_id === user.id).slice().reverse(),
    };
  }

  const encodedExact = encodeURIComponent(q);
  let rows: Array<Record<string, unknown>> = [];
  if (isUuidQuery) {
    rows = (await supabase(`/rest/v1/user_profiles?id=eq.${encodedExact}&limit=1`)) as Array<
      Record<string, unknown>
    >;
  }
  if (!rows[0]) {
    const escapedIlike = q.replace(/[\\%_]/g, "\\$&").replace(/\*/g, "");
    if (escapedIlike) {
      rows = (await supabase(
        `/rest/v1/user_profiles?display_code=ilike.${encodeURIComponent(escapedIlike)}&limit=1`
      )) as Array<Record<string, unknown>>;
    }
  }
  if (!rows[0]) {
    rows = (await supabase(
      `/rest/v1/user_profiles?revenuecat_app_user_id=eq.${encodedExact}&limit=1`
    )) as Array<Record<string, unknown>>;
  }

  const row = rows[0];
  if (!row) return null;
  const id = String(row.id);
  const encodedId = encodeURIComponent(id);

  const [inventory, userItems, ledger, audit] = await Promise.all([
    supabase(`/rest/v1/user_inventory?user_id=eq.${encodedId}&select=pack_id`) as Promise<
      Array<{ pack_id: string }>
    >,
    supabase(
      `/rest/v1/user_items?user_id=eq.${encodedId}&quantity=gt.0&select=item_id,quantity,updated_at&order=updated_at.desc`
    ) as Promise<UserOwnedItem[]>,
    supabase(
      `/rest/v1/fish_ledger?user_id=eq.${encodedId}&select=id,user_id,delta,balance_after,reason_type,ref_id,note,created_at&order=created_at.desc&limit=50`
    ) as Promise<LedgerRow[]>,
    supabase(
      `/rest/v1/admin_audit_logs?target_user_id=eq.${encodedId}&select=id,admin_email,target_user_id,action_type,payload,created_at&order=created_at.desc&limit=30`
    ) as Promise<Array<AuditRow & { payload?: { note?: string; delta?: number; days?: number; pack_id?: string } }>>,
  ]);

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
    items: userItems.map((item) => ({
      item_id: String(item.item_id),
      quantity: Number(item.quantity || 0),
      updated_at: item.updated_at,
    })),
    ledger,
    audit: audit.map((item) => {
      const note = item.payload?.note || item.note || "";
      const extra =
        typeof item.payload?.delta === "number"
          ? ` (${item.payload.delta > 0 ? `+${item.payload.delta}` : item.payload.delta} 小鱼干)`
          : typeof item.payload?.days === "number"
            ? ` (+${item.payload.days} 天)`
            : item.payload?.pack_id
              ? ` (${item.payload.pack_id})`
              : "";
      return {
        id: item.id,
        admin_email: item.admin_email,
        target_user_id: item.target_user_id,
        action_type: item.action_type,
        note: `${note}${extra}`.trim(),
        created_at: item.created_at,
      };
    }),
  };
}

export async function adjustFish(userId: string, delta: number, reason: string, actorEmail: string) {
  requireReason(reason);
  integer(delta, "鱼干变动");
  if (delta === 0) throw new AdminError("变动不能为 0");
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("未找到该用户");
    const next = user.fish_balance + delta;
    if (next < 0) throw new AdminError("调整后余额不能为负数");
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
      admin_email: actorEmail,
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
      p_admin_email: actorEmail,
    }),
  });
}

export async function grantPack(userId: string, packId: string, reason: string, actorEmail: string) {
  requireReason(reason);
  if (!packId.trim()) throw new AdminError("请选择贴纸包");
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("未找到该用户");
    if (!store.packs.some((pack) => pack.id === packId)) throw new AdminError("未找到该贴纸包");
    if (!user.owned_pack_ids.includes(packId)) user.owned_pack_ids.push(packId);
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: actorEmail,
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
      p_admin_email: actorEmail,
    }),
  });
}

export async function grantPro(userId: string, days: number, reason: string, actorEmail: string) {
  requireReason(reason);
  integer(days, "天数");
  if (days < 1 || days > 366) throw new AdminError("限时 Pro 天数须在 1 到 366 天之间");

  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("未找到该用户");
    if (isLifetimeProUser(user)) {
      throw new AdminError("该用户已是永久 Pro 会员，不可覆写为限时会员");
    }
    const start = user.pro_expires_at ? new Date(user.pro_expires_at) : new Date();
    const base = start.getTime() > Date.now() ? start : new Date();
    base.setUTCDate(base.getUTCDate() + days);
    user.is_pro = true;
    user.pro_source = "admin_grant";
    user.pro_expires_at = base.toISOString();
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: actorEmail,
      target_user_id: userId,
      action_type: "grant_pro_temp",
      note: reason.trim(),
      created_at: new Date().toISOString(),
    });
    saveStore(store);
    return;
  }

  const targetRows = (await supabase(
    `/rest/v1/user_profiles?id=eq.${encodeURIComponent(userId)}&select=id,is_pro,pro_source,pro_expires_at&limit=1`
  )) as Array<{
    id: string;
    is_pro: boolean;
    pro_source: string | null;
    pro_expires_at: string | null;
  }>;
  const target = targetRows[0];
  if (!target) throw new AdminError("未找到该用户");
  if (
    isLifetimeProUser({
      is_pro: Boolean(target.is_pro),
      pro_source: String(target.pro_source || "none"),
      pro_expires_at: target.pro_expires_at ?? null,
    })
  ) {
    throw new AdminError("该用户已是永久 Pro 会员，不可覆写为限时会员");
  }

  await supabase("/rest/v1/rpc/service_grant_pro", {
    method: "POST",
    body: JSON.stringify({
      p_user_id: userId,
      p_days: days,
      p_note: reason.trim(),
      p_admin_email: actorEmail,
    }),
  });
}

// ============================================================
// Economy & Reward Rules
// ============================================================
export async function loadRules(): Promise<EconomyRules> {
  if (!usingRemote()) return loadStore().rules;
  const entry = await getRemoteConfigEntry<EconomyRules>("economy_rules");
  if (!entry.exists || !entry.value) throw new AdminError("尚未初始化经济规则");
  return entry.value;
}

export async function saveRules(rules: EconomyRules) {
  const integerKeys: Array<{
    key:
      | "welcome_bonus_fish"
      | "daily_first_journal_fish"
      | "extra_journal_fish"
      | "daily_journal_fish_cap"
      | "streak_7_bonus_fish";
    label: string;
  }> = [
    { key: "welcome_bonus_fish", label: "新手赠送" },
    { key: "daily_first_journal_fish", label: "当天第一篇" },
    { key: "extra_journal_fish", label: "额外一篇" },
    { key: "daily_journal_fish_cap", label: "每日写作上限" },
    { key: "streak_7_bonus_fish", label: "连续 7 天奖励" },
  ];
  for (const item of integerKeys) {
    const val = rules[item.key];
    integer(val, item.label);
    if (val < 0) throw new AdminError(`${item.label}不能为负数`);
  }
  if (rules.pro_daily_journal_fish_cap !== undefined) {
    integer(rules.pro_daily_journal_fish_cap, "Pro 每日写作上限");
    if (rules.pro_daily_journal_fish_cap < 0) throw new AdminError("Pro 每日写作上限不能为负数");
  }
  if (rules.quick_checkin_fish !== undefined) {
    integer(rules.quick_checkin_fish, "轻打卡奖励");
    if (rules.quick_checkin_fish < 0) throw new AdminError("轻打卡奖励不能为负数");
  }
  if (!Number.isFinite(rules.pro_fish_multiplier) || rules.pro_fish_multiplier < 1) {
    throw new AdminError("Pro 倍率必须为不小于 1 的数值");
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
  const entry = await getRemoteConfigEntry<RewardRules>("reward_rules");
  return {
    ...defaultRewardRules,
    ...(entry.exists && isPlainObject(entry.value) ? entry.value : {}),
  };
}

export async function saveRewardRules(rewardRules: RewardRules) {
  for (const [reason, rule] of Object.entries(rewardRules)) {
    if (!/^[a-z0-9_]+$/.test(reason)) {
      throw new AdminError(`奖励规则键名 "${reason}" 仅允许小写字母、数字和下划线`);
    }
    integer(rule.amount, `${reason} 单次奖励`);
    integer(rule.daily_cap, `${reason} 每日上限`);
    if (rule.amount < 0 || rule.daily_cap < 0) throw new AdminError(`${reason} 奖励数值不能为负数`);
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
// Quests & Achievements
// ============================================================
export async function loadQuests(): Promise<QuestDef[]> {
  if (!usingRemote()) return loadStore().quests;
  const entry = await getRemoteConfigEntry<QuestDef[]>("quest_definitions");
  if (entry.exists && Array.isArray(entry.value)) {
    return entry.value;
  }
  return defaultQuests;
}

export async function saveQuests(quests: QuestDef[]) {
  for (const q of quests) {
    if (!q.id.trim()) throw new AdminError("任务 ID 不能为空");
    if (!QUEST_TRIGGER_TYPES.includes(q.trigger_type as QuestTriggerType)) {
      throw new AdminError(`不支持的任务触发类型：${q.trigger_type}`);
    }
    integer(q.target_count, "目标次数");
    integer(q.reward_fish, "奖励小鱼干");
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
  const entry = await getRemoteConfigEntry<Array<Omit<AchievementDef, "metric"> & { metric?: string }>>(
    "achievement_definitions"
  );
  const source = entry.exists && Array.isArray(entry.value) ? entry.value : defaultAchievements;
  return source.map((a) => ({
    ...a,
    metric: inferAchievementMetric(a.id, a.metric),
  }));
}

export async function saveAchievements(achievements: AchievementDef[]) {
  for (const a of achievements) {
    if (!a.id.trim()) throw new AdminError("成就 ID 不能为空");
    if (!ACHIEVEMENT_METRICS.includes(a.metric as AchievementMetric)) {
      throw new AdminError(`不支持的成就统计维度：${a.metric}`);
    }
    integer(a.threshold, "达成阈值");
    integer(a.reward_fish, "奖励小鱼干");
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
// Seasonal Events CRUD
// ============================================================
function validateEventTiers(tiers: unknown[]): Array<Record<string, unknown>> {
  if (!Array.isArray(tiers)) {
    throw new AdminError("奖励阶梯 tiers 必须是 JSON 数组");
  }
  const seenTiers = new Set<number>();
  return tiers.map((raw, index) => {
    if (!isPlainObject(raw)) {
      throw new AdminError(`tiers 第 ${index + 1} 项必须是 JSON 对象`);
    }
    const tier = Number(raw.tier);
    const pointsRequired = Number(raw.points_required);
    if (!Number.isInteger(tier) || tier < 1) {
      throw new AdminError(`tiers 第 ${index + 1} 项的 tier 必须为正整数`);
    }
    if (seenTiers.has(tier)) {
      throw new AdminError(`tiers 存在重复的阶梯序号 tier=${tier}`);
    }
    seenTiers.add(tier);
    if (!Number.isInteger(pointsRequired) || pointsRequired < 0) {
      throw new AdminError(`tiers 第 ${index + 1} 项的 points_required 必须为非负整数`);
    }
    if (raw.free_reward_fish !== undefined && raw.free_reward_fish !== null) {
      const f = Number(raw.free_reward_fish);
      if (!Number.isInteger(f) || f < 0) {
        throw new AdminError(`tiers 第 ${index + 1} 项的 free_reward_fish 必须为非负整数`);
      }
    }
    if (raw.pro_reward_fish !== undefined && raw.pro_reward_fish !== null) {
      const p = Number(raw.pro_reward_fish);
      if (!Number.isInteger(p) || p < 0) {
        throw new AdminError(`tiers 第 ${index + 1} 项的 pro_reward_fish 必须为非负整数`);
      }
    }
    if (
      raw.free_reward_item_id !== undefined &&
      raw.free_reward_item_id !== null &&
      typeof raw.free_reward_item_id !== "string"
    ) {
      throw new AdminError(`tiers 第 ${index + 1} 项的 free_reward_item_id 必须为字符串或 null`);
    }
    if (
      raw.pro_reward_item_id !== undefined &&
      raw.pro_reward_item_id !== null &&
      typeof raw.pro_reward_item_id !== "string"
    ) {
      throw new AdminError(`tiers 第 ${index + 1} 项的 pro_reward_item_id 必须为字符串或 null`);
    }
    return raw;
  });
}

export async function listEvents(): Promise<SeasonalEvent[]> {
  if (!usingRemote()) return loadStore().events;
  return (await supabase("/rest/v1/seasonal_events?select=*&order=available_from.desc")) as SeasonalEvent[];
}

export async function upsertEvent(input: SeasonalEvent) {
  if (!input.id.trim() || !input.slug.trim()) throw new AdminError("活动 ID 和 Slug 不能为空");
  validateTimeWindow(input.available_from, input.available_until, "开始时间", "结束时间");
  const validatedTiers = validateEventTiers(input.tiers);
  const payload: SeasonalEvent = { ...input, tiers: validatedTiers };

  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.events.findIndex((item) => item.id === payload.id);
    if (idx >= 0) store.events[idx] = payload;
    else store.events.push(payload);
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/seasonal_events?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(payload),
  });
}

export async function deleteEvent(id: string) {
  if (!id.trim()) throw new AdminError("缺少活动 ID");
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
// Announcements & Penguin Letters CRUD
// ============================================================
export async function listAnnouncements(): Promise<Announcement[]> {
  if (!usingRemote()) return loadStore().announcements;
  return (await supabase("/rest/v1/announcements?select=*&order=starts_at.desc")) as Announcement[];
}

export async function upsertAnnouncement(input: Announcement) {
  integer(input.gift_fish, "附赠小鱼干");
  if (input.gift_fish < 0) throw new AdminError("附赠小鱼干不能是负数");
  validateTimeWindow(input.starts_at, input.ends_at, "开始时间", "结束时间");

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
  if (!id.trim()) throw new AdminError("缺少公告 ID");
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
// Admin-Curated Templates CRUD
// ============================================================
function validateCanvasDocument(raw: unknown): Record<string, unknown> {
  if (!isPlainObject(raw)) {
    throw new AdminError("canvas_json 必须是合法的 CanvasDocument JSON 对象");
  }
  const version = raw.version;
  const width = raw.canvasReferenceWidth;
  const items = raw.items;
  if (typeof version !== "number" || !Number.isInteger(version) || version < 1) {
    throw new AdminError("canvas_json.version 必须为不小于 1 的整数");
  }
  if (typeof width !== "number" || !Number.isFinite(width) || width <= 0) {
    throw new AdminError("canvas_json.canvasReferenceWidth 必须为大于 0 的数字（标准值 390）");
  }
  if (!Array.isArray(items)) {
    throw new AdminError("canvas_json.items 必须为数组");
  }

  const normalizedItems = items.map((entry, idx) => {
    if (!isPlainObject(entry)) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项必须是对象`);
    }
    if (typeof entry.id !== "string" || !entry.id.trim()) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项缺少有效字符串 id`);
    }
    if (typeof entry.type !== "string" || !entry.type.trim()) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项缺少有效字符串 type`);
    }
    if (typeof entry.x !== "number" || !Number.isFinite(entry.x)) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项的 x 必须为数字`);
    }
    if (typeof entry.y !== "number" || !Number.isFinite(entry.y)) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项的 y 必须为数字`);
    }
    if (typeof entry.widthRatio !== "number" || !Number.isFinite(entry.widthRatio) || entry.widthRatio <= 0) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项的 widthRatio 必须为大于 0 的数字`);
    }
    const rotationDeg = entry.rotationDeg === undefined ? 0 : entry.rotationDeg;
    if (typeof rotationDeg !== "number" || !Number.isFinite(rotationDeg)) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项的 rotationDeg 必须为数字`);
    }
    const zIndex = entry.zIndex === undefined ? idx : entry.zIndex;
    if (typeof zIndex !== "number" || !Number.isInteger(zIndex)) {
      throw new AdminError(`canvas_json.items 第 ${idx + 1} 项的 zIndex 必须为整数`);
    }
    return {
      ...entry,
      rotationDeg,
      zIndex,
    };
  });

  return {
    ...raw,
    version,
    canvasReferenceWidth: width,
    items: normalizedItems,
  };
}

export async function listTemplates(): Promise<CuratedTemplate[]> {
  if (!usingRemote()) return loadStore().templates.slice().sort((a, b) => a.sort_order - b.sort_order);
  return (await supabase("/rest/v1/templates?select=*&order=sort_order.asc")) as CuratedTemplate[];
}

export async function upsertTemplate(input: CuratedTemplate) {
  if (!input.id.trim()) throw new AdminError("模板 ID 不能为空");
  integer(input.sort_order, "排序");
  const validatedCanvas = validateCanvasDocument(input.canvas_json);
  const payload: CuratedTemplate = {
    ...input,
    canvas_json: validatedCanvas,
  };

  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.templates.findIndex((item) => item.id === payload.id);
    if (idx >= 0) store.templates[idx] = payload;
    else store.templates.push(payload);
    saveStore(store);
    return;
  }
  await supabase("/rest/v1/templates?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(payload),
  });
}

export async function deleteTemplate(id: string) {
  if (!id.trim()) throw new AdminError("缺少模板 ID");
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
// Privacy-Safe Analytics Overview
// ============================================================
async function collectItemAndGachaStats(
  shopItems: ShopItem[],
  ledgerByReason: Array<{ reason_type: string; total_delta: number; tx_count: number }>
): Promise<{
  itemSales: ItemSalesStat[];
  totalItemPurchases: number;
  totalItemFishSpent: number;
  gachaStats: AnalyticsOverview["gachaStats"];
}> {
  const itemMeta = new Map(shopItems.map((item) => [item.id, item]));
  const statMap = new Map<string, ItemSalesStat>();

  function ensureStat(itemId: string): ItemSalesStat {
    const existing = statMap.get(itemId);
    if (existing) return existing;
    const def = itemMeta.get(itemId);
    const kind = def?.kind ?? (itemId.startsWith("gacha_") ? "gacha" : "decor");
    const created: ItemSalesStat = {
      item_id: itemId,
      title: def?.title_i18n.zh || def?.title_i18n.en || itemId,
      kind,
      is_gacha_prize: isGachaPoolPrize({ id: itemId, kind }),
      owned_users: 0,
      total_quantity: 0,
      purchase_count: 0,
      total_fish: 0,
    };
    statMap.set(itemId, created);
    return created;
  }

  let gachaPrizesIssued = 0;

  if (!usingRemote()) {
    const store = loadStore();
    for (const rows of Object.values(store.userItems ?? {})) {
      for (const row of rows) {
        if (row.quantity <= 0) continue;
        const stat = ensureStat(row.item_id);
        stat.owned_users += 1;
        stat.total_quantity += row.quantity;
        if (stat.is_gacha_prize) {
          gachaPrizesIssued += row.quantity;
        }
      }
    }
    for (const row of store.ledger) {
      if (row.reason_type === "item_purchase" && row.ref_id) {
        const stat = ensureStat(row.ref_id);
        stat.purchase_count += 1;
        stat.total_fish += Math.abs(row.delta);
      }
    }
  } else {
    const pageSize = 1000;
    for (let offset = 0; ; offset += pageSize) {
      const batch = (await supabase(
        `/rest/v1/user_items?quantity=gt.0&select=item_id,quantity&order=id.asc&limit=${pageSize}&offset=${offset}`
      )) as Array<{ item_id: string; quantity: number }>;
      for (const row of batch) {
        const qty = Number(row.quantity || 0);
        if (qty <= 0) continue;
        const stat = ensureStat(row.item_id);
        stat.owned_users += 1;
        stat.total_quantity += qty;
        if (stat.is_gacha_prize) {
          gachaPrizesIssued += qty;
        }
      }
      if (batch.length < pageSize) break;
    }

    for (let offset = 0; ; offset += pageSize) {
      const batch = (await supabase(
        `/rest/v1/fish_ledger?reason_type=eq.item_purchase&select=ref_id,delta&order=id.asc&limit=${pageSize}&offset=${offset}`
      )) as Array<{ ref_id: string | null; delta: number }>;
      for (const row of batch) {
        if (!row.ref_id) continue;
        const stat = ensureStat(row.ref_id);
        stat.purchase_count += 1;
        stat.total_fish += Math.abs(Number(row.delta || 0));
      }
      if (batch.length < pageSize) break;
    }
  }

  const gachaPullRow = ledgerByReason.find((r) => r.reason_type === "gacha_pull");
  const gachaRefundRow = ledgerByReason.find((r) => r.reason_type === "gacha_refund");
  const itemPurchaseRow = ledgerByReason.find((r) => r.reason_type === "item_purchase");

  const pullCount = gachaPullRow?.tx_count ?? 0;
  const grossFishSpent = Math.abs(gachaPullRow?.total_delta ?? 0);
  const refundCount = gachaRefundRow?.tx_count ?? 0;
  const refundFish = Math.max(0, gachaRefundRow?.total_delta ?? 0);

  const itemSales = Array.from(statMap.values()).sort((a, b) => {
    if (b.total_fish !== a.total_fish) return b.total_fish - a.total_fish;
    if (b.purchase_count !== a.purchase_count) return b.purchase_count - a.purchase_count;
    return b.total_quantity - a.total_quantity;
  });

  return {
    itemSales,
    totalItemPurchases:
      itemPurchaseRow?.tx_count ?? itemSales.reduce((sum, s) => sum + s.purchase_count, 0),
    totalItemFishSpent:
      Math.abs(itemPurchaseRow?.total_delta ?? 0) ||
      itemSales.reduce((sum, s) => sum + s.total_fish, 0),
    gachaStats: {
      pullCount,
      grossFishSpent,
      refundCount,
      refundFish,
      netFishSpent: Math.max(0, grossFishSpent - refundFish),
      totalPrizesIssued: gachaPrizesIssued,
    },
  };
}

export async function loadAnalyticsOverview(): Promise<AnalyticsOverview> {
  const [packs, shopItems] = await Promise.all([listPacks(), listShopItems()]);
  const packTitleMap = new Map(packs.map((p) => [p.id, p.title_i18n.zh || p.title_i18n.en || p.slug]));

  if (usingRemote()) {
    try {
      const rpc = (await supabase(
        "/rest/v1/rpc/service_analytics_overview",
        {
          method: "POST",
          body: "{}",
        },
        { retryable: true }
      )) as {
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
        const ledgerByReason = (rpc.ledger_by_reason ?? []).map((r) => ({
          reason_type: r.reason_type,
          total_delta: Number(r.total_delta || 0),
          tx_count: Number(r.tx_count || 0),
        }));
        const packSales = (rpc.pack_sales ?? []).map((s) => ({
          pack_id: s.pack_id,
          title: packTitleMap.get(s.pack_id) ?? s.pack_id,
          count: Number(s.count || 0),
          total_fish: Number(s.total_fish || 0),
        }));
        const extra = await collectItemAndGachaStats(shopItems, ledgerByReason);
        return {
          totalUsers: Number(rpc.total_users || 0),
          proUsers: Number(rpc.pro_users || 0),
          totalFishCirculation: Number(rpc.total_fish_circulation || 0),
          totalPackPurchases: Number(rpc.total_pack_purchases || 0),
          totalItemPurchases: extra.totalItemPurchases,
          totalItemFishSpent: extra.totalItemFishSpent,
          totalEvents7d: Number(rpc.total_events_7d || 0),
          eventCounts: (rpc.event_counts ?? []).map((e) => ({
            event_name: e.event_name,
            count: Number(e.count || 0),
          })),
          ledgerByReason,
          packSales,
          itemSales: extra.itemSales,
          gachaStats: extra.gachaStats,
        };
      }
    } catch {
      // Fallback to direct queries if RPC is unavailable
    }
  }

  const packSalesMap = await listPackSales();
  let users: Array<{ is_pro: boolean; pro_source?: string; pro_expires_at: string | null; fish_balance: number }> = [];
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
        `/rest/v1/user_profiles?select=is_pro,pro_source,pro_expires_at,fish_balance&order=id.asc&limit=${pageSize}&offset=${offset}`
      )) as Array<{ is_pro: boolean; pro_source?: string; pro_expires_at: string | null; fish_balance: number }>;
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

  const ledgerByReason = Array.from(ledgerMap.entries())
    .map(([reason_type, v]) => ({ reason_type, ...v }))
    .sort((a, b) => Math.abs(b.total_delta) - Math.abs(a.total_delta));

  const packSales = Object.values(packSalesMap)
    .map((stat) => ({
      pack_id: stat.pack_id,
      title: packTitleMap.get(stat.pack_id) ?? stat.pack_id,
      count: stat.purchase_count,
      total_fish: stat.total_fish,
    }))
    .sort((a, b) => b.count - a.count);

  const extra = await collectItemAndGachaStats(shopItems, ledgerByReason);

  return {
    totalUsers: users.length,
    proUsers: users.filter((u) => isActiveProUser(u)).length,
    totalFishCirculation: users.reduce((sum, u) => sum + Number(u.fish_balance || 0), 0),
    totalPackPurchases: packSales.reduce((sum, s) => sum + s.count, 0),
    totalItemPurchases: extra.totalItemPurchases,
    totalItemFishSpent: extra.totalItemFishSpent,
    totalEvents7d: events.length,
    eventCounts: Array.from(eventMap.entries())
      .map(([event_name, count]) => ({ event_name, count }))
      .sort((a, b) => b.count - a.count),
    ledgerByReason,
    packSales,
    itemSales: extra.itemSales,
    gachaStats: extra.gachaStats,
  };
}

export function readUpload(name: string) {
  const safe = path.basename(name);
  const full = path.join(uploads, safe);
  if (!full.startsWith(uploads) || !fs.existsSync(full)) return null;
  return fs.readFileSync(full);
}
