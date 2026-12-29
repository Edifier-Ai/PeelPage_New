import crypto from "crypto";
import fs from "fs";
import path from "path";
import {
  defaultAchievements,
  defaultClientOpsConfig,
  defaultPaywallConfig,
  defaultQuests,
  defaultRewardRules,
  getUploadsDir,
  inferAchievementMetric,
  loadStore,
  saveStore,
  usingRemote,
} from "./store";
import {
  ACHIEVEMENT_METRICS,
  AdminError,
  ANNOUNCEMENT_KINDS,
  isGachaPoolPrize,
  PACK_CATEGORIES,
  PACK_STATUSES,
  QUEST_TRIGGER_TYPES,
  SHOP_ITEM_KINDS,
  type AchievementDef,
  type AchievementMetric,
  type AdReportRow,
  type AnalyticsEvent,
  type AnalyticsOverview,
  type Announcement,
  type AuditRow,
  type ClientOpsConfig,
  type CuratedTemplate,
  type EconomyRules,
  type ItemSalesStat,
  type LedgerRow,
  type LinkedAliasRow,
  type Pack,
  type PackCategory,
  type PackSalesStat,
  type PackStatus,
  type PaywallConfig,
  type Profile,
  type QuestDef,
  type QuestTriggerType,
  type ReportStatus,
  type RewardRules,
  type SeasonalEvent,
  type ShopItem,
  type StickerItem,
  type StoreReceiptRow,
  type UserOwnedItem,
  type UserReportRow,
} from "./types";

export const MAX_UPLOAD_BYTES = 5 * 1024 * 1024;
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
  if (reason.trim().length < 2) {
    throw new AdminError("请填写至少两个字的原因", { retryableIdempotency: true });
  }
}

function integer(value: number, label: string) {
  if (!Number.isFinite(value) || !Number.isInteger(value)) {
    throw new AdminError(`${label}必须是整数`, { retryableIdempotency: true });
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
    throw new AdminError(`${startLabel}格式不合法`, { retryableIdempotency: true });
  }
  if (endMs !== null && Number.isNaN(endMs)) {
    throw new AdminError(`${endLabel}格式不合法`, { retryableIdempotency: true });
  }
  if (startMs !== null && endMs !== null && endMs <= startMs) {
    throw new AdminError(`${endLabel}必须晚于${startLabel}`, { retryableIdempotency: true });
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

function hasControlOrWhitespaceChar(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return /\s/.test(value);
}

export function validateOptionalHttpUrl(rawUrl: string | null | undefined, label: string): string {
  const trimmed = (rawUrl || "").trim();
  if (!trimmed) return "";
  if (hasControlOrWhitespaceChar(trimmed)) {
    throw new AdminError(`${label}不能包含控制字符或空白字符`);
  }
  let parsed: URL;
  try {
    parsed = new URL(trimmed);
  } catch {
    throw new AdminError(`${label}必须是合法的 http:// 或 https:// 链接`);
  }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    throw new AdminError(`${label}仅支持 http:// 或 https:// 协议`);
  }
  return trimmed;
}

const POSTGRES_ERROR_MESSAGES: Record<string, string> = {
  "23505": "操作冲突：记录或唯一标识已存在",
  "23503": "关联数据约束拦截：目标不存在或仍被其他数据引用",
  "23514": "提交的数据不符合业务校验规则",
  "22P02": "提交的参数格式不正确",
  "42501": "服务端权限不足，无法执行该操作",
  PGRST116: "未找到匹配的记录",
};

export function sanitizeSupabaseError(
  status: number,
  rawBody: string,
  context: "postgrest" | "storage" = "postgrest"
): string {
  if (rawBody) {
    try {
      const parsed = JSON.parse(rawBody) as { code?: unknown };
      if (
        parsed &&
        typeof parsed.code === "string" &&
        Object.hasOwn(POSTGRES_ERROR_MESSAGES, parsed.code)
      ) {
        return POSTGRES_ERROR_MESSAGES[parsed.code];
      }
    } catch {
      // Non-JSON upstream error body; fall through to status-based safe message.
    }
  }

  switch (status) {
    case 400:
      return context === "storage"
        ? "上传文件参数无效，请检查后重试"
        : "请求参数有误，请检查填写内容";
    case 401:
      return "数据库认证失败，请检查服务端密钥配置";
    case 403:
      return "权限不足，操作已被拒绝";
    case 404:
      return context === "storage"
        ? "存储空间或目标文件不存在"
        : "未找到请求的资源";
    case 409:
      return "资源冲突，记录已存在或状态已变更";
    case 413:
      return "上传文件超过服务端大小限制";
    case 422:
      return "数据校验未通过，请检查输入格式";
    case 429:
      return "请求过于频繁，请稍后重试";
    default:
      if (status >= 500) {
        return context === "storage"
          ? "对象存储服务暂时不可用，请稍后重试"
          : "数据库服务暂时不可用，请稍后重试";
      }
      return context === "storage"
        ? "文件上传失败，请稍后重试"
        : "服务请求失败，请稍后重试";
  }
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
        throw new AdminError(sanitizeSupabaseError(response.status, text, "postgrest"));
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
  const timedOut =
    lastError instanceof Error &&
    (lastError.name === "TimeoutError" || lastError.name === "AbortError");
  throw new AdminError(timedOut ? "连接 Supabase 超时，请稍后重试" : "连接 Supabase 失败，请稍后重试");
}

type RpcNumeric = number | string;

type AnalyticsOverviewRpcResponse = {
  total_users?: RpcNumeric;
  pro_users?: RpcNumeric;
  total_fish_circulation?: RpcNumeric;
  total_pack_purchases?: RpcNumeric;
  total_item_purchases?: RpcNumeric;
  total_gacha_pulls?: RpcNumeric;
  total_events_7d?: RpcNumeric;
  total_item_fish_spent?: RpcNumeric;
  total_gacha_prizes_issued?: RpcNumeric;
  event_counts?: Array<{ event_name: string; count: RpcNumeric }> | null;
  ledger_by_reason?: Array<{
    reason_type: string;
    total_delta: RpcNumeric;
    tx_count: RpcNumeric;
  }> | null;
  pack_sales?: Array<{ pack_id: string; count: RpcNumeric; total_fish: RpcNumeric }> | null;
  item_sales?: Array<{
    item_id: string | null;
    count: RpcNumeric;
    total_fish: RpcNumeric;
    owned_users?: RpcNumeric;
    total_quantity?: RpcNumeric;
  }> | null;
};

export function parseOptionalFiniteNumber(value: unknown): number | null {
  if (typeof value === "number") {
    return Number.isFinite(value) ? value : null;
  }
  if (typeof value === "string") {
    const trimmed = value.trim();
    if (!trimmed) return null;
    const parsed = Number(trimmed);
    return Number.isFinite(parsed) ? parsed : null;
  }
  return null;
}

export function toFiniteNumber(value: unknown, fallback = 0): number {
  const parsed = parseOptionalFiniteNumber(value);
  return parsed === null ? fallback : parsed;
}

async function fetchAnalyticsOverviewRpc(): Promise<AnalyticsOverviewRpcResponse | null> {
  return (await supabase(
    "/rest/v1/rpc/service_analytics_overview",
    {
      method: "POST",
      body: "{}",
    },
    { retryable: true }
  )) as AnalyticsOverviewRpcResponse | null;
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
    sale_price_fish: row.sale_price_fish ?? null,
    sale_until: row.sale_until ?? null,
    asset_version: row.asset_version ?? 1,
    available_from: row.available_from ?? null,
    available_until: row.available_until ?? null,
    author_name: row.author_name || "",
    author_url: row.author_url || "",
    items: (row.sticker_items || row.items || []).slice().sort((a, b) => a.sort_order - b.sort_order),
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
  const rpc = await fetchAnalyticsOverviewRpc();
  for (const row of Array.isArray(rpc?.pack_sales) ? rpc.pack_sales : []) {
    if (!row || typeof row.pack_id !== "string" || !row.pack_id.trim()) continue;
    stats[row.pack_id] = {
      pack_id: row.pack_id,
      purchase_count: toFiniteNumber(row.count),
      total_fish: toFiniteNumber(row.total_fish),
    };
  }
  return stats;
}

const SLUG_OR_KEY_PATTERN = /^[a-z0-9][a-z0-9_-]{1,79}$/;

function validatePackInput(input: Omit<Pack, "id" | "items"> & { id?: string }) {
  const slug = input.slug.trim();
  if (!SLUG_OR_KEY_PATTERN.test(slug)) {
    throw new AdminError("Slug 须由 2-80 位小写字母、数字、下划线或连字符组成");
  }
  if (!PACK_CATEGORIES.includes(input.category as PackCategory)) {
    throw new AdminError("贴纸包分类不合法");
  }
  integer(input.regular_price_fish, "普通价");
  integer(input.pro_price_fish, "Pro 价");
  integer(input.sort_order, "排序");
  if (input.regular_price_fish < 0 || input.pro_price_fish < 0) throw new AdminError("价格不能是负数");
  const salePrice = input.sale_price_fish ?? null;
  if (salePrice !== null) {
    integer(salePrice, "促销价");
    if (salePrice < 0) throw new AdminError("促销价不能是负数");
  }
  if (!PACK_STATUSES.includes(input.status as PackStatus)) {
    throw new AdminError("上架状态仅支持 published 或 draft");
  }
  const normalizedAuthorUrl = validateOptionalHttpUrl(input.author_url, "创作者主页 URL");
  const normalizedCoverUrl = validateCoverImageUrl(input.cover_image_url);
  validateTimeWindow(input.available_from, input.available_until, "开始上架时间", "结束上架时间");
  const normalizedBadge = input.badge_tag?.trim() || null;

  return {
    slug,
    category: input.category,
    title_i18n: input.title_i18n,
    description_i18n: input.description_i18n,
    badge_tag: normalizedBadge,
    regular_price_fish: input.regular_price_fish,
    pro_price_fish: input.pro_price_fish,
    sale_price_fish: salePrice,
    sale_until: input.sale_until ?? null,
    is_pro_exclusive: input.is_pro_exclusive,
    status: input.status,
    sort_order: input.sort_order,
    available_from: input.available_from,
    available_until: input.available_until,
    cover_image_url: normalizedCoverUrl,
    author_name: input.author_name.trim(),
    author_url: normalizedAuthorUrl,
  };
}

export async function createPack(
  input: Omit<Pack, "id" | "items"> & { id?: string }
): Promise<Pack> {
  const normalized = validatePackInput(input);
  const explicitId = input.id?.trim();
  if (explicitId && !UUID_PATTERN.test(explicitId)) {
    throw new AdminError("贴纸包 ID 必须是合法的 UUID");
  }

  if (!usingRemote()) {
    const store = loadStore();
    if (store.packs.some((pack) => pack.slug === normalized.slug)) {
      throw new AdminError("相同 Slug 的贴纸包已存在");
    }
    const created: Pack = {
      id: explicitId || crypto.randomUUID(),
      ...normalized,
      asset_version: 1,
      items: [],
    };
    store.packs.push(created);
    saveStore(store);
    return created;
  }

  const body: Record<string, unknown> = { ...normalized };
  if (explicitId) body.id = explicitId;
  const rows = (await supabase("/rest/v1/sticker_packs", {
    method: "POST",
    headers: { Prefer: "return=representation" },
    body: JSON.stringify(body),
  })) as Pack[];
  const created = rows[0];
  if (!created) throw new AdminError("创建贴纸包失败");
  return {
    ...created,
    cover_image_url: created.cover_image_url || "",
    sale_price_fish: created.sale_price_fish ?? null,
    sale_until: created.sale_until ?? null,
    asset_version: created.asset_version ?? 1,
    available_from: created.available_from ?? null,
    available_until: created.available_until ?? null,
    author_name: created.author_name || "",
    author_url: created.author_url || "",
    items: [],
  };
}

export async function updatePack(input: Pack) {
  const normalized = validatePackInput(input);

  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((item) => item.id === input.id);
    if (!pack) throw new AdminError("未找到该贴纸包");
    Object.assign(pack, normalized, { items: pack.items });
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/sticker_packs?id=eq.${encodeURIComponent(input.id)}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({
      category: normalized.category,
      title_i18n: normalized.title_i18n,
      description_i18n: normalized.description_i18n,
      badge_tag: normalized.badge_tag,
      regular_price_fish: normalized.regular_price_fish,
      pro_price_fish: normalized.pro_price_fish,
      sale_price_fish: normalized.sale_price_fish,
      sale_until: normalized.sale_until,
      is_pro_exclusive: normalized.is_pro_exclusive,
      status: normalized.status,
      sort_order: normalized.sort_order,
      available_from: normalized.available_from,
      available_until: normalized.available_until,
      cover_image_url: normalized.cover_image_url,
      author_name: normalized.author_name,
      author_url: normalized.author_url,
    }),
  });
}

export async function deletePack(id: string) {
  const trimmed = id.trim();
  if (!trimmed) throw new AdminError("缺少贴纸包 ID");
  if (!usingRemote()) {
    const store = loadStore();
    store.packs = store.packs.filter((item) => item.id !== trimmed);
    saveStore(store);
    return;
  }
  await supabase(`/rest/v1/sticker_packs?id=eq.${encodeURIComponent(trimmed)}`, {
    method: "DELETE",
    headers: { Prefer: "return=minimal" },
  });
}

async function bumpPackAssetVersion(packId: string) {
  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((p) => p.id === packId);
    if (pack) {
      pack.asset_version = Math.max(1, pack.asset_version ?? 1) + 1;
      saveStore(store);
    }
    return;
  }
  const rows = (await supabase(
    `/rest/v1/sticker_packs?id=eq.${encodeURIComponent(packId)}&select=asset_version&limit=1`
  )) as Array<{ asset_version?: number }>;
  const nextVersion = Math.max(1, rows[0]?.asset_version ?? 1) + 1;
  await supabase(`/rest/v1/sticker_packs?id=eq.${encodeURIComponent(packId)}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({ asset_version: nextVersion }),
  });
}

export async function upsertStickerItem(packId: string, input: StickerItem) {
  const trimmedPackId = packId.trim();
  const itemKey = input.item_key.trim();
  if (!trimmedPackId) throw new AdminError("缺少贴纸包 ID");
  if (!SLUG_OR_KEY_PATTERN.test(itemKey)) {
    throw new AdminError("贴纸资源键须由 2-80 位小写字母、数字、下划线或连字符组成");
  }
  integer(input.sort_order, "排序");
  const imageUrl = validateCoverImageUrl(input.image_url);
  const thumbnailUrl = validateCoverImageUrl(input.thumbnail_url);
  const widthPx = input.width_px && input.width_px > 0 ? Math.round(input.width_px) : 512;
  const heightPx = input.height_px && input.height_px > 0 ? Math.round(input.height_px) : 512;

  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((item) => item.id === trimmedPackId);
    if (!pack) throw new AdminError("未找到该贴纸包");
    const nextItem: StickerItem = {
      item_key: itemKey,
      is_mood_eligible: Boolean(input.is_mood_eligible),
      sort_order: input.sort_order,
      image_url: imageUrl,
      thumbnail_url: thumbnailUrl,
      width_px: widthPx,
      height_px: heightPx,
    };
    const idx = pack.items.findIndex((i) => i.item_key === itemKey);
    if (idx >= 0) pack.items[idx] = { ...pack.items[idx], ...nextItem };
    else pack.items.push(nextItem);
    pack.items.sort((a, b) => a.sort_order - b.sort_order);
    pack.asset_version = Math.max(1, pack.asset_version ?? 1) + 1;
    saveStore(store);
    return;
  }

  await supabase("/rest/v1/sticker_items?on_conflict=item_key", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify({
      pack_id: trimmedPackId,
      item_key: itemKey,
      is_mood_eligible: Boolean(input.is_mood_eligible),
      sort_order: input.sort_order,
      image_url: imageUrl,
      thumbnail_url: thumbnailUrl,
      width_px: widthPx,
      height_px: heightPx,
    }),
  });
  await bumpPackAssetVersion(trimmedPackId);
}

export async function deleteStickerItem(packId: string, itemKey: string) {
  const trimmedPackId = packId.trim();
  const trimmedKey = itemKey.trim();
  if (!trimmedPackId || !trimmedKey) throw new AdminError("缺少贴纸包 ID 或资源键");
  if (!usingRemote()) {
    const store = loadStore();
    const pack = store.packs.find((item) => item.id === trimmedPackId);
    if (!pack) throw new AdminError("未找到该贴纸包");
    pack.items = pack.items.filter((i) => i.item_key !== trimmedKey);
    pack.asset_version = Math.max(1, pack.asset_version ?? 1) + 1;
    saveStore(store);
    return;
  }
  await supabase(
    `/rest/v1/sticker_items?pack_id=eq.${encodeURIComponent(trimmedPackId)}&item_key=eq.${encodeURIComponent(trimmedKey)}`,
    {
      method: "DELETE",
      headers: { Prefer: "return=minimal" },
    }
  );
  await bumpPackAssetVersion(trimmedPackId);
}

export type SaveUploadResult = {
  filename: string;
  coverUrl: string;
  mime: DetectedImageFormat["mime"];
  bytes: number;
};

const INVALID_IMAGE_ERROR_MESSAGE =
  "图片文件已损坏或格式无效，请上传有效的 PNG、JPEG 或 WebP 图片";
const MAX_IMAGE_DIMENSION = 4096;
const MAX_IMAGE_PIXELS = MAX_IMAGE_DIMENSION * MAX_IMAGE_DIMENSION;
const MAX_COVER_EXPORT_DIMENSION = 1024;
const FORBIDDEN_RULE_KEYS = new Set(["__proto__", "constructor", "prototype"]);

function validateCoverImageUrl(raw: string | null | undefined): string {
  if (!raw) return "";
  const trimmed = raw.trim();
  if (!trimmed) return "";
  if (trimmed.startsWith("/api/uploads/")) return trimmed;
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol === "https:") return trimmed;
  } catch {
    // Fall through to error.
  }
  throw new AdminError("封面图片 URL 仅允许站内上传路径或 HTTPS 链接");
}

async function sanitizeAndDecodeImage(
  bytes: Buffer,
  expectedFormat: DetectedImageFormat,
  buildThumbnail: boolean
): Promise<{ cleanImage: Buffer; thumbBuffer: Buffer | null }> {
  const expectedSharpFormat = expectedFormat.ext === "jpg" ? "jpeg" : expectedFormat.ext;
  try {
    const sharpMod = await import("sharp");
    const sharpFn = sharpMod.default ?? sharpMod;
    const sharpOpts = {
      failOn: "error" as const,
      limitInputPixels: MAX_IMAGE_PIXELS,
      sequentialRead: true,
    };
    const metadata = await sharpFn(bytes, sharpOpts).metadata();
    if (
      metadata.format !== expectedSharpFormat ||
      typeof metadata.width !== "number" ||
      typeof metadata.height !== "number" ||
      metadata.width <= 0 ||
      metadata.height <= 0 ||
      metadata.width > MAX_IMAGE_DIMENSION ||
      metadata.height > MAX_IMAGE_DIMENSION ||
      (typeof metadata.pages === "number" && metadata.pages > 1)
    ) {
      throw new AdminError(INVALID_IMAGE_ERROR_MESSAGE);
    }

    const basePipeline = sharpFn(bytes, sharpOpts)
      .rotate()
      .resize(MAX_COVER_EXPORT_DIMENSION, MAX_COVER_EXPORT_DIMENSION, {
        fit: "inside",
        withoutEnlargement: true,
      });

    let cleanImage: Buffer;
    if (expectedSharpFormat === "jpeg") {
      cleanImage = await basePipeline.jpeg({ quality: 88, mozjpeg: true }).toBuffer();
    } else if (expectedSharpFormat === "webp") {
      cleanImage = await basePipeline.webp({ quality: 88 }).toBuffer();
    } else {
      cleanImage = await basePipeline.png({ compressionLevel: 9 }).toBuffer();
    }

    const thumbBuffer = buildThumbnail
      ? await sharpFn(cleanImage, sharpOpts)
          .resize(256, 256, { fit: "inside", withoutEnlargement: true })
          .png({ compressionLevel: 9 })
          .toBuffer()
      : null;

    return { cleanImage, thumbBuffer };
  } catch (error) {
    if (error instanceof AdminError) throw error;
    throw new AdminError(INVALID_IMAGE_ERROR_MESSAGE);
  }
}

function normalizePublicStorageBaseUrl(publicStorageBaseUrl: string | undefined): string {
  const normalizedBase = (publicStorageBaseUrl || "").trim().replace(/\/+$/, "");
  if (!normalizedBase) return "";
  let parsed: URL;
  try {
    parsed = new URL(normalizedBase);
  } catch {
    throw new AdminError("PUBLIC_STORAGE_BASE_URL 配置无效，必须为合法的 https:// 域名");
  }
  if (parsed.protocol !== "https:") {
    throw new AdminError("PUBLIC_STORAGE_BASE_URL 必须使用 https:// 协议");
  }
  return normalizedBase;
}

export function resolvePublicStickerUrl(
  filename: string,
  supabaseRoot: string,
  publicStorageBaseUrl: string | undefined,
  storageTenantId: string | undefined,
  objectVersion?: string
): string {
  const normalizedBase = normalizePublicStorageBaseUrl(publicStorageBaseUrl);
  const version = (objectVersion || "").trim();
  if (!normalizedBase || !version) {
    return `${supabaseRoot}/storage/v1/object/public/stickers/${filename}`;
  }
  const tenantId = (storageTenantId || "stub").trim().replace(/^\/+|\/+$/g, "") || "stub";
  return `${normalizedBase}/${tenantId}/stickers/${filename}/${encodeURIComponent(version)}`;
}

export async function saveUpload(
  packId: string,
  bytes: Buffer,
  filename: string
): Promise<SaveUploadResult> {
  const trimmedPackId = packId.trim();
  if (!trimmedPackId) throw new AdminError("缺少贴纸包 ID");
  if (bytes.byteLength === 0) throw new AdminError("上传文件不能为空");
  if (bytes.byteLength > MAX_UPLOAD_BYTES) throw new AdminError("封面文件大小不能超过 5MB");

  const format = detectImageFormat(bytes);
  if (!format) {
    throw new AdminError("仅支持有效的 PNG、JPEG 或 WebP 图片");
  }

  const safePackPrefix =
    trimmedPackId.replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 8) || "pack";
  const baseName =
    filename
      .replace(/\.[a-zA-Z0-9]+$/, "")
      .replace(/[^a-zA-Z0-9_-]/g, "")
      .slice(0, 48) || "cover";
  const stamp = `${safePackPrefix}-${Date.now()}-${baseName}.${format.ext}`;

  if (usingRemote()) {
    const root = (process.env.SUPABASE_URL || "").trim().replace(/\/$/, "");
    // Validate PUBLIC_STORAGE_BASE_URL before mutating Storage to prevent orphan objects.
    const publicBase = normalizePublicStorageBaseUrl(process.env.PUBLIC_STORAGE_BASE_URL);

    const existingRows = (await supabase(
      `/rest/v1/sticker_packs?id=eq.${encodeURIComponent(trimmedPackId)}&select=id&limit=1`
    )) as Array<{ id: string }>;
    if (!existingRows[0]) {
      throw new AdminError("未找到该贴纸包");
    }

    const { cleanImage } = await sanitizeAndDecodeImage(bytes, format, false);

    const key = (process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();
    let uploadResponse: Response;
    try {
      uploadResponse = await fetch(`${root}/storage/v1/object/stickers/${stamp}`, {
        method: "POST",
        signal: AbortSignal.timeout(15_000),
        headers: {
          apikey: key,
          Authorization: `Bearer ${key}`,
          "Content-Type": format.mime,
          "cache-control": "public, max-age=31536000, immutable",
          "x-upsert": "true",
        },
        body: new Uint8Array(cleanImage),
      });
    } catch {
      throw new AdminError("上传至对象存储失败，请稍后重试");
    }
    if (!uploadResponse.ok) {
      throw new AdminError(
        sanitizeSupabaseError(uploadResponse.status, await uploadResponse.text(), "storage")
      );
    }

    // Supabase Storage v1.19+ stores versioned objects in S3/R2 as {tenant}/{bucket}/{name}/{version}.
    let objectVersion = "";
    if (publicBase) {
      try {
        const infoResponse = await fetch(
          `${root}/storage/v1/object/info/authenticated/stickers/${stamp}`,
          {
            method: "GET",
            signal: AbortSignal.timeout(10_000),
            headers: {
              apikey: key,
              Authorization: `Bearer ${key}`,
            },
          }
        );
        if (infoResponse.ok) {
          const info = (await infoResponse.json()) as { version?: unknown };
          if (typeof info.version === "string") {
            objectVersion = info.version.trim();
          }
        }
      } catch {
        // Fall back safely to the Supabase public storage URL if metadata lookup fails.
      }
    }

    const coverUrl = resolvePublicStickerUrl(
      stamp,
      root,
      publicBase,
      process.env.PUBLIC_STORAGE_TENANT_ID,
      objectVersion
    );
    await supabase(`/rest/v1/sticker_packs?id=eq.${encodeURIComponent(trimmedPackId)}`, {
      method: "PATCH",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify({
        cover_image_url: coverUrl,
      }),
    });
    return { filename: stamp, coverUrl, mime: format.mime, bytes: cleanImage.byteLength };
  }

  const store = loadStore();
  const pack = store.packs.find((item) => item.id === trimmedPackId);
  if (!pack) throw new AdminError("未找到该贴纸包");

  const { cleanImage, thumbBuffer } = await sanitizeAndDecodeImage(bytes, format, true);

  const uploadsDir = path.resolve(getUploadsDir());
  fs.mkdirSync(uploadsDir, { recursive: true });
  const full = path.resolve(uploadsDir, stamp);
  const thumbName = `thumb-${stamp.replace(/\.[a-zA-Z0-9]+$/, "")}.png`;
  const thumb = path.resolve(uploadsDir, thumbName);
  if (
    !full.startsWith(`${uploadsDir}${path.sep}`) ||
    !thumb.startsWith(`${uploadsDir}${path.sep}`)
  ) {
    throw new AdminError("上传文件名无效");
  }
  fs.writeFileSync(full, cleanImage);
  try {
    if (thumbBuffer) fs.writeFileSync(thumb, thumbBuffer);
  } catch (error) {
    try {
      if (fs.existsSync(full)) fs.unlinkSync(full);
    } catch {
      // Ignore partial file cleanup error
    }
    throw error;
  }
  const coverUrl = `/api/uploads/${stamp}`;
  pack.cover_image_url = coverUrl;
  if (pack.items[0]) pack.items[0].thumbnail_url = `/api/uploads/${thumbName}`;
  saveStore(store);
  return { filename: stamp, coverUrl, mime: format.mime, bytes: cleanImage.byteLength };
}

export type SaveStickerItemUploadResult = {
  itemKey: string;
  imageUrl: string;
  thumbnailUrl: string;
  mime: DetectedImageFormat["mime"];
  bytes: number;
  widthPx: number;
  heightPx: number;
};

async function uploadBufferToSupabaseStorage(
  root: string,
  serviceKey: string,
  objectName: string,
  buffer: Buffer,
  contentType: string,
  publicBase: string
): Promise<string> {
  let uploadResponse: Response;
  try {
    uploadResponse = await fetch(`${root}/storage/v1/object/stickers/${objectName}`, {
      method: "POST",
      signal: AbortSignal.timeout(15_000),
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        "Content-Type": contentType,
        "cache-control": "public, max-age=31536000, immutable",
        "x-upsert": "true",
      },
      body: new Uint8Array(buffer),
    });
  } catch {
    throw new AdminError("上传至对象存储失败，请稍后重试");
  }
  if (!uploadResponse.ok) {
    throw new AdminError(
      sanitizeSupabaseError(uploadResponse.status, await uploadResponse.text(), "storage")
    );
  }

  let objectVersion = "";
  if (publicBase) {
    try {
      const infoResponse = await fetch(
        `${root}/storage/v1/object/info/authenticated/stickers/${objectName}`,
        {
          method: "GET",
          signal: AbortSignal.timeout(10_000),
          headers: {
            apikey: serviceKey,
            Authorization: `Bearer ${serviceKey}`,
          },
        }
      );
      if (infoResponse.ok) {
        const info = (await infoResponse.json()) as { version?: unknown };
        if (typeof info.version === "string") {
          objectVersion = info.version.trim();
        }
      }
    } catch {
      // Fall back to Supabase public storage URL if version metadata lookup fails.
    }
  }
  return resolvePublicStickerUrl(
    objectName,
    root,
    publicBase,
    process.env.PUBLIC_STORAGE_TENANT_ID,
    objectVersion
  );
}

export async function saveStickerItemUpload(
  packId: string,
  itemKey: string,
  bytes: Buffer,
  options: { isMoodEligible?: boolean; sortOrder?: number } = {}
): Promise<SaveStickerItemUploadResult> {
  const trimmedPackId = packId.trim();
  const trimmedKey = itemKey.trim();
  if (!trimmedPackId) throw new AdminError("缺少贴纸包 ID");
  if (!SLUG_OR_KEY_PATTERN.test(trimmedKey)) {
    throw new AdminError("贴纸资源键须由 2-80 位小写字母、数字、下划线或连字符组成");
  }
  if (bytes.byteLength === 0) throw new AdminError("上传文件不能为空");
  if (bytes.byteLength > MAX_UPLOAD_BYTES) throw new AdminError("贴纸文件大小不能超过 5MB");

  const format = detectImageFormat(bytes);
  if (!format) {
    throw new AdminError("仅支持有效的 PNG、JPEG 或 WebP 图片");
  }

  const { cleanImage, thumbBuffer } = await sanitizeAndDecodeImage(bytes, format, true);
  const sharpMod = await import("sharp");
  const sharpFn = sharpMod.default ?? sharpMod;
  const meta = await sharpFn(cleanImage).metadata();
  const widthPx = typeof meta.width === "number" && meta.width > 0 ? meta.width : 512;
  const heightPx = typeof meta.height === "number" && meta.height > 0 ? meta.height : 512;

  const safePackPrefix = trimmedPackId.replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 8) || "pack";
  const safeItem = trimmedKey.replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 48) || "item";
  const ts = Date.now();
  const mainName = `${safePackPrefix}-${safeItem}-${ts}.${format.ext}`;
  const thumbName = `thumb-${safePackPrefix}-${safeItem}-${ts}.png`;

  if (usingRemote()) {
    const root = (process.env.SUPABASE_URL || "").trim().replace(/\/$/, "");
    const publicBase = normalizePublicStorageBaseUrl(process.env.PUBLIC_STORAGE_BASE_URL);
    const serviceKey = (process.env.SUPABASE_SERVICE_ROLE_KEY || "").trim();

    const existingRows = (await supabase(
      `/rest/v1/sticker_packs?id=eq.${encodeURIComponent(trimmedPackId)}&select=id&limit=1`
    )) as Array<{ id: string }>;
    if (!existingRows[0]) throw new AdminError("未找到该贴纸包");

    const imageUrl = await uploadBufferToSupabaseStorage(
      root,
      serviceKey,
      mainName,
      cleanImage,
      format.mime,
      publicBase
    );
    const thumbnailUrl = thumbBuffer
      ? await uploadBufferToSupabaseStorage(
          root,
          serviceKey,
          thumbName,
          thumbBuffer,
          "image/png",
          publicBase
        )
      : imageUrl;

    await upsertStickerItem(trimmedPackId, {
      item_key: trimmedKey,
      is_mood_eligible: Boolean(options.isMoodEligible),
      sort_order: options.sortOrder ?? 0,
      image_url: imageUrl,
      thumbnail_url: thumbnailUrl,
      width_px: widthPx,
      height_px: heightPx,
    });
    return {
      itemKey: trimmedKey,
      imageUrl,
      thumbnailUrl,
      mime: format.mime,
      bytes: cleanImage.byteLength,
      widthPx,
      heightPx,
    };
  }

  const uploadsDir = path.resolve(getUploadsDir());
  fs.mkdirSync(uploadsDir, { recursive: true });
  const full = path.resolve(uploadsDir, mainName);
  const thumb = path.resolve(uploadsDir, thumbName);
  if (!full.startsWith(`${uploadsDir}${path.sep}`) || !thumb.startsWith(`${uploadsDir}${path.sep}`)) {
    throw new AdminError("上传文件名无效");
  }
  fs.writeFileSync(full, cleanImage);
  if (thumbBuffer) fs.writeFileSync(thumb, thumbBuffer);
  const imageUrl = `/api/uploads/${mainName}`;
  const thumbnailUrl = thumbBuffer ? `/api/uploads/${thumbName}` : imageUrl;
  await upsertStickerItem(trimmedPackId, {
    item_key: trimmedKey,
    is_mood_eligible: Boolean(options.isMoodEligible),
    sort_order: options.sortOrder ?? 0,
    image_url: imageUrl,
    thumbnail_url: thumbnailUrl,
    width_px: widthPx,
    height_px: heightPx,
  });
  return {
    itemKey: trimmedKey,
    imageUrl,
    thumbnailUrl,
    mime: format.mime,
    bytes: cleanImage.byteLength,
    widthPx,
    heightPx,
  };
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
  validateTimeWindow(
    input.available_from ?? null,
    input.available_until ?? null,
    "开始上架时间",
    "结束上架时间"
  );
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
  receipts: StoreReceiptRow[];
  aliases: LinkedAliasRow[];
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
      audit: store.audit
        .filter((row) => row.target_user_id === user.id)
        .map((row) => normalizeAuditRow(row))
        .reverse(),
      receipts: store.storeReceipts?.[user.id] ?? [],
      aliases: store.linkedAliases?.[user.id] ?? [],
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

  const [inventory, userItems, ledger, audit, receipts, aliases] = await Promise.all([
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
    (supabase(
      `/rest/v1/verified_store_purchases?user_id=eq.${encodedId}&select=receipt_key,platform,product_id,status,expires_at,created_at,updated_at&order=updated_at.desc&limit=20`
    ) as Promise<StoreReceiptRow[]>).catch(() => []),
    (supabase(
      `/rest/v1/user_linked_account_aliases?canonical_user_id=eq.${encodedId}&select=alias_user_id,linked_via,created_at&order=created_at.desc&limit=20`
    ) as Promise<LinkedAliasRow[]>).catch(() => []),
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
    audit: audit.map((item) => normalizeAuditRow(item)),
    receipts: Array.isArray(receipts) ? receipts : [],
    aliases: Array.isArray(aliases) ? aliases : [],
  };
}

// ============================================================
// Universal Admin Audit Logs
// ============================================================
type RawAuditRow = {
  id: string;
  admin_email: string;
  target_user_id: string | null;
  action_type: string;
  note?: string | null;
  payload?: Record<string, unknown> | null;
  created_at: string;
};

function normalizeAuditRow(item: RawAuditRow): AuditRow {
  const payload = isPlainObject(item.payload) ? item.payload : undefined;
  const baseNote =
    (typeof payload?.note === "string" && payload.note.trim()) ||
    (typeof item.note === "string" && item.note.trim()) ||
    "";
  const extra =
    typeof payload?.delta === "number"
      ? ` (${payload.delta > 0 ? `+${payload.delta}` : payload.delta} 小鱼干)`
      : typeof payload?.days === "number"
        ? ` (+${payload.days} 天)`
        : typeof payload?.pack_id === "string" && item.action_type === "grant_pack"
          ? ` (${payload.pack_id})`
          : "";
  return {
    id: item.id,
    admin_email: item.admin_email,
    target_user_id: item.target_user_id ?? null,
    action_type: item.action_type,
    note: `${baseNote}${extra}`.trim(),
    payload,
    created_at: item.created_at,
  };
}

export type RecordAuditLogInput = {
  adminEmail: string;
  actionType: string;
  targetUserId?: string | null;
  note?: string;
  payload?: Record<string, unknown>;
};

export async function recordAuditLog(input: RecordAuditLogInput): Promise<AuditRow> {
  const now = new Date().toISOString();
  const note = (input.note || "").trim();
  const targetUserId = input.targetUserId ?? null;
  const payload: Record<string, unknown> = {
    ...(input.payload ?? {}),
    ...(note ? { note } : {}),
  };
  const row: AuditRow = {
    id: crypto.randomUUID(),
    admin_email: input.adminEmail,
    target_user_id: targetUserId,
    action_type: input.actionType,
    note,
    payload,
    created_at: now,
  };

  if (!usingRemote()) {
    const store = loadStore();
    store.audit.push(row);
    saveStore(store);
    return row;
  }

  await supabase("/rest/v1/admin_audit_logs", {
    method: "POST",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({
      admin_email: input.adminEmail,
      target_user_id: targetUserId,
      action_type: input.actionType,
      payload,
    }),
  });
  return row;
}

export async function listAuditLogs(options: {
  limit?: number;
  actionType?: string;
} = {}): Promise<AuditRow[]> {
  const limit = Math.min(Math.max(Math.trunc(options.limit ?? 100), 1), 200);
  const actionType = (options.actionType || "").trim();

  if (!usingRemote()) {
    const store = loadStore();
    const filtered = store.audit
      .map((item) => normalizeAuditRow(item))
      .filter((row) => (!actionType ? true : row.action_type === actionType));
    return filtered.reverse().slice(0, limit);
  }

  const filterQuery = actionType ? `&action_type=eq.${encodeURIComponent(actionType)}` : "";
  const rows = (await supabase(
    `/rest/v1/admin_audit_logs?select=id,admin_email,target_user_id,action_type,payload,created_at${filterQuery}&order=created_at.desc&limit=${limit}`
  )) as RawAuditRow[];
  return rows.map((item) => normalizeAuditRow(item));
}

export async function adjustFish(userId: string, delta: number, reason: string, actorEmail: string) {
  requireReason(reason);
  integer(delta, "鱼干变动");
  if (delta === 0) throw new AdminError("变动不能为 0", { retryableIdempotency: true });
  if (Math.abs(delta) > 100_000) {
    throw new AdminError("单次鱼干变动绝对值不能超过 100000", { retryableIdempotency: true });
  }
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("未找到该用户", { retryableIdempotency: true });
    const next = user.fish_balance + delta;
    if (next < 0) throw new AdminError("调整后余额不能为负数", { retryableIdempotency: true });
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
      payload: { delta, note: reason.trim() },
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
  if (!packId.trim()) throw new AdminError("请选择贴纸包", { retryableIdempotency: true });
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("未找到该用户", { retryableIdempotency: true });
    if (!store.packs.some((pack) => pack.id === packId)) {
      throw new AdminError("未找到该贴纸包", { retryableIdempotency: true });
    }
    if (!user.owned_pack_ids.includes(packId)) user.owned_pack_ids.push(packId);
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: actorEmail,
      target_user_id: userId,
      action_type: "grant_pack",
      note: reason.trim(),
      payload: { pack_id: packId, note: reason.trim() },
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
  if (days < 1 || days > 366) {
    throw new AdminError("限时 Pro 天数须在 1 到 366 天之间", { retryableIdempotency: true });
  }

  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === userId);
    if (!user) throw new AdminError("未找到该用户", { retryableIdempotency: true });
    if (isLifetimeProUser(user)) {
      throw new AdminError("该用户已是永久 Pro 会员，不可覆写为限时会员", {
        retryableIdempotency: true,
      });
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
      payload: { days, note: reason.trim() },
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
  if (!target) throw new AdminError("未找到该用户", { retryableIdempotency: true });
  if (
    isLifetimeProUser({
      is_pro: Boolean(target.is_pro),
      pro_source: String(target.pro_source || "none"),
      pro_expires_at: target.pro_expires_at ?? null,
    })
  ) {
    throw new AdminError("该用户已是永久 Pro 会员，不可覆写为限时会员", {
      retryableIdempotency: true,
    });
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

export async function revokePro(userId: string, reason: string, actorEmail: string) {
  requireReason(reason);
  const trimmedId = userId.trim();
  if (!trimmedId) throw new AdminError("未找到该用户", { retryableIdempotency: true });
  if (!usingRemote()) {
    const store = loadStore();
    const user = store.users.find((item) => item.id === trimmedId);
    if (!user) throw new AdminError("未找到该用户", { retryableIdempotency: true });
    const previousSource = user.pro_source;
    const previousExpiresAt = user.pro_expires_at;
    user.is_pro = false;
    user.pro_source = "none";
    user.pro_expires_at = null;
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: actorEmail,
      target_user_id: trimmedId,
      action_type: "revoke_pro",
      note: reason.trim(),
      payload: {
        previous_source: previousSource,
        previous_expires_at: previousExpiresAt,
        note: reason.trim(),
      },
      created_at: new Date().toISOString(),
    });
    saveStore(store);
    return;
  }

  if (!UUID_PATTERN.test(trimmedId)) {
    throw new AdminError("用户 ID 格式不合法", { retryableIdempotency: true });
  }
  const targetRows = (await supabase(
    `/rest/v1/user_profiles?id=eq.${encodeURIComponent(trimmedId)}&select=id,is_pro,pro_source,pro_expires_at&limit=1`
  )) as Array<{
    id: string;
    is_pro: boolean;
    pro_source: string | null;
    pro_expires_at: string | null;
  }>;
  const target = targetRows[0];
  if (!target) throw new AdminError("未找到该用户", { retryableIdempotency: true });

  await supabase(`/rest/v1/user_profiles?id=eq.${encodeURIComponent(trimmedId)}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({
      is_pro: false,
      pro_source: "none",
      pro_expires_at: null,
    }),
  });
  await recordAuditLog({
    adminEmail: actorEmail,
    targetUserId: trimmedId,
    actionType: "revoke_pro",
    note: reason.trim(),
    payload: {
      previous_source: target.pro_source ?? "none",
      previous_expires_at: target.pro_expires_at ?? null,
    },
  });
}

// ============================================================
// Moderation Reports (User Reports & Ad Reports)
// ============================================================
export function normalizeReportStatusFilter(raw: unknown): ReportStatus | "all" {
  const s = typeof raw === "string" ? raw.trim().toLowerCase() : "";
  if (s === "open" || s === "resolved" || s === "dismissed" || s === "all") return s;
  return "open";
}

async function fetchUserSummaryMap(
  userIds: string[]
): Promise<Map<string, { display_code: string; penguin_name: string | null }>> {
  const unique = Array.from(new Set(userIds.filter((id) => UUID_PATTERN.test(id))));
  const map = new Map<string, { display_code: string; penguin_name: string | null }>();
  if (unique.length === 0) return map;
  const inClause = unique.map((id) => encodeURIComponent(id)).join(",");
  const rows = (await supabase(
    `/rest/v1/user_profiles?id=in.(${inClause})&select=id,display_code,penguin_state`
  )) as Array<{
    id: string;
    display_code: string;
    penguin_state?: { name?: unknown } | null;
  }>;
  for (const r of rows) {
    const rawName = r.penguin_state && typeof r.penguin_state === "object" ? r.penguin_state.name : null;
    map.set(r.id, {
      display_code: r.display_code,
      penguin_name: typeof rawName === "string" && rawName.trim() ? rawName.trim() : null,
    });
  }
  return map;
}

export async function listUserReports(
  statusFilter: ReportStatus | "all" = "open"
): Promise<UserReportRow[]> {
  if (!usingRemote()) {
    const store = loadStore();
    const userMap = new Map(store.users.map((u) => [u.id, u]));
    return (store.userReports ?? [])
      .filter((r) => (statusFilter === "all" ? true : r.status === statusFilter))
      .map((r) => ({
        ...r,
        reporter_code: r.reporter_code ?? (r.reporter_id ? userMap.get(r.reporter_id)?.display_code ?? null : null),
        reported_code:
          r.reported_code ?? (r.reported_user_id ? userMap.get(r.reported_user_id)?.display_code ?? null : null),
      }))
      .sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime());
  }

  const filterQuery = statusFilter === "all" ? "" : `&status=eq.${encodeURIComponent(statusFilter)}`;
  const rows = (await supabase(
    `/rest/v1/user_reports?select=id,reporter_id,reported_user_id,reason,status,handled_by,handled_at,resolution_note,created_at${filterQuery}&order=created_at.desc&limit=100`
  )) as UserReportRow[];
  const ids: string[] = [];
  for (const r of rows) {
    if (r.reporter_id) ids.push(r.reporter_id);
    if (r.reported_user_id) ids.push(r.reported_user_id);
  }
  const summaryMap = await fetchUserSummaryMap(ids).catch(() => new Map());
  return rows.map((r) => ({
    ...r,
    status: (r.status === "resolved" || r.status === "dismissed" ? r.status : "open") as ReportStatus,
    reporter_code: r.reporter_id ? summaryMap.get(r.reporter_id)?.display_code ?? null : null,
    reported_code: r.reported_user_id ? summaryMap.get(r.reported_user_id)?.display_code ?? null : null,
    reported_penguin_name: r.reported_user_id ? summaryMap.get(r.reported_user_id)?.penguin_name ?? null : null,
  }));
}

export async function listAdReports(
  statusFilter: ReportStatus | "all" = "open"
): Promise<AdReportRow[]> {
  if (!usingRemote()) {
    const store = loadStore();
    const userMap = new Map(store.users.map((u) => [u.id, u]));
    return (store.adReports ?? [])
      .filter((r) => (statusFilter === "all" ? true : r.status === statusFilter))
      .map((r) => ({
        ...r,
        reporter_code: r.reporter_code ?? (r.reporter_id ? userMap.get(r.reporter_id)?.display_code ?? null : null),
      }))
      .sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime());
  }

  const filterQuery = statusFilter === "all" ? "" : `&status=eq.${encodeURIComponent(statusFilter)}`;
  const rows = (await supabase(
    `/rest/v1/ad_reports?select=id,reporter_id,platform,network_name,placement_id,ad_format,reason,details,app_version,status,handled_by,handled_at,resolution_note,created_at${filterQuery}&order=created_at.desc&limit=100`
  )) as AdReportRow[];
  const ids = rows.map((r) => r.reporter_id).filter((id): id is string => Boolean(id));
  const summaryMap = await fetchUserSummaryMap(ids).catch(() => new Map());
  return rows.map((r) => ({
    ...r,
    status: (r.status === "resolved" || r.status === "dismissed" ? r.status : "open") as ReportStatus,
    reporter_code: r.reporter_id ? summaryMap.get(r.reporter_id)?.display_code ?? null : null,
  }));
}

export async function handleUserReport(input: {
  reportId: string;
  status: "resolved" | "dismissed";
  note: string;
  resetPenguinName: boolean;
  actorEmail: string;
}) {
  const reportId = input.reportId.trim();
  if (!reportId) throw new AdminError("缺少举报 ID");
  requireReason(input.note);
  const nowIso = new Date().toISOString();

  if (!usingRemote()) {
    const store = loadStore();
    const target = (store.userReports ?? []).find((r) => r.id === reportId);
    if (!target) throw new AdminError("未找到该用户举报记录");
    target.status = input.status;
    target.handled_by = input.actorEmail;
    target.handled_at = nowIso;
    target.resolution_note = input.note.trim();
    if (input.resetPenguinName) {
      target.reported_penguin_name = "Pip";
    }
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: input.actorEmail,
      target_user_id: target.reported_user_id,
      action_type: input.resetPenguinName ? "reset_penguin_name" : "handle_user_report",
      note: `${input.status === "resolved" ? "已处理" : "已忽略"}举报 ${reportId}：${input.note.trim()}`,
      payload: {
        report_id: reportId,
        status: input.status,
        reset_penguin_name: input.resetPenguinName,
      },
      created_at: nowIso,
    });
    saveStore(store);
    return;
  }

  if (!UUID_PATTERN.test(reportId)) {
    throw new AdminError("举报 ID 格式不合法");
  }
  const existingRows = (await supabase(
    `/rest/v1/user_reports?id=eq.${encodeURIComponent(reportId)}&select=id,reported_user_id&limit=1`
  )) as Array<{ id: string; reported_user_id: string | null }>;
  const report = existingRows[0];
  if (!report) throw new AdminError("未找到该用户举报记录");

  if (input.resetPenguinName && report.reported_user_id) {
    const profileRows = (await supabase(
      `/rest/v1/user_profiles?id=eq.${encodeURIComponent(report.reported_user_id)}&select=penguin_state&limit=1`
    )) as Array<{ penguin_state?: Record<string, unknown> | null }>;
    const currentState = isPlainObject(profileRows[0]?.penguin_state)
      ? { ...profileRows[0]!.penguin_state! }
      : {};
    currentState.name = "Pip";
    await supabase(`/rest/v1/user_profiles?id=eq.${encodeURIComponent(report.reported_user_id)}`, {
      method: "PATCH",
      headers: { Prefer: "return=minimal" },
      body: JSON.stringify({ penguin_state: currentState }),
    });
    await recordAuditLog({
      adminEmail: input.actorEmail,
      targetUserId: report.reported_user_id,
      actionType: "reset_penguin_name",
      note: `因举报 ${reportId} 重置企鹅昵称为 Pip：${input.note.trim()}`,
      payload: { report_id: reportId },
    });
  }

  await supabase(`/rest/v1/user_reports?id=eq.${encodeURIComponent(reportId)}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({
      status: input.status,
      handled_by: input.actorEmail,
      handled_at: nowIso,
      resolution_note: input.note.trim(),
    }),
  });

  await recordAuditLog({
    adminEmail: input.actorEmail,
    targetUserId: report.reported_user_id,
    actionType: "handle_user_report",
    note: `${input.status === "resolved" ? "已处理" : "已忽略"}用户举报 ${reportId}：${input.note.trim()}`,
    payload: {
      report_id: reportId,
      status: input.status,
      reset_penguin_name: input.resetPenguinName,
    },
  });
}

export async function handleAdReport(input: {
  reportId: string;
  status: "resolved" | "dismissed";
  note: string;
  actorEmail: string;
}) {
  const reportId = input.reportId.trim();
  if (!reportId) throw new AdminError("缺少广告举报 ID");
  requireReason(input.note);
  const nowIso = new Date().toISOString();

  if (!usingRemote()) {
    const store = loadStore();
    const target = (store.adReports ?? []).find((r) => r.id === reportId);
    if (!target) throw new AdminError("未找到该广告举报记录");
    target.status = input.status;
    target.handled_by = input.actorEmail;
    target.handled_at = nowIso;
    target.resolution_note = input.note.trim();
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: input.actorEmail,
      target_user_id: target.reporter_id,
      action_type: "handle_ad_report",
      note: `${input.status === "resolved" ? "已处理" : "已忽略"}广告举报 ${reportId}：${input.note.trim()}`,
      payload: {
        report_id: reportId,
        status: input.status,
        platform: target.platform,
        network_name: target.network_name,
        placement_id: target.placement_id,
      },
      created_at: nowIso,
    });
    saveStore(store);
    return;
  }

  if (!UUID_PATTERN.test(reportId)) {
    throw new AdminError("广告举报 ID 格式不合法");
  }
  const existingRows = (await supabase(
    `/rest/v1/ad_reports?id=eq.${encodeURIComponent(reportId)}&select=id,reporter_id,platform,network_name,placement_id&limit=1`
  )) as Array<{
    id: string;
    reporter_id: string | null;
    platform: string;
    network_name: string | null;
    placement_id: string | null;
  }>;
  const report = existingRows[0];
  if (!report) throw new AdminError("未找到该广告举报记录");

  await supabase(`/rest/v1/ad_reports?id=eq.${encodeURIComponent(reportId)}`, {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({
      status: input.status,
      handled_by: input.actorEmail,
      handled_at: nowIso,
      resolution_note: input.note.trim(),
    }),
  });

  await recordAuditLog({
    adminEmail: input.actorEmail,
    targetUserId: report.reporter_id,
    actionType: "handle_ad_report",
    note: `${input.status === "resolved" ? "已处理" : "已忽略"}广告举报 ${reportId}：${input.note.trim()}`,
    payload: {
      report_id: reportId,
      status: input.status,
      platform: report.platform,
      network_name: report.network_name,
      placement_id: report.placement_id,
    },
  });
}

export async function deleteUserAccount(userId: string, reason: string, actorEmail: string) {
  requireReason(reason);
  const trimmedId = userId.trim();
  if (!UUID_PATTERN.test(trimmedId)) {
    throw new AdminError("用户 ID 格式不合法", { retryableIdempotency: true });
  }
  if (!usingRemote()) {
    const store = loadStore();
    const idx = store.users.findIndex((item) => item.id === trimmedId);
    if (idx === -1) throw new AdminError("未找到该用户", { retryableIdempotency: true });
    const removed = store.users[idx]!;
    store.users.splice(idx, 1);
    if (store.userItems) {
      delete store.userItems[trimmedId];
    }
    store.ledger = store.ledger.filter((row) => row.user_id !== trimmedId);
    for (const auditRow of store.audit) {
      if (auditRow.target_user_id === trimmedId) {
        auditRow.target_user_id = null;
      }
    }
    store.audit.push({
      id: crypto.randomUUID(),
      admin_email: actorEmail,
      target_user_id: null,
      action_type: "delete_user_account",
      note: `${removed.display_code}: ${reason.trim()}`,
      payload: {
        deleted_user_id: trimmedId,
        deleted_display_code: removed.display_code,
        note: reason.trim(),
      },
      created_at: new Date().toISOString(),
    });
    saveStore(store);
    return;
  }

  await supabase("/rest/v1/rpc/service_prepare_account_deletion", {
    method: "POST",
    body: JSON.stringify({ p_user_id: trimmedId }),
  });
  await supabase(`/auth/v1/admin/users/${encodeURIComponent(trimmedId)}`, {
    method: "DELETE",
  });
  await recordAuditLog({
    adminEmail: actorEmail,
    targetUserId: null,
    actionType: "delete_user_account",
    note: reason.trim(),
    payload: { deleted_user_id: trimmedId },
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
  if (!Number.isFinite(rules.pro_fish_multiplier) || rules.pro_fish_multiplier < 1 || rules.pro_fish_multiplier > 5) {
    throw new AdminError("Pro 倍率必须在 1 到 5 之间");
  }
  if (rules.welcome_bonus_fish > 5000 || rules.daily_journal_fish_cap > 2000) {
    throw new AdminError("经济奖励数值超出安全上限");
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
  const merged: RewardRules = { ...defaultRewardRules };
  if (entry.exists && isPlainObject(entry.value)) {
    for (const [key, value] of Object.entries(entry.value)) {
      if (!FORBIDDEN_RULE_KEYS.has(key)) {
        merged[key] = value;
      }
    }
  }
  return merged;
}

export async function saveRewardRules(rewardRules: RewardRules) {
  const sanitized: RewardRules = {};
  for (const [reason, rule] of Object.entries(rewardRules)) {
    if (FORBIDDEN_RULE_KEYS.has(reason) || !/^[a-z0-9_]+$/.test(reason)) {
      throw new AdminError(`奖励规则键名 "${reason}" 仅允许小写字母、数字和下划线`);
    }
    integer(rule.amount, `${reason} 单次奖励`);
    integer(rule.daily_cap, `${reason} 每日上限`);
    if (rule.amount < 0 || rule.daily_cap < 0) throw new AdminError(`${reason} 奖励数值不能为负数`);
    if (rule.amount > 5000 || rule.daily_cap > 20000) {
      throw new AdminError(`${reason} 奖励数值超出安全上限`);
    }
    sanitized[reason] = rule;
  }
  if (!usingRemote()) {
    const store = loadStore();
    store.rewardRules = sanitized;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig("reward_rules", sanitized, "Generic reward amounts and daily caps by reason");
}

// ============================================================
// Remote Client Ops & Paywall Config
// ============================================================
function resolvePlatformAdOps(
  base: Partial<ClientOpsConfig>,
  override: unknown
) {
  const fallback = {
    ads_enabled: typeof base.ads_enabled === "boolean" ? base.ads_enabled : defaultClientOpsConfig.ads_enabled,
    splash_ads_enabled:
      typeof base.splash_ads_enabled === "boolean" ? base.splash_ads_enabled : defaultClientOpsConfig.splash_ads_enabled,
    interstitial_ads_enabled:
      typeof base.interstitial_ads_enabled === "boolean"
        ? base.interstitial_ads_enabled
        : defaultClientOpsConfig.interstitial_ads_enabled,
    rewarded_ads_enabled:
      typeof base.rewarded_ads_enabled === "boolean"
        ? base.rewarded_ads_enabled
        : defaultClientOpsConfig.rewarded_ads_enabled,
    intro_ad_free_sessions:
      typeof base.intro_ad_free_sessions === "number"
        ? base.intro_ad_free_sessions
        : defaultClientOpsConfig.intro_ad_free_sessions,
    hot_start_splash_cooldown_seconds:
      typeof base.hot_start_splash_cooldown_seconds === "number"
        ? base.hot_start_splash_cooldown_seconds
        : defaultClientOpsConfig.hot_start_splash_cooldown_seconds,
    interstitial_cooldown_seconds:
      typeof base.interstitial_cooldown_seconds === "number"
        ? base.interstitial_cooldown_seconds
        : defaultClientOpsConfig.interstitial_cooldown_seconds,
    interstitial_daily_cap:
      typeof base.interstitial_daily_cap === "number"
        ? base.interstitial_daily_cap
        : defaultClientOpsConfig.interstitial_daily_cap,
  };
  if (!isPlainObject(override)) return fallback;
  return {
    ...fallback,
    ...override,
  };
}

function validatePlatformAdOps(
  label: string,
  cfg: NonNullable<ClientOpsConfig["android"]>
) {
  integer(cfg.intro_ad_free_sessions, `${label} 新用户免全屏广告会话数`);
  if (cfg.intro_ad_free_sessions < 0 || cfg.intro_ad_free_sessions > 20) {
    throw new AdminError(`${label} 新用户免全屏广告会话数须在 0 到 20 之间`);
  }
  integer(cfg.hot_start_splash_cooldown_seconds, `${label} 热启动开屏冷却秒数`);
  if (cfg.hot_start_splash_cooldown_seconds < 1 || cfg.hot_start_splash_cooldown_seconds > 86400) {
    throw new AdminError(`${label} 热启动开屏冷却秒数须在 1 到 86400 之间`);
  }
  integer(cfg.interstitial_cooldown_seconds, `${label} 插屏全局冷却秒数`);
  if (cfg.interstitial_cooldown_seconds < 1 || cfg.interstitial_cooldown_seconds > 86400) {
    throw new AdminError(`${label} 插屏全局冷却秒数须在 1 到 86400 之间`);
  }
  integer(cfg.interstitial_daily_cap, `${label} 插屏每日次数上限`);
  if (cfg.interstitial_daily_cap < 0 || cfg.interstitial_daily_cap > 200) {
    throw new AdminError(`${label} 插屏每日次数上限须在 0 到 200 之间（0 表示禁用）`);
  }
}

function normalizeClientOpsConfig(raw: Partial<ClientOpsConfig>): ClientOpsConfig {
  const android = resolvePlatformAdOps(raw, raw.android);
  const ios = resolvePlatformAdOps(raw, raw.ios);
  return {
    ...defaultClientOpsConfig,
    ...raw,
    ...android,
    android,
    ios,
    maintenance_message_i18n: {
      ...defaultClientOpsConfig.maintenance_message_i18n,
      ...(isPlainObject(raw.maintenance_message_i18n) ? raw.maintenance_message_i18n : {}),
    },
  };
}

export async function loadClientOpsConfig(): Promise<ClientOpsConfig> {
  if (!usingRemote()) {
    const store = loadStore();
    return normalizeClientOpsConfig(store.clientOpsConfig ?? {});
  }
  const entry = await getRemoteConfigEntry<Partial<ClientOpsConfig>>("client_ops_config");
  const raw = entry.exists && isPlainObject(entry.value) ? entry.value : {};
  return normalizeClientOpsConfig(raw);
}

export async function saveClientOpsConfig(cfg: ClientOpsConfig) {
  const android = resolvePlatformAdOps(cfg, cfg.android);
  const ios = resolvePlatformAdOps(cfg, cfg.ios);
  validatePlatformAdOps("Android", android);
  validatePlatformAdOps("iOS", ios);
  integer(cfg.min_supported_android_version_code, "Android 最低版本构建号");
  if (cfg.min_supported_android_version_code < 1) {
    throw new AdminError("Android 最低版本构建号不能小于 1");
  }
  integer(cfg.min_supported_ios_build, "iOS 最低版本构建号");
  if (cfg.min_supported_ios_build < 1) {
    throw new AdminError("iOS 最低版本构建号不能小于 1");
  }

  // Keep top-level ad fields mirrored to Android for backward compatibility with older Android releases.
  const normalized: ClientOpsConfig = {
    ...cfg,
    ...android,
    android,
    ios,
  };

  if (!usingRemote()) {
    const store = loadStore();
    store.clientOpsConfig = normalized;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig(
    "client_ops_config",
    normalized,
    "Remote ad switches, per-platform frequency controls, minimum version gate, and maintenance notice"
  );
}

export async function loadPaywallConfig(): Promise<PaywallConfig> {
  if (!usingRemote()) {
    const store = loadStore();
    return {
      ...defaultPaywallConfig,
      ...(store.paywallConfig ?? {}),
    };
  }
  const entry = await getRemoteConfigEntry<Partial<PaywallConfig>>("paywall_config");
  const raw = entry.exists && isPlainObject(entry.value) ? entry.value : {};
  return {
    ...defaultPaywallConfig,
    ...raw,
  };
}

export async function savePaywallConfig(cfg: PaywallConfig) {
  integer(cfg.default_trial_days, "默认试用天数");
  if (cfg.default_trial_days < 0 || cfg.default_trial_days > 90) {
    throw new AdminError("默认试用天数须在 0 到 90 之间");
  }
  integer(cfg.winback_cooldown_days, "挽留优惠冷却天数");
  if (cfg.winback_cooldown_days < 1 || cfg.winback_cooldown_days > 365) {
    throw new AdminError("挽留优惠冷却天数须在 1 到 365 之间");
  }
  if (!["annual", "monthly", "lifetime"].includes(cfg.highlight_plan)) {
    throw new AdminError("主推方案仅支持 annual / monthly / lifetime");
  }

  if (!usingRemote()) {
    const store = loadStore();
    store.paywallConfig = cfg;
    saveStore(store);
    return;
  }
  await upsertRemoteConfig(
    "paywall_config",
    cfg,
    "Paywall display and winback defaults when store prices are unavailable"
  );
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
  const id = input.id.trim();
  const slug = input.slug.trim();
  if (!id || !slug) throw new AdminError("活动 ID 和 Slug 不能为空");
  validateTimeWindow(input.available_from, input.available_until, "开始时间", "结束时间");
  const validatedTiers = validateEventTiers(input.tiers);
  const payload: SeasonalEvent = { ...input, id, slug, tiers: validatedTiers };

  if (!usingRemote()) {
    const store = loadStore();
    const conflict = store.events.find((item) => item.slug === slug && item.id !== id);
    if (conflict) {
      throw new AdminError(`活动 Slug "${slug}" 已被其他活动使用`);
    }
    const idx = store.events.findIndex((item) => item.id === payload.id);
    if (idx >= 0) store.events[idx] = payload;
    else store.events.push(payload);
    saveStore(store);
    return;
  }

  const slugRows = (await supabase(
    `/rest/v1/seasonal_events?slug=eq.${encodeURIComponent(slug)}&select=id&limit=2`
  )) as Array<{ id: string }>;
  if (slugRows.some((row) => row.id !== id)) {
    throw new AdminError(`活动 Slug "${slug}" 已被其他活动使用`);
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

export async function upsertAnnouncement(input: Announcement): Promise<string> {
  if (!ANNOUNCEMENT_KINDS.includes(input.kind)) {
    throw new AdminError("公告类型仅支持 announcement、penguin_letter 或 compensation", {
      retryableIdempotency: true,
    });
  }
  integer(input.gift_fish, "附赠小鱼干");
  if (input.gift_fish < 0) {
    throw new AdminError("附赠小鱼干不能是负数", { retryableIdempotency: true });
  }
  if (input.gift_fish > 5000) {
    throw new AdminError("单条公告附赠小鱼干不能超过 5000", { retryableIdempotency: true });
  }
  validateTimeWindow(input.starts_at, input.ends_at, "开始时间", "结束时间");

  const giftItemId = input.gift_item_id?.trim() || null;

  if (!usingRemote()) {
    const store = loadStore();
    if (giftItemId && !store.shopItems.some((item) => item.id === giftItemId)) {
      throw new AdminError(`附赠道具 "${giftItemId}" 不存在`, { retryableIdempotency: true });
    }
    const id = input.id.trim() || crypto.randomUUID();
    const next: Announcement = { ...input, id, gift_item_id: giftItemId };
    const idx = store.announcements.findIndex((item) => item.id === id);
    if (idx >= 0) store.announcements[idx] = next;
    else store.announcements.unshift(next);
    saveStore(store);
    return id;
  }

  if (giftItemId) {
    const itemRows = (await supabase(
      `/rest/v1/shop_items?id=eq.${encodeURIComponent(giftItemId)}&select=id&limit=1`
    )) as Array<{ id: string }>;
    if (!itemRows[0]) {
      throw new AdminError(`附赠道具 "${giftItemId}" 不存在`, { retryableIdempotency: true });
    }
  }

  const id = input.id.trim() || crypto.randomUUID();
  const payload: Announcement = { ...input, id, gift_item_id: giftItemId };
  await supabase("/rest/v1/announcements?on_conflict=id", {
    method: "POST",
    headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
    body: JSON.stringify(payload),
  });
  return id;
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
  validateTimeWindow(
    input.available_from ?? null,
    input.available_until ?? null,
    "开始上架时间",
    "结束上架时间"
  );
  const validatedCanvas = validateCanvasDocument(input.canvas_json);
  const payload: CuratedTemplate = {
    ...input,
    available_from: input.available_from ?? null,
    available_until: input.available_until ?? null,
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
function sortItemSales(items: ItemSalesStat[]): ItemSalesStat[] {
  return items.sort((a, b) => {
    if (b.total_fish !== a.total_fish) return b.total_fish - a.total_fish;
    if (b.purchase_count !== a.purchase_count) return b.purchase_count - a.purchase_count;
    return b.total_quantity - a.total_quantity;
  });
}

function normalizeAnalyticsItemMeta(
  rawItemId: unknown,
  itemMetaMap: Map<string, ShopItem>
): {
  itemId: string;
  title: string;
  kind: ShopItem["kind"];
  isGachaPrize: boolean;
} {
  const itemId =
    typeof rawItemId === "string" && rawItemId.trim() ? rawItemId.trim() : "unknown";
  const def = itemMetaMap.get(itemId);
  const isGachaPrize = def
    ? isGachaPoolPrize(def)
    : itemId.startsWith("gacha_") && itemId !== "gacha_antarctic_box";
  const kind = def?.kind ?? (itemId === "gacha_antarctic_box" ? "gacha" : "decor");
  const title = def?.title_i18n.zh || def?.title_i18n.en || itemId;
  return { itemId, title, kind, isGachaPrize };
}

function collectLocalItemAndGachaStats(
  shopItems: ShopItem[],
  ledgerByReason: Array<{ reason_type: string; total_delta: number; tx_count: number }>
): {
  itemSales: ItemSalesStat[];
  totalItemPurchases: number;
  totalItemFishSpent: number;
  gachaStats: AnalyticsOverview["gachaStats"];
} {
  const itemMeta = new Map(shopItems.map((item) => [item.id, item]));
  const statMap = new Map<string, ItemSalesStat>();

  function ensureStat(rawItemId: unknown): ItemSalesStat {
    const { itemId, title, kind, isGachaPrize } = normalizeAnalyticsItemMeta(rawItemId, itemMeta);
    const existing = statMap.get(itemId);
    if (existing) return existing;
    const created: ItemSalesStat = {
      item_id: itemId,
      title,
      kind,
      is_gacha_prize: isGachaPrize,
      owned_users: 0,
      total_quantity: 0,
      purchase_count: 0,
      total_fish: 0,
    };
    statMap.set(itemId, created);
    return created;
  }

  let gachaPrizesIssued = 0;
  const store = loadStore();
  for (const rows of Object.values(store.userItems ?? {})) {
    if (!Array.isArray(rows)) continue;
    for (const row of rows) {
      const qty = toFiniteNumber(row?.quantity);
      if (qty <= 0) continue;
      const stat = ensureStat(row?.item_id);
      stat.owned_users += 1;
      stat.total_quantity += qty;
      if (stat.is_gacha_prize) {
        gachaPrizesIssued += qty;
      }
    }
  }
  for (const row of store.ledger) {
    if (row.reason_type === "item_purchase" && row.ref_id) {
      const stat = ensureStat(row.ref_id);
      stat.purchase_count += 1;
      stat.total_fish += Math.abs(toFiniteNumber(row.delta));
    }
  }

  const gachaPullRow = ledgerByReason.find((r) => r.reason_type === "gacha_pull");
  const gachaRefundRow = ledgerByReason.find((r) => r.reason_type === "gacha_refund");
  const itemPurchaseRow = ledgerByReason.find((r) => r.reason_type === "item_purchase");

  const pullCount = gachaPullRow?.tx_count ?? 0;
  const grossFishSpent = Math.abs(gachaPullRow?.total_delta ?? 0);
  const refundCount = gachaRefundRow?.tx_count ?? 0;
  const refundFish = Math.max(0, gachaRefundRow?.total_delta ?? 0);

  const itemSales = sortItemSales(Array.from(statMap.values()));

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
  const itemMetaMap = new Map(shopItems.map((item) => [item.id, item]));

  if (usingRemote()) {
    const rpc = await fetchAnalyticsOverviewRpc();
    const totalUsers = parseOptionalFiniteNumber(rpc?.total_users);
    if (!rpc || totalUsers === null) {
      throw new AdminError("数据概览统计接口返回异常，请稍后重试");
    }

    const ledgerByReason = (Array.isArray(rpc.ledger_by_reason) ? rpc.ledger_by_reason : []).map((r) => ({
      reason_type: typeof r?.reason_type === "string" ? r.reason_type : "unknown",
      total_delta: toFiniteNumber(r?.total_delta),
      tx_count: toFiniteNumber(r?.tx_count),
    }));
    const packSales = (Array.isArray(rpc.pack_sales) ? rpc.pack_sales : []).map((s) => {
      const packId =
        typeof s?.pack_id === "string" && s.pack_id.trim() ? s.pack_id.trim() : "unknown";
      return {
        pack_id: packId,
        title: packTitleMap.get(packId) ?? packId,
        count: toFiniteNumber(s?.count),
        total_fish: toFiniteNumber(s?.total_fish),
      };
    });
    const itemSales = sortItemSales(
      (Array.isArray(rpc.item_sales) ? rpc.item_sales : []).map((row) => {
        const { itemId, title, kind, isGachaPrize } = normalizeAnalyticsItemMeta(
          row?.item_id,
          itemMetaMap
        );
        return {
          item_id: itemId,
          title,
          kind,
          is_gacha_prize: isGachaPrize,
          owned_users: toFiniteNumber(row?.owned_users),
          total_quantity: toFiniteNumber(row?.total_quantity),
          purchase_count: toFiniteNumber(row?.count),
          total_fish: toFiniteNumber(row?.total_fish),
        };
      })
    );

    const gachaPullRow = ledgerByReason.find((r) => r.reason_type === "gacha_pull");
    const gachaRefundRow = ledgerByReason.find((r) => r.reason_type === "gacha_refund");
    const itemPurchaseRow = ledgerByReason.find((r) => r.reason_type === "item_purchase");

    const itemSalesFishSum = itemSales.reduce((sum, s) => sum + s.total_fish, 0);
    const parsedItemPurchases = parseOptionalFiniteNumber(rpc.total_item_purchases);
    const totalItemPurchases =
      parsedItemPurchases !== null
        ? parsedItemPurchases
        : itemPurchaseRow?.tx_count ?? itemSales.reduce((sum, s) => sum + s.purchase_count, 0);
    const parsedItemFishSpent = parseOptionalFiniteNumber(rpc.total_item_fish_spent);
    const totalItemFishSpent =
      parsedItemFishSpent !== null ? parsedItemFishSpent : itemSalesFishSum;

    const parsedGachaPulls = parseOptionalFiniteNumber(rpc.total_gacha_pulls);
    const pullCount = parsedGachaPulls !== null ? parsedGachaPulls : gachaPullRow?.tx_count ?? 0;
    const grossFishSpent = Math.abs(gachaPullRow?.total_delta ?? 0);
    const refundCount = gachaRefundRow?.tx_count ?? 0;
    const refundFish = Math.max(0, gachaRefundRow?.total_delta ?? 0);
    const parsedPrizesIssued = parseOptionalFiniteNumber(rpc.total_gacha_prizes_issued);
    const totalPrizesIssued =
      parsedPrizesIssued !== null
        ? parsedPrizesIssued
        : itemSales
            .filter((s) => s.is_gacha_prize)
            .reduce((sum, s) => sum + s.total_quantity, 0);

    return {
      totalUsers,
      proUsers: toFiniteNumber(rpc.pro_users),
      totalFishCirculation: toFiniteNumber(rpc.total_fish_circulation),
      totalPackPurchases: toFiniteNumber(rpc.total_pack_purchases),
      totalItemPurchases,
      totalItemFishSpent,
      totalEvents7d: toFiniteNumber(rpc.total_events_7d),
      eventCounts: (Array.isArray(rpc.event_counts) ? rpc.event_counts : []).map((e) => ({
        event_name: typeof e?.event_name === "string" ? e.event_name : "unknown",
        count: toFiniteNumber(e?.count),
      })),
      ledgerByReason,
      packSales,
      itemSales,
      gachaStats: {
        pullCount,
        grossFishSpent,
        refundCount,
        refundFish,
        netFishSpent: Math.max(0, grossFishSpent - refundFish),
        totalPrizesIssued,
      },
    };
  }

  const packSalesMap = await listPackSales();
  const store = loadStore();
  const users = store.users;
  const ledger = store.ledger;
  const events: AnalyticsEvent[] = store.analyticsEvents;

  const eventMap = new Map<string, number>();
  for (const ev of events) {
    eventMap.set(ev.event_name, (eventMap.get(ev.event_name) ?? 0) + 1);
  }

  const ledgerMap = new Map<string, { total_delta: number; tx_count: number }>();
  for (const row of ledger) {
    const cur = ledgerMap.get(row.reason_type) ?? { total_delta: 0, tx_count: 0 };
    cur.total_delta += toFiniteNumber(row.delta);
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

  const extra = collectLocalItemAndGachaStats(shopItems, ledgerByReason);

  return {
    totalUsers: users.length,
    proUsers: users.filter((u) => isActiveProUser(u)).length,
    totalFishCirculation: users.reduce((sum, u) => sum + toFiniteNumber(u.fish_balance), 0),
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

export function readUpload(name: string): Buffer | null {
  if (
    typeof name !== "string" ||
    !name ||
    name.includes("/") ||
    name.includes("\\") ||
    name.includes("..") ||
    name.includes("\u0000") ||
    name !== path.basename(name)
  ) {
    return null;
  }
  const uploadsRoot = path.resolve(getUploadsDir());
  const full = path.resolve(uploadsRoot, name);
  if (!full.startsWith(`${uploadsRoot}${path.sep}`)) return null;
  try {
    const lstat = fs.lstatSync(full);
    if (!lstat.isFile() || lstat.isSymbolicLink()) return null;
    const realRoot = fs.realpathSync(uploadsRoot);
    const realFull = fs.realpathSync(full);
    if (!realFull.startsWith(`${realRoot}${path.sep}`)) return null;
    return fs.readFileSync(realFull);
  } catch {
    return null;
  }
}

export async function checkDistributedLoginRateLimit(
  bucketKey: string,
  mode: "check" | "record_failure" | "clear"
): Promise<{ allowed: boolean } | null> {
  if (!usingRemote()) return null;
  try {
    const res = (await supabase("/rest/v1/rpc/service_check_admin_rate_limit", {
      method: "POST",
      body: JSON.stringify({
        p_bucket_key: bucketKey,
        p_max_attempts: 5,
        p_window_seconds: 600,
        p_mode: mode,
      }),
    })) as { allowed?: boolean } | null;
    if (res && typeof res.allowed === "boolean") {
      return { allowed: res.allowed };
    }
    return null;
  } catch {
    return null;
  }
}

export async function claimDistributedIdempotencyKey(
  scope: string,
  nonce: string,
  ttlSeconds: number = 600
): Promise<boolean | null> {
  if (!usingRemote()) return null;
  try {
    const res = (await supabase("/rest/v1/rpc/service_claim_admin_idempotency_key", {
      method: "POST",
      body: JSON.stringify({
        p_scope: scope,
        p_nonce: nonce,
        p_ttl_seconds: ttlSeconds,
      }),
    })) as { claimed?: boolean } | null;
    if (res && typeof res.claimed === "boolean") {
      return res.claimed;
    }
    return null;
  } catch {
    return null;
  }
}
