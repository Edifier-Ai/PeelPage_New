"use server";

import { createHash, timingSafeEqual } from "crypto";
import { revalidatePath } from "next/cache";
import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import {
  ADMIN_COOKIE_NAME,
  ADMIN_SESSION_TTL_SECONDS,
  claimActionIdempotencyKey,
  clearLoginFailures,
  createAdminSessionToken,
  getSessionCookieSecure,
  isLoginRateLimited,
  isValidIdempotencyKey,
  recordLoginFailure,
  releaseActionIdempotencyKey,
  requireAdminSession,
  resolveClientKeyFromHeaders,
  revokeAdminSessionToken,
} from "@/lib/auth";
import {
  adjustFish,
  checkDistributedLoginRateLimit,
  claimDistributedIdempotencyKey,
  createPack,
  deleteAnnouncement,
  deleteEvent,
  deletePack,
  deleteShopItem,
  deleteStickerItem,
  deleteTemplate,
  deleteUserAccount,
  grantPack,
  grantPro,
  handleAdReport,
  handleUserReport,
  listAnnouncements,
  listEvents,
  listPacks,
  listShopItems,
  listTemplates,
  loadAchievements,
  loadClientOpsConfig,
  loadPaywallConfig,
  loadQuests,
  loadRewardRules,
  loadRules,
  MAX_UPLOAD_BYTES,
  recordAuditLog,
  revokePro,
  saveAchievements,
  saveClientOpsConfig,
  savePaywallConfig,
  saveQuests,
  saveRewardRules,
  saveRules,
  saveStickerItemUpload,
  saveUpload,
  updatePack,
  upsertAnnouncement,
  upsertEvent,
  upsertShopItem,
  upsertStickerItem,
  upsertTemplate,
} from "@/lib/backend";
import {
  manualControlBackendVm,
  overrideBudgetCircuit,
  runMonitorCheck,
  saveMonitorConfig,
  sendMonitorTestAlert,
} from "@/lib/monitor";
import {
  ACHIEVEMENT_METRICS,
  AdminError,
  ANNOUNCEMENT_KINDS,
  buildItemsPath,
  type ActionResult,
  DEFAULT_CANVAS_DOCUMENT,
  LOCALES,
  type AchievementMetric,
  type AnnouncementKind,
  type ClientOpsConfig,
  type EconomyRules,
  type PaywallConfig,
  type RewardRules,
  type ShopItemKind,
} from "@/lib/types";

// Keep regular form submissions and inline drawer actions on the same validation path.
function respond(form: FormData, path: string, result: ActionResult): ActionResult {
  if (form.get("_inline") === "1") return result;
  const destination = path === "/items" ? buildItemsPath(form.get("active_kind"))
    : path === "/users" ? `/users?q=${encodeURIComponent(String(form.get("code") || ""))}`
    : path;
  const query = result.ok ? "saved=1" : `error=${encodeURIComponent(result.error)}`;
  redirect(`${destination}${destination.includes("?") ? "&" : "?"}${query}`);
}

function fail(error: unknown): ActionResult {
  if (error instanceof AdminError) return { ok: false, error: error.message };
  console.error(error);
  return { ok: false, error: "保存失败，请稍后重试" };
}

function done(paths: string[], message?: string): ActionResult {
  for (const path of paths) revalidatePath(path);
  revalidatePath("/");
  revalidatePath("/audit");
  return { ok: true, message };
}

function rejectDuplicateId(formData: FormData, existing: unknown, label: string) {
  if (formData.get("is_new") === "1" && existing) {
    throw new AdminError(`${label}已存在，请更换`);
  }
}

function readI18n(
  formData: FormData,
  prefix: string,
  existing: Record<string, string> = {}
): Record<string, string> {
  const result: Record<string, string> = { ...existing };
  for (const locale of LOCALES) {
    const fieldName = `${prefix}_${locale}`;
    if (!formData.has(fieldName)) continue;
    const raw = String(formData.get(fieldName) ?? "").replace(/\r\n/g, "\n");
    if (raw.trim().length > 0) {
      result[locale] = raw.trim();
    } else {
      delete result[locale];
    }
  }
  return result;
}

function requireBilingualOnCreate(
  i18n: Record<string, string>,
  isNew: boolean,
  label: string
) {
  if (isNew) {
    if (!i18n.en?.trim() || !i18n.zh?.trim()) {
      throw new AdminError(`新建记录请至少填写英文 (en) 与中文 (zh) ${label}`);
    }
    return;
  }
  const hasAny = Object.values(i18n).some((value) => Boolean(value?.trim()));
  if (!hasAny) {
    throw new AdminError(`请至少保留一个语种的${label}`);
  }
}

function parseOptionalTimestamp(raw: FormDataEntryValue | null, label: string): string | null {
  const str = String(raw ?? "").trim();
  if (!str) return null;
  const parsed = new Date(str);
  if (Number.isNaN(parsed.getTime())) {
    throw new AdminError(`${label}格式不合法`);
  }
  return parsed.toISOString();
}

function parseRequiredTimestamp(raw: FormDataEntryValue | null, label: string): string {
  const iso = parseOptionalTimestamp(raw, label);
  if (!iso) {
    throw new AdminError(`请填写${label}`);
  }
  return iso;
}

function parseJSON<T>(raw: FormDataEntryValue | null, fallback: T, label: string): T {
  const str = String(raw || "").trim();
  if (!str) return fallback;
  try {
    return JSON.parse(str) as T;
  } catch {
    throw new AdminError(`${label} 必须是合法 JSON`);
  }
}

function requireValidIdempotencyKey(formData: FormData): string {
  const raw = formData.get("idempotency_key");
  const nonce = typeof raw === "string" ? raw.trim() : "";
  if (!isValidIdempotencyKey(nonce)) {
    throw new AdminError("缺少有效的防重令牌，请刷新页面后重试");
  }
  return nonce;
}

async function runWithIdempotency<T>(
  scope: string,
  nonce: string,
  fn: () => Promise<T>
): Promise<T> {
  const remoteClaim = await claimDistributedIdempotencyKey(scope, nonce);
  if (remoteClaim === false) {
    throw new AdminError("请勿重复提交同一笔操作");
  }
  if (!claimActionIdempotencyKey(scope, nonce, Date.now())) {
    throw new AdminError("请勿重复提交同一笔操作");
  }
  try {
    return await fn();
  } catch (error) {
    if (error instanceof AdminError && error.retryableIdempotency) {
      releaseActionIdempotencyKey(scope, nonce);
    }
    throw error;
  }
}

function constantTimeEquals(a: string, b: string): boolean {
  const hashA = createHash("sha256").update(a, "utf8").digest();
  const hashB = createHash("sha256").update(b, "utf8").digest();
  return timingSafeEqual(hashA, hashB);
}

async function resolveClientKey(): Promise<string> {
  const reqHeaders = await headers();
  return resolveClientKeyFromHeaders(reqHeaders);
}

export async function login(formData: FormData) {
  const nowMs = Date.now();
  const email = String(formData.get("email") || "").trim();
  const password = String(formData.get("password") || "");
  const rawClientKey = await resolveClientKey();
  // Scope direct bucket by lowercase email to prevent unauthenticated global DoS when proxy trust is off.
  const rateLimitKey = rawClientKey === "direct"
    ? `direct:${email.toLowerCase().slice(0, 80) || "empty"}`
    : rawClientKey;

  const remoteCheck = await checkDistributedLoginRateLimit(rateLimitKey, "check");
  if ((remoteCheck && !remoteCheck.allowed) || isLoginRateLimited(rateLimitKey, nowMs)) {
    console.warn("[peelpage-admin] Login rate limited", { bucket: rateLimitKey });
    redirect("/login?error=rate");
  }

  const configuredPassword = (process.env.ADMIN_PASSWORD || "").trim();
  const allowDevDefault =
    process.env.ALLOW_DEV_DEFAULT_PASSWORD === "1" && process.env.NODE_ENV !== "production";
  if (!configuredPassword && !allowDevDefault) {
    redirect("/login?error=config");
  }

  const expectedEmail = (process.env.ADMIN_EMAIL || "admin@poyocraft.com").trim();
  const expectedPassword = configuredPassword || "peelpage-admin";

  // Evaluate both comparisons unconditionally to avoid timing side channels via short-circuiting.
  const emailMatches = constantTimeEquals(email, expectedEmail);
  const passwordMatches = constantTimeEquals(password, expectedPassword);
  if (!emailMatches || !passwordMatches) {
    recordLoginFailure(rateLimitKey, nowMs);
    await checkDistributedLoginRateLimit(rateLimitKey, "record_failure");
    console.warn("[peelpage-admin] Failed admin login attempt", { bucket: rateLimitKey });
    redirect("/login?error=1");
  }

  clearLoginFailures(rateLimitKey);
  await checkDistributedLoginRateLimit(rateLimitKey, "clear");
  let token: string;
  try {
    token = await createAdminSessionToken(email);
  } catch {
    redirect("/login?error=secret");
  }
  const jar = await cookies();
  jar.set(ADMIN_COOKIE_NAME, token, {
    httpOnly: true,
    sameSite: "strict",
    secure: getSessionCookieSecure(),
    path: "/",
    maxAge: ADMIN_SESSION_TTL_SECONDS,
  });
  await recordAuditLog({
    adminEmail: email,
    actionType: "admin_login",
    note: "管理员登录成功",
    payload: { client: rawClientKey },
  }).catch(() => {});
  redirect("/");
}

export async function logout() {
  const jar = await cookies();
  const existingToken = jar.get(ADMIN_COOKIE_NAME)?.value;
  await revokeAdminSessionToken(existingToken);
  jar.delete(ADMIN_COOKIE_NAME);
  redirect("/login");
}

// ============================================================
// Packs
// ============================================================
export async function savePack(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  const isNew = formData.get("is_new") === "1";
  const id = String(formData.get("id") || "").trim();
  try {
    const packs = await listPacks();
    const saleRaw = String(formData.get("sale_price_fish") || "").trim();
    const salePrice = saleRaw ? Number(saleRaw) : null;
    const saleUntil = parseOptionalTimestamp(formData.get("sale_until"), "促销截止时间");
    const badgeTag = String(formData.get("badge_tag") || "").trim() || null;

    if (isNew) {
      const slug = String(formData.get("slug") || "").trim();
      const existingBySlug = packs.find((pack) => pack.slug === slug);
      rejectDuplicateId(formData, existingBySlug, "贴纸包 Slug");
      const title = readI18n(formData, "title", {});
      const description = readI18n(formData, "desc", {});
      requireBilingualOnCreate(title, true, "标题");
      const created = await createPack({
        slug,
        category: String(formData.get("category") || "sticker_pack"),
        title_i18n: title,
        description_i18n: description,
        cover_image_url: "",
        badge_tag: badgeTag,
        regular_price_fish: Number(formData.get("regular")),
        pro_price_fish: Number(formData.get("pro")),
        sale_price_fish: salePrice,
        sale_until: saleUntil,
        is_pro_exclusive: formData.get("exclusive") === "on",
        status: String(formData.get("status") || "draft"),
        sort_order: Number(formData.get("sort_order") || 100),
        available_from: parseOptionalTimestamp(formData.get("available_from"), "开始上架时间"),
        available_until: parseOptionalTimestamp(formData.get("available_until"), "结束上架时间"),
        author_name: String(formData.get("author_name") || "PeelPage Studio").trim(),
        author_url: String(formData.get("author_url") || "").trim(),
      });
      await recordAuditLog({
        adminEmail: session.sub,
        actionType: "create_pack",
        note: `新建贴纸包 ${created.slug} (${created.id})`,
        payload: {
          pack_id: created.id,
          slug: created.slug,
          category: created.category,
          status: created.status,
          regular_price_fish: created.regular_price_fish,
          pro_price_fish: created.pro_price_fish,
        },
      });
    } else {
      const current = packs.find((pack) => pack.id === id);
      if (!current) throw new AdminError("未找到该贴纸包");
      const title = readI18n(formData, "title", current.title_i18n);
      const description = readI18n(formData, "desc", current.description_i18n);
      requireBilingualOnCreate(title, false, "标题");
      const nextPack = {
        ...current,
        category: String(formData.get("category") || current.category),
        badge_tag: formData.has("badge_tag") ? badgeTag : current.badge_tag,
        title_i18n: title,
        description_i18n: description,
        regular_price_fish: Number(formData.get("regular")),
        pro_price_fish: Number(formData.get("pro")),
        sale_price_fish: formData.has("sale_price_fish") ? salePrice : current.sale_price_fish ?? null,
        sale_until: formData.has("sale_until") ? saleUntil : current.sale_until ?? null,
        is_pro_exclusive: formData.get("exclusive") === "on",
        status: String(formData.get("status") || "draft"),
        sort_order: Number(formData.get("sort_order") || current.sort_order),
        available_from: parseOptionalTimestamp(formData.get("available_from"), "开始上架时间"),
        available_until: parseOptionalTimestamp(formData.get("available_until"), "结束上架时间"),
        author_name: String(formData.get("author_name") || "").trim(),
        author_url: String(formData.get("author_url") || "").trim(),
      };
      await updatePack(nextPack);
      await recordAuditLog({
        adminEmail: session.sub,
        actionType: "update_pack",
        note: `更新贴纸包 ${current.slug} (${id})`,
        payload: {
          pack_id: id,
          slug: current.slug,
          status: nextPack.status,
          regular_price_fish: nextPack.regular_price_fish,
          pro_price_fish: nextPack.pro_price_fish,
          sale_price_fish: nextPack.sale_price_fish,
        },
      });
    }
  } catch (error) {
    return respond(formData, "/packs", fail(error));
  }
  return respond(formData, "/packs", done(["/packs"]));
}

export async function deletePackAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  const id = String(formData.get("id") || "").trim();
  try {
    await deletePack(id);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_pack",
      note: `删除贴纸包 ${id}`,
      payload: { pack_id: id },
    });
  } catch (error) {
    return respond(formData, "/packs", fail(error));
  }
  return respond(formData, "/packs", done(["/packs"]));
}

export async function uploadCover(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  const id = String(formData.get("id") || "").trim();
  const file = formData.get("file");
  try {
    if (!(file instanceof File) || file.size === 0) throw new AdminError("请选择一张 PNG、JPEG 或 WebP 图片");
    if (file.size > MAX_UPLOAD_BYTES) throw new AdminError("封面文件大小不能超过 5MB");
    const bytes = Buffer.from(await file.arrayBuffer());
    const uploaded = await saveUpload(id, bytes, file.name || "sticker.png");
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upload_pack_cover",
      note: `上传封面 ${uploaded.filename} → ${id}`,
      payload: {
        pack_id: id,
        filename: uploaded.filename,
        mime: uploaded.mime,
        bytes: uploaded.bytes,
        via: "server_action",
      },
    });
  } catch (error) {
    return respond(formData, "/packs", fail(error));
  }
  return respond(formData, "/packs", done(["/packs"]));
}

export async function saveStickerItemAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  const packId = String(formData.get("pack_id") || "").trim();
  const itemKey = String(formData.get("item_key") || "").trim();
  const sortOrder = Number(formData.get("sort_order") || 0);
  const isMoodEligible = formData.get("is_mood_eligible") === "on";
  const file = formData.get("file");
  try {
    if (file instanceof File && file.size > 0) {
      if (file.size > MAX_UPLOAD_BYTES) throw new AdminError("贴纸文件大小不能超过 5MB");
      const bytes = Buffer.from(await file.arrayBuffer());
      const uploaded = await saveStickerItemUpload(packId, itemKey, bytes, {
        isMoodEligible,
        sortOrder,
      });
      await recordAuditLog({
        adminEmail: session.sub,
        actionType: "upload_sticker_item",
        note: `上传贴纸 ${itemKey} → ${packId}`,
        payload: {
          pack_id: packId,
          item_key: itemKey,
          image_url: uploaded.imageUrl,
          bytes: uploaded.bytes,
        },
      });
    } else {
      const existingPacks = await listPacks();
      const existingItem = existingPacks
        .find((p) => p.id === packId)
        ?.items.find((i) => i.item_key === itemKey);
      await upsertStickerItem(packId, {
        item_key: itemKey,
        is_mood_eligible: isMoodEligible,
        sort_order: sortOrder,
        image_url: String(formData.get("image_url") || existingItem?.image_url || "").trim(),
        thumbnail_url: String(formData.get("thumbnail_url") || existingItem?.thumbnail_url || "").trim(),
        width_px: existingItem?.width_px ?? 512,
        height_px: existingItem?.height_px ?? 512,
      });
      await recordAuditLog({
        adminEmail: session.sub,
        actionType: "upsert_sticker_item",
        note: `更新贴纸元素 ${itemKey} → ${packId}`,
        payload: { pack_id: packId, item_key: itemKey, sort_order: sortOrder },
      });
    }
  } catch (error) {
    return respond(formData, "/packs", fail(error));
  }
  return respond(formData, "/packs", done(["/packs"]));
}

export async function deleteStickerItemAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  const packId = String(formData.get("pack_id") || "").trim();
  const itemKey = String(formData.get("item_key") || "").trim();
  try {
    await deleteStickerItem(packId, itemKey);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_sticker_item",
      note: `删除贴纸元素 ${itemKey} (${packId})`,
      payload: { pack_id: packId, item_key: itemKey },
    });
  } catch (error) {
    return respond(formData, "/packs", fail(error));
  }
  return respond(formData, "/packs", done(["/packs"]));
}

// ============================================================
// Shop Items CRUD
// ============================================================
export async function saveShopItemAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("商品 ID 不能为空");
    const allItems = await listShopItems();
    const existing = allItems.find((item) => item.id === id);
    rejectDuplicateId(formData, existing, "商品 ID");
    const isNew = !existing;
    const title = readI18n(formData, "title", existing?.title_i18n);
    const description = readI18n(formData, "desc", existing?.description_i18n);
    requireBilingualOnCreate(title, isNew, "商品标题");

    const kind = String(formData.get("kind") || "food") as ShopItemKind;
    const saleRaw = String(formData.get("sale_price_fish") || "").trim();
    const maxOwnedRaw = String(formData.get("max_owned") || "").trim();
    await upsertShopItem({
      id,
      kind,
      title_i18n: title,
      description_i18n: description,
      asset_key: String(formData.get("asset_key") || "").trim(),
      regular_price_fish: Number(formData.get("regular_price_fish")),
      pro_price_fish: Number(formData.get("pro_price_fish")),
      sale_price_fish: saleRaw ? Number(saleRaw) : null,
      sale_until: parseOptionalTimestamp(formData.get("sale_until"), "促销截止时间"),
      is_pro_exclusive: formData.get("is_pro_exclusive") === "on",
      is_available: formData.get("is_available") === "on",
      available_from: parseOptionalTimestamp(formData.get("available_from"), "开始上架时间"),
      available_until: parseOptionalTimestamp(formData.get("available_until"), "结束上架时间"),
      stackable: formData.get("stackable") === "on",
      max_owned: maxOwnedRaw ? Number(maxOwnedRaw) : null,
      sort_order: Number(formData.get("sort_order") ?? 100),
      metadata_json: String(formData.get("metadata_json") || "{}").trim() || "{}",
    });
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upsert_shop_item",
      note: `${isNew ? "新增" : "更新"}商品 ${id}`,
      payload: {
        item_id: id,
        kind,
        is_new: isNew,
      },
    });
  } catch (error) {
    return respond(formData, "/items", fail(error));
  }
  return respond(formData, "/items", done(["/items"]));
}

export async function deleteShopItemAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    await deleteShopItem(id);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_shop_item",
      note: `删除商品 ${id}`,
      payload: { item_id: id },
    });
  } catch (error) {
    return respond(formData, "/items", fail(error));
  }
  return respond(formData, "/items", done(["/items"]));
}

// ============================================================
// Users & Support
// ============================================================
export async function adjustFishAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const nonce = requireValidIdempotencyKey(formData);
    const userId = String(formData.get("userId") || "").trim();
    const delta = Number(formData.get("delta"));
    const reason = String(formData.get("reason") || "");
    if (!userId) throw new AdminError("未找到该用户");
    if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的原因");
    if (!Number.isFinite(delta) || !Number.isInteger(delta)) {
      throw new AdminError("鱼干变动必须是整数");
    }
    if (delta === 0) throw new AdminError("变动不能为 0");
    await runWithIdempotency("adjust_fish", nonce, () =>
      adjustFish(userId, delta, reason, session.sub)
    );
  } catch (error) {
    return respond(formData, "/users", fail(error));
  }
  return respond(formData, "/users", done(["/users"]));
}

export async function grantPackAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const nonce = requireValidIdempotencyKey(formData);
    const userId = String(formData.get("userId") || "").trim();
    const packId = String(formData.get("packId") || "").trim();
    const reason = String(formData.get("reason") || "");
    if (!userId) throw new AdminError("未找到该用户");
    if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的原因");
    if (!packId) throw new AdminError("请选择贴纸包");
    await runWithIdempotency("grant_pack", nonce, () =>
      grantPack(userId, packId, reason, session.sub)
    );
  } catch (error) {
    return respond(formData, "/users", fail(error));
  }
  return respond(formData, "/users", done(["/users"]));
}

export async function grantProAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const nonce = requireValidIdempotencyKey(formData);
    const userId = String(formData.get("userId") || "").trim();
    const days = Number(formData.get("days"));
    const reason = String(formData.get("reason") || "");
    if (!userId) throw new AdminError("未找到该用户");
    if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的原因");
    if (!Number.isFinite(days) || !Number.isInteger(days)) {
      throw new AdminError("天数必须是整数");
    }
    if (days < 1 || days > 366) {
      throw new AdminError("限时 Pro 天数须在 1 到 366 天之间");
    }
    await runWithIdempotency("grant_pro", nonce, () =>
      grantPro(userId, days, reason, session.sub)
    );
  } catch (error) {
    return respond(formData, "/users", fail(error));
  }
  return respond(formData, "/users", done(["/users"]));
}

export async function deleteUserAccountAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const nonce = requireValidIdempotencyKey(formData);
    const userId = String(formData.get("userId") || "").trim();
    const reason = String(formData.get("reason") || "");
    if (!userId) throw new AdminError("未找到该用户");
    if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的删除原因");
    await runWithIdempotency("delete_user_account", nonce, () =>
      deleteUserAccount(userId, reason, session.sub)
    );
  } catch (error) {
    return respond(formData, "/users", fail(error));
  }
  return respond(formData, "/users", done(["/users", "/audit"]));
}

export async function revokeProAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const nonce = requireValidIdempotencyKey(formData);
    const userId = String(formData.get("userId") || "").trim();
    const reason = String(formData.get("reason") || "");
    if (!userId) throw new AdminError("未找到该用户");
    if (reason.trim().length < 2) throw new AdminError("请填写至少两个字的撤销原因");
    await runWithIdempotency("revoke_pro", nonce, () =>
      revokePro(userId, reason, session.sub)
    );
  } catch (error) {
    return respond(formData, "/users", fail(error));
  }
  return respond(formData, "/users", done(["/users", "/audit"], "已撤销该用户的 Pro 会员"));
}

export async function handleUserReportAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const reportId = String(formData.get("report_id") || "").trim();
    const rawStatus = String(formData.get("status") || "resolved").trim();
    const status = rawStatus === "dismissed" ? "dismissed" : "resolved";
    const note = String(formData.get("note") || "");
    const resetPenguinName = formData.get("reset_penguin_name") === "on";
    await handleUserReport({
      reportId,
      status,
      note,
      resetPenguinName,
      actorEmail: session.sub,
    });
  } catch (error) {
    return respond(formData, "/reports", fail(error));
  }
  return respond(formData, "/reports", done(["/reports", "/audit"], "用户举报已处理"));
}

export async function handleAdReportAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const reportId = String(formData.get("report_id") || "").trim();
    const rawStatus = String(formData.get("status") || "resolved").trim();
    const status = rawStatus === "dismissed" ? "dismissed" : "resolved";
    const note = String(formData.get("note") || "");
    await handleAdReport({
      reportId,
      status,
      note,
      actorEmail: session.sub,
    });
  } catch (error) {
    return respond(formData, "/reports", fail(error));
  }
  return respond(formData, "/reports", done(["/reports", "/audit"], "广告举报已处理"));
}

// ============================================================
// Economy & Reward Rules
// ============================================================
export async function saveRulesAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const current = await loadRules();
    const rawProCap = formData.get("pro_daily_journal_fish_cap");
    const rawQuickCheckin = formData.get("quick_checkin_fish");
    const rules: EconomyRules = {
      welcome_bonus_fish: Number(formData.get("welcome_bonus_fish")),
      daily_first_journal_fish: Number(formData.get("daily_first_journal_fish")),
      extra_journal_fish: Number(formData.get("extra_journal_fish")),
      daily_journal_fish_cap: Number(formData.get("daily_journal_fish_cap")),
      pro_daily_journal_fish_cap:
        rawProCap !== null && String(rawProCap).trim() !== ""
          ? Number(rawProCap)
          : current.pro_daily_journal_fish_cap,
      quick_checkin_fish:
        rawQuickCheckin !== null && String(rawQuickCheckin).trim() !== ""
          ? Number(rawQuickCheckin)
          : current.quick_checkin_fish,
      streak_7_bonus_fish: Number(formData.get("streak_7_bonus_fish")),
      pro_fish_multiplier: Number(formData.get("pro_fish_multiplier")),
    };
    await saveRules(rules);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "update_economy_rules",
      note: "更新基础经济数值规则",
      payload: { ...rules },
    });
  } catch (error) {
    return respond(formData, "/economy", fail(error));
  }
  return respond(formData, "/economy", done(["/economy"]));
}

export async function saveClientOpsConfigAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const current = await loadClientOpsConfig();
    const messageI18n = { ...current.maintenance_message_i18n };
    for (const locale of LOCALES) {
      const val = formData.get(`maintenance_message_${locale}`);
      if (val !== null) {
        const trimmed = String(val).trim();
        if (trimmed) messageI18n[locale] = trimmed;
      }
    }
    const hasScopedFields = formData.has("android_intro_ad_free_sessions") || formData.has("ios_intro_ad_free_sessions");
    const readPlatformOps = (prefix: "android" | "ios", fallback: NonNullable<ClientOpsConfig["android"]>) => {
      if (!hasScopedFields) {
        return {
          ads_enabled: formData.get("ads_enabled") === "on",
          splash_ads_enabled: formData.get("splash_ads_enabled") === "on",
          interstitial_ads_enabled: formData.get("interstitial_ads_enabled") === "on",
          rewarded_ads_enabled: formData.get("rewarded_ads_enabled") === "on",
          intro_ad_free_sessions: Number(formData.get("intro_ad_free_sessions")),
          hot_start_splash_cooldown_seconds: Number(formData.get("hot_start_splash_cooldown_seconds")),
          interstitial_cooldown_seconds: Number(formData.get("interstitial_cooldown_seconds")),
          interstitial_daily_cap: Number(formData.get("interstitial_daily_cap")),
        };
      }
      return {
        ads_enabled: formData.get(`${prefix}_ads_enabled`) === "on",
        splash_ads_enabled: formData.get(`${prefix}_splash_ads_enabled`) === "on",
        interstitial_ads_enabled: formData.get(`${prefix}_interstitial_ads_enabled`) === "on",
        rewarded_ads_enabled: formData.get(`${prefix}_rewarded_ads_enabled`) === "on",
        intro_ad_free_sessions: Number(formData.get(`${prefix}_intro_ad_free_sessions`) ?? fallback.intro_ad_free_sessions),
        hot_start_splash_cooldown_seconds: Number(
          formData.get(`${prefix}_hot_start_splash_cooldown_seconds`) ?? fallback.hot_start_splash_cooldown_seconds
        ),
        interstitial_cooldown_seconds: Number(
          formData.get(`${prefix}_interstitial_cooldown_seconds`) ?? fallback.interstitial_cooldown_seconds
        ),
        interstitial_daily_cap: Number(formData.get(`${prefix}_interstitial_daily_cap`) ?? fallback.interstitial_daily_cap),
      };
    };
    const androidOps = readPlatformOps("android", current.android ?? current);
    const iosOps = readPlatformOps("ios", current.ios ?? current);
    const cfg: ClientOpsConfig = {
      ...androidOps,
      android: androidOps,
      ios: iosOps,
      min_supported_android_version_code: Number(formData.get("min_supported_android_version_code")),
      min_supported_ios_build: Number(formData.get("min_supported_ios_build")),
      maintenance_mode: formData.get("maintenance_mode") === "on",
      maintenance_message_i18n: messageI18n,
    };
    await saveClientOpsConfig(cfg);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "update_client_ops_config",
      note: `更新客户端运维开关（Android广告=${androidOps.ads_enabled ? "开" : "关"}，iOS广告=${iosOps.ads_enabled ? "开" : "关"}，维护=${cfg.maintenance_mode ? "开" : "关"}）`,
      payload: { ...cfg },
    });
  } catch (error) {
    return respond(formData, "/ops", fail(error));
  }
  return respond(formData, "/ops", done(["/ops", "/audit"]));
}

export async function savePaywallConfigAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const current = await loadPaywallConfig();
    const highlight = String(formData.get("highlight_plan") || current.highlight_plan).trim();
    const cfg: PaywallConfig = {
      ...current,
      default_trial_days: Number(formData.get("default_trial_days")),
      highlight_plan: (["annual", "monthly", "lifetime"].includes(highlight)
        ? highlight
        : "annual") as PaywallConfig["highlight_plan"],
      show_weekly_option: formData.get("show_weekly_option") === "on",
      show_lifetime_option: formData.get("show_lifetime_option") === "on",
      winback_cooldown_days: Number(formData.get("winback_cooldown_days")),
    };
    await savePaywallConfig(cfg);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "update_paywall_config",
      note: `更新付费墙展示策略（周订阅=${cfg.show_weekly_option ? "显示" : "隐藏"}，挽留冷却=${cfg.winback_cooldown_days}天）`,
      payload: { ...cfg },
    });
  } catch (error) {
    return respond(formData, "/ops", fail(error));
  }
  return respond(formData, "/ops", done(["/ops", "/audit"]));
}

export async function saveRewardRulesAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const current = await loadRewardRules();
    const next: RewardRules = {};
    for (const reason of Object.keys(current)) {
      next[reason] = {
        amount: Number(formData.get(`amount_${reason}`)),
        daily_cap: Number(formData.get(`cap_${reason}`)),
      };
    }
    const newReason = String(formData.get("new_reason") || "").trim();
    if (newReason) {
      if (newReason === "__proto__" || newReason === "constructor" || newReason === "prototype") {
        throw new AdminError(`奖励规则键名 "${newReason}" 不被允许`);
      }
      Object.defineProperty(next, newReason, {
        value: {
          amount: Number(formData.get("new_amount") || 0),
          daily_cap: Number(formData.get("new_cap") || 0),
        },
        enumerable: true,
        writable: true,
        configurable: true,
      });
    }
    await saveRewardRules(next);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "update_reward_rules",
      note: `更新通用奖励规则（共 ${Object.keys(next).length} 项）`,
      payload: {
        rule_keys: Object.keys(next),
        added_reason: newReason || null,
      },
    });
  } catch (error) {
    return respond(formData, "/economy", fail(error));
  }
  return respond(formData, "/economy", done(["/economy"]));
}

// ============================================================
// Quests & Achievements
// ============================================================
export async function saveQuestAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const quests = await loadQuests();
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("任务 ID 不能为空");
    const idx = quests.findIndex((q) => q.id === id);
    const existing = idx >= 0 ? quests[idx] : undefined;
    rejectDuplicateId(formData, existing, "任务 ID");
    const title = readI18n(formData, "title", existing?.title_i18n);
    const description = readI18n(formData, "desc", existing?.description_i18n);
    requireBilingualOnCreate(title, !existing, "任务标题");

    const entry = {
      id,
      title_i18n: title,
      description_i18n: description,
      trigger_type: String(formData.get("trigger_type") || "").trim(),
      target_count: Number(formData.get("target_count")),
      reward_fish: Number(formData.get("reward_fish")),
      is_active: formData.get("is_active") === "on",
    };
    if (idx >= 0) quests[idx] = entry;
    else quests.push(entry);
    await saveQuests(quests);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upsert_quest",
      note: `${existing ? "更新" : "新增"}每日任务 ${id}`,
      payload: {
        quest_id: id,
        trigger_type: entry.trigger_type,
        reward_fish: entry.reward_fish,
        is_new: !existing,
      },
    });
  } catch (error) {
    return respond(formData, "/quests", fail(error));
  }
  return respond(formData, "/quests", done(["/quests"]));
}

export async function deleteQuestAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("缺少任务 ID");
    const quests = (await loadQuests()).filter((q) => q.id !== id);
    await saveQuests(quests);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_quest",
      note: `删除每日任务 ${id}`,
      payload: { quest_id: id },
    });
  } catch (error) {
    return respond(formData, "/quests", fail(error));
  }
  return respond(formData, "/quests", done(["/quests"]));
}

export async function saveAchievementAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const achievements = await loadAchievements();
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("成就 ID 不能为空");
    const idx = achievements.findIndex((a) => a.id === id);
    const existing = idx >= 0 ? achievements[idx] : undefined;
    rejectDuplicateId(formData, existing, "成就 ID");
    const metricRaw = String(formData.get("metric") || "").trim();
    if (!ACHIEVEMENT_METRICS.includes(metricRaw as AchievementMetric)) {
      throw new AdminError(`不支持的成就统计维度：${metricRaw}`);
    }
    const title = readI18n(formData, "title", existing?.title_i18n);
    const description = readI18n(formData, "desc", existing?.description_i18n);
    requireBilingualOnCreate(title, !existing, "成就标题");

    const entry = {
      id,
      metric: metricRaw as AchievementMetric,
      title_i18n: title,
      description_i18n: description,
      badge_asset_key: String(formData.get("badge_asset_key") || "").trim(),
      threshold: Number(formData.get("threshold")),
      reward_fish: Number(formData.get("reward_fish")),
      is_active: formData.get("is_active") === "on",
    };
    if (idx >= 0) achievements[idx] = entry;
    else achievements.push(entry);
    await saveAchievements(achievements);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upsert_achievement",
      note: `${existing ? "更新" : "新增"}里程碑成就 ${id}`,
      payload: {
        achievement_id: id,
        metric: entry.metric,
        threshold: entry.threshold,
        is_new: !existing,
      },
    });
  } catch (error) {
    return respond(formData, "/quests", fail(error));
  }
  return respond(formData, "/quests", done(["/quests"]));
}

export async function deleteAchievementAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("缺少成就 ID");
    const achievements = (await loadAchievements()).filter((a) => a.id !== id);
    await saveAchievements(achievements);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_achievement",
      note: `删除里程碑成就 ${id}`,
      payload: { achievement_id: id },
    });
  } catch (error) {
    return respond(formData, "/quests", fail(error));
  }
  return respond(formData, "/quests", done(["/quests"]));
}

// ============================================================
// Seasonal Events CRUD
// ============================================================
export async function saveEventAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const slug = String(formData.get("slug") || "").trim();
    if (!id || !slug) throw new AdminError("活动 ID 和 Slug 不能为空");
    const events = await listEvents();
    const existing = events.find((ev) => ev.id === id);
    rejectDuplicateId(formData, existing, "活动 ID");
    const title = readI18n(formData, "title", existing?.title_i18n);
    const description = readI18n(formData, "desc", existing?.description_i18n);
    requireBilingualOnCreate(title, !existing, "活动标题");

    await upsertEvent({
      id,
      slug,
      title_i18n: title,
      description_i18n: description,
      available_from: parseRequiredTimestamp(formData.get("available_from"), "开始时间"),
      available_until: parseRequiredTimestamp(formData.get("available_until"), "结束时间"),
      tiers: parseJSON<unknown[]>(formData.get("tiers"), [], "奖励阶梯 tiers"),
      badge_asset_key: String(formData.get("badge_asset_key") || "stk_ui_event_lantern").trim(),
      is_active: formData.get("is_active") === "on",
    });
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upsert_event",
      note: `${existing ? "更新" : "新增"}季节活动 ${id} (${slug})`,
      payload: {
        event_id: id,
        slug,
        is_new: !existing,
      },
    });
  } catch (error) {
    return respond(formData, "/events", fail(error));
  }
  return respond(formData, "/events", done(["/events"]));
}

export async function deleteEventAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    await deleteEvent(id);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_event",
      note: `删除季节活动 ${id}`,
      payload: { event_id: id },
    });
  } catch (error) {
    return respond(formData, "/events", fail(error));
  }
  return respond(formData, "/events", done(["/events"]));
}

// ============================================================
// Announcements & Penguin Letters CRUD
// ============================================================
export async function saveAnnouncementAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const isNew = !id;
    const nonce = isNew ? requireValidIdempotencyKey(formData) : "";
    const existingList = isNew ? [] : await listAnnouncements();
    const existing = existingList.find((ann) => ann.id === id);
    if (!isNew && !existing) {
      throw new AdminError("未找到该公告");
    }
    const title = readI18n(formData, "title", existing?.title_i18n);
    const body = readI18n(formData, "body", existing?.body_i18n);
    requireBilingualOnCreate(title, isNew, "公告标题");
    requireBilingualOnCreate(body, isNew, "公告正文");

    const startsIso = parseOptionalTimestamp(formData.get("starts_at"), "开始时间") ?? new Date().toISOString();
    const endsIso = parseOptionalTimestamp(formData.get("ends_at"), "结束时间");
    const giftItemRaw = String(formData.get("gift_item_id") || "").trim();
    const minVerRaw = String(formData.get("min_app_version") || "").trim();
    const kind = String(formData.get("kind") || "announcement") as AnnouncementKind;
    const giftFish = Number(formData.get("gift_fish") || 0);

    if (!ANNOUNCEMENT_KINDS.includes(kind)) {
      throw new AdminError("公告类型仅支持 announcement、penguin_letter 或 compensation");
    }
    if (!Number.isFinite(giftFish) || !Number.isInteger(giftFish)) {
      throw new AdminError("附赠小鱼干必须是整数");
    }
    if (giftFish < 0) {
      throw new AdminError("附赠小鱼干不能是负数");
    }

    const announcementInput = {
      id,
      kind,
      title_i18n: title,
      body_i18n: body,
      gift_fish: giftFish,
      gift_item_id: giftItemRaw || null,
      min_app_version: minVerRaw || null,
      starts_at: startsIso,
      ends_at: endsIso,
      is_active: formData.get("is_active") === "on",
    };

    const savedId = isNew
      ? await runWithIdempotency("create_announcement", nonce, () =>
          upsertAnnouncement(announcementInput)
        )
      : await upsertAnnouncement(announcementInput);

    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upsert_announcement",
      note: `${isNew ? "发布" : "更新"}公告 ${savedId}`,
      payload: {
        announcement_id: savedId,
        kind,
        gift_fish: giftFish,
        gift_item_id: giftItemRaw || null,
        is_new: isNew,
      },
    });
  } catch (error) {
    return respond(formData, "/announcements", fail(error));
  }
  return respond(formData, "/announcements", done(["/announcements"]));
}

export async function deleteAnnouncementAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    await deleteAnnouncement(id);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_announcement",
      note: `删除公告 ${id}`,
      payload: { announcement_id: id },
    });
  } catch (error) {
    return respond(formData, "/announcements", fail(error));
  }
  return respond(formData, "/announcements", done(["/announcements"]));
}

// ============================================================
// Curated Templates CRUD
// ============================================================
export async function saveTemplateAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("模板 ID 不能为空");
    const templates = await listTemplates();
    const existing = templates.find((tpl) => tpl.id === id);
    rejectDuplicateId(formData, existing, "模板 ID");
    const isNew = !existing;
    const title = readI18n(formData, "title", existing?.title_i18n);
    const description = readI18n(formData, "desc", existing?.description_i18n);
    const prompt = readI18n(formData, "prompt", existing?.prompt_i18n);
    requireBilingualOnCreate(title, isNew, "模板标题");

    const category = String(formData.get("category") || "daily").trim();
    await upsertTemplate({
      id,
      category,
      title_i18n: title,
      description_i18n: description,
      preview_asset_key: String(formData.get("preview_asset_key") || "").trim(),
      prompt_i18n: prompt,
      canvas_json: parseJSON<Record<string, unknown>>(
        formData.get("canvas_json"),
        { ...DEFAULT_CANVAS_DOCUMENT },
        "canvas_json"
      ),
      is_pro_only: formData.get("is_pro_only") === "on",
      is_active: formData.get("is_active") === "on",
      available_from: parseOptionalTimestamp(formData.get("available_from"), "开始上架时间"),
      available_until: parseOptionalTimestamp(formData.get("available_until"), "结束上架时间"),
      sort_order: Number(formData.get("sort_order") ?? 100),
    });
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "upsert_template",
      note: `${isNew ? "新增" : "更新"}精选模板 ${id}`,
      payload: {
        template_id: id,
        category,
        is_new: isNew,
      },
    });
  } catch (error) {
    return respond(formData, "/templates", fail(error));
  }
  return respond(formData, "/templates", done(["/templates"]));
}

export async function deleteTemplateAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    await deleteTemplate(id);
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "delete_template",
      note: `删除精选模板 ${id}`,
      payload: { template_id: id },
    });
  } catch (error) {
    return respond(formData, "/templates", fail(error));
  }
  return respond(formData, "/templates", done(["/templates"]));
}

export async function toggleEntityAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  const entity = String(formData.get("entity") || "");
  const id = String(formData.get("id") || "").trim();
  const on = formData.get("value") === "1";
  try {
    const logToggle = () => recordAuditLog({
        adminEmail: session.sub,
        actionType: "toggle_entity",
        note: `${entity} ${id} ${on ? "启用" : "停用"}`,
        payload: { entity, id, on },
      });
    if (entity === "pack") {
      const pack = (await listPacks()).find((p) => p.id === id);
      if (!pack) throw new AdminError("未找到该贴纸包");
      await updatePack({ ...pack, status: on ? "published" : "draft" });
      await logToggle();
      return done(["/packs"]);
    }
    if (entity === "item") {
      const item = (await listShopItems()).find((i) => i.id === id);
      if (!item) throw new AdminError("未找到该商品");
      await upsertShopItem({ ...item, is_available: on });
      await logToggle();
      return done(["/items"]);
    }
    if (entity === "quest") {
      const quests = await loadQuests();
      if (!quests.some((q) => q.id === id)) throw new AdminError("未找到该任务");
      await saveQuests(quests.map((q) => (q.id === id ? { ...q, is_active: on } : q)));
      await logToggle();
      return done(["/quests"]);
    }
    if (entity === "achievement") {
      const achievements = await loadAchievements();
      if (!achievements.some((a) => a.id === id)) throw new AdminError("未找到该成就");
      await saveAchievements(achievements.map((a) => (a.id === id ? { ...a, is_active: on } : a)));
      await logToggle();
      return done(["/quests"]);
    }
    if (entity === "event") {
      const event = (await listEvents()).find((e) => e.id === id);
      if (!event) throw new AdminError("未找到该活动");
      await upsertEvent({ ...event, is_active: on });
      await logToggle();
      return done(["/events"]);
    }
    if (entity === "announcement") {
      const announcement = (await listAnnouncements()).find((a) => a.id === id);
      if (!announcement) throw new AdminError("未找到该公告");
      await upsertAnnouncement({ ...announcement, is_active: on });
      await logToggle();
      return done(["/announcements"]);
    }
    if (entity === "template") {
      const template = (await listTemplates()).find((t) => t.id === id);
      if (!template) throw new AdminError("未找到该模板");
      await upsertTemplate({ ...template, is_active: on });
      await logToggle();
      return done(["/templates"]);
    }
    throw new AdminError(`不支持的记录类型：${entity}`);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Operations Monitoring & Budget Circuit Breaker
// ============================================================
export async function saveMonitorConfigAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const next = await saveMonitorConfig({
      monthly_budget_usd: Number(formData.get("monthly_budget_usd") ?? 45),
      warn_percent: Number(formData.get("warn_percent") ?? 80),
      crit_percent: Number(formData.get("crit_percent") ?? 100),
      hard_stop_percent: Number(formData.get("hard_stop_percent") ?? 130),
      hard_stop_grace_hours: Number(formData.get("hard_stop_grace_hours") ?? 4),
      auto_stop_enabled: formData.get("auto_stop_enabled") === "on",
      alert_email: String(formData.get("alert_email") ?? "").trim(),
      alert_cooldown_minutes: Number(formData.get("alert_cooldown_minutes") ?? 360),
      disk_warn_percent: Number(formData.get("disk_warn_percent") ?? 75),
      disk_crit_percent: Number(formData.get("disk_crit_percent") ?? 85),
      egress_warn_gb: Number(formData.get("egress_warn_gb") ?? 140),
      egress_crit_gb: Number(formData.get("egress_crit_gb") ?? 180),
      db_conn_warn_percent: Number(formData.get("db_conn_warn_percent") ?? 70),
      db_conn_crit_percent: Number(formData.get("db_conn_crit_percent") ?? 85),
      backup_max_age_hours: Number(formData.get("backup_max_age_hours") ?? 26),
      signup_1h_warn: Number(formData.get("signup_1h_warn") ?? 200),
      signup_1h_crit: Number(formData.get("signup_1h_crit") ?? 1000),
    });
    await recordAuditLog({
      adminEmail: session.sub,
      actionType: "update_monitor_config",
      note: `更新预算与监控阈值（$${next.monthly_budget_usd} / ${next.warn_percent}% / ${next.crit_percent}% / ${next.hard_stop_percent}%）`,
      payload: {
        monthly_budget_usd: next.monthly_budget_usd,
        warn_percent: next.warn_percent,
        crit_percent: next.crit_percent,
        hard_stop_percent: next.hard_stop_percent,
        hard_stop_grace_hours: next.hard_stop_grace_hours,
        auto_stop_enabled: next.auto_stop_enabled,
        alert_email: next.alert_email,
      },
    });
  } catch (error) {
    return respond(formData, "/monitor", fail(error));
  }
  return respond(formData, "/monitor", done(["/monitor"], "监控与预算规则已保存"));
}

export async function runMonitorCheckNowAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    const notify = formData.get("notify") === "1";
    const result = await runMonitorCheck({
      trigger: "manual",
      sendNotifications: notify,
    });
    const crit = result.dashboard.checks.filter((c) => c.severity === "crit").length;
    const warn = result.dashboard.checks.filter((c) => c.severity === "warn").length;
    return respond(
      formData,
      "/monitor",
      done(["/monitor"], `巡检完成：严重 ${crit} 项，预警 ${warn} 项${result.notificationsSent > 0 ? `，已发送 ${result.notificationsSent} 条通知` : ""}`)
    );
  } catch (error) {
    return respond(formData, "/monitor", fail(error));
  }
}

export async function sendMonitorTestAlertAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const delivery = await sendMonitorTestAlert(session.sub);
    const msg = delivery.delivered
      ? `测试告警已提交（渠道：${delivery.channels.join(", ")}）`
      : "已记录测试事件（当前为本地调试模式，部署至 Cloud Run 后将自动发送邮件）";
    return respond(formData, "/monitor", done(["/monitor"], msg));
  } catch (error) {
    return respond(formData, "/monitor", fail(error));
  }
}

export async function overrideBudgetCircuitAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const note = String(formData.get("note") || "").trim();
    const resumeVm = formData.get("resume_vm") === "1";
    const res = await overrideBudgetCircuit(session.sub, note, resumeVm);
    const extra = resumeVm
      ? res.vmStarted
        ? "，并已发送主机恢复启动指令"
        : `，但主机启动未成功：${res.vmError || "请手动确认"}`
      : "";
    return respond(formData, "/monitor", done(["/monitor", "/ops"], `已解除本月自动停机熔断${extra}`));
  } catch (error) {
    return respond(formData, "/monitor", fail(error));
  }
}

export async function manualVmControlAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    const action = formData.get("vm_action") === "start" ? "start" : "stop";
    const note = String(formData.get("note") || "").trim();
    await manualControlBackendVm(action, session.sub, note);
    return respond(
      formData,
      "/monitor",
      done(["/monitor"], action === "stop" ? "已向 GCP 发送停止主机指令" : "已向 GCP 发送启动主机指令")
    );
  } catch (error) {
    return respond(formData, "/monitor", fail(error));
  }
}
