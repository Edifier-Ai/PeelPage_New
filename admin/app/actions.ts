"use server";

import { revalidatePath } from "next/cache";
import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import {
  ADMIN_COOKIE_NAME,
  ADMIN_SESSION_TTL_SECONDS,
  claimActionIdempotencyKey,
  clearLoginFailures,
  createAdminSessionToken,
  isLoginRateLimited,
  recordLoginFailure,
  requireAdminSession,
} from "@/lib/auth";
import {
  adjustFish,
  deleteAnnouncement,
  deleteEvent,
  deleteShopItem,
  deleteTemplate,
  grantPack,
  grantPro,
  listAnnouncements,
  listEvents,
  listPacks,
  listShopItems,
  listTemplates,
  loadAchievements,
  loadQuests,
  loadRewardRules,
  saveAchievements,
  saveQuests,
  saveRewardRules,
  saveRules,
  saveUpload,
  updatePack,
  upsertAnnouncement,
  upsertEvent,
  upsertShopItem,
  upsertTemplate,
} from "@/lib/backend";
import {
  ACHIEVEMENT_METRICS,
  AdminError,
  DEFAULT_CANVAS_DOCUMENT,
  type ActionResult,
  LOCALES,
  type AchievementMetric,
  type AnnouncementKind,
  type EconomyRules,
  type RewardRules,
  type ShopItemKind,
} from "@/lib/types";

function fail(error: unknown): ActionResult {
  if (error instanceof AdminError) return { ok: false, error: error.message };
  console.error(error);
  return { ok: false, error: "保存失败，请稍后重试" };
}

function done(paths: string[], message?: string): ActionResult {
  for (const path of paths) revalidatePath(path);
  revalidatePath("/");
  return { ok: true, message };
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

function rejectDuplicateId(formData: FormData, existing: unknown, label: string) {
  if (formData.get("is_new") === "1" && existing) {
    throw new AdminError(`${label}已存在，请更换`);
  }
}

function enforceIdempotency(scope: string, formData: FormData) {
  const nonce = String(formData.get("idempotency_key") || "").trim();
  if (nonce && !claimActionIdempotencyKey(scope, nonce, Date.now())) {
    throw new AdminError("请勿重复提交同一笔操作");
  }
}

function constantTimeEquals(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const aBytes = enc.encode(a);
  const bBytes = enc.encode(b);
  const len = Math.max(aBytes.length, bBytes.length);
  let diff = aBytes.length ^ bBytes.length;
  for (let i = 0; i < len; i += 1) {
    diff |= (aBytes[i] ?? 0) ^ (bBytes[i] ?? 0);
  }
  return diff === 0;
}

async function resolveClientKey(): Promise<string> {
  const reqHeaders = await headers();
  const forwarded = reqHeaders.get("x-forwarded-for")?.split(",")[0]?.trim();
  const realIp = reqHeaders.get("x-real-ip")?.trim();
  return forwarded || realIp || "local";
}

export async function login(formData: FormData) {
  const nowMs = Date.now();
  const clientKey = await resolveClientKey();
  if (isLoginRateLimited(clientKey, nowMs)) {
    redirect("/login?error=rate");
  }

  const configuredPassword = (process.env.ADMIN_PASSWORD || "").trim();
  const allowDevDefault =
    process.env.ALLOW_DEV_DEFAULT_PASSWORD === "1" && process.env.NODE_ENV !== "production";
  if (!configuredPassword && !allowDevDefault) {
    redirect("/login?error=config");
  }

  const email = String(formData.get("email") || "").trim();
  const password = String(formData.get("password") || "");
  const expectedEmail = (process.env.ADMIN_EMAIL || "admin@peelpage.app").trim();
  const expectedPassword = configuredPassword || "peelpage-admin";

  if (!constantTimeEquals(email, expectedEmail) || !constantTimeEquals(password, expectedPassword)) {
    recordLoginFailure(clientKey, nowMs);
    redirect("/login?error=1");
  }

  clearLoginFailures(clientKey);
  const token = await createAdminSessionToken(email);
  const jar = await cookies();
  jar.set(ADMIN_COOKIE_NAME, token, {
    httpOnly: true,
    sameSite: "lax",
    secure: process.env.NODE_ENV === "production",
    path: "/",
    maxAge: ADMIN_SESSION_TTL_SECONDS,
  });
  redirect("/");
}

export async function logout() {
  const jar = await cookies();
  jar.delete(ADMIN_COOKIE_NAME);
  redirect("/login");
}

// ============================================================
// Packs
// ============================================================
export async function savePack(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  const id = String(formData.get("id") || "").trim();
  try {
    const packs = await listPacks();
    const current = packs.find((pack) => pack.id === id);
    if (!current) throw new AdminError("未找到该贴纸包");
    const title = readI18n(formData, "title", current.title_i18n);
    const description = readI18n(formData, "desc", current.description_i18n);
    requireBilingualOnCreate(title, false, "标题");
    await updatePack({
      ...current,
      title_i18n: title,
      description_i18n: description,
      regular_price_fish: Number(formData.get("regular")),
      pro_price_fish: Number(formData.get("pro")),
      is_pro_exclusive: formData.get("exclusive") === "on",
      status: String(formData.get("status") || "draft"),
      sort_order: Number(formData.get("sort_order") || current.sort_order),
      available_from: parseOptionalTimestamp(formData.get("available_from"), "开始上架时间"),
      available_until: parseOptionalTimestamp(formData.get("available_until"), "结束上架时间"),
      author_name: String(formData.get("author_name") || "").trim(),
      author_url: String(formData.get("author_url") || "").trim(),
    });
    return done(["/packs"]);
  } catch (error) {
    return fail(error);
  }
}

export async function uploadCover(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  const id = String(formData.get("id") || "").trim();
  const file = formData.get("file");
  try {
    if (!(file instanceof File) || file.size === 0) throw new AdminError("请选择一张 PNG、JPEG 或 WebP 图片");
    const bytes = Buffer.from(await file.arrayBuffer());
    await saveUpload(id, bytes, file.name || "sticker.png");
    return done(["/packs"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Shop Items CRUD
// ============================================================
export async function saveShopItemAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    if (!id) throw new AdminError("商品 ID 不能为空");
    const allItems = await listShopItems();
    const existing = allItems.find((item) => item.id === id);
    const isNew = !existing;
    rejectDuplicateId(formData, existing, "商品 ID");
    const title = readI18n(formData, "title", existing?.title_i18n);
    const description = readI18n(formData, "desc", existing?.description_i18n);
    requireBilingualOnCreate(title, isNew, "商品标题");

    const saleRaw = String(formData.get("sale_price_fish") || "").trim();
    const maxOwnedRaw = String(formData.get("max_owned") || "").trim();
    await upsertShopItem({
      id,
      kind: String(formData.get("kind") || "food") as ShopItemKind,
      title_i18n: title,
      description_i18n: description,
      asset_key: String(formData.get("asset_key") || "").trim(),
      regular_price_fish: Number(formData.get("regular_price_fish")),
      pro_price_fish: Number(formData.get("pro_price_fish")),
      sale_price_fish: saleRaw ? Number(saleRaw) : null,
      sale_until: parseOptionalTimestamp(formData.get("sale_until"), "促销截止时间"),
      is_pro_exclusive: formData.get("is_pro_exclusive") === "on",
      is_available: formData.get("is_available") === "on",
      stackable: formData.get("stackable") === "on",
      max_owned: maxOwnedRaw ? Number(maxOwnedRaw) : null,
      sort_order: Number(formData.get("sort_order") ?? 100),
      metadata_json: String(formData.get("metadata_json") || "{}").trim() || "{}",
    });
    return done(["/items"]);
  } catch (error) {
    return fail(error);
  }
}

export async function deleteShopItemAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    await deleteShopItem(String(formData.get("id") || ""));
    return done(["/items"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Users & Support
// ============================================================
export async function adjustFishAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    enforceIdempotency("adjust_fish", formData);
    await adjustFish(
      String(formData.get("userId") || ""),
      Number(formData.get("delta")),
      String(formData.get("reason") || ""),
      session.sub
    );
    return done(["/users"]);
  } catch (error) {
    return fail(error);
  }
}

export async function grantPackAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    enforceIdempotency("grant_pack", formData);
    await grantPack(
      String(formData.get("userId") || ""),
      String(formData.get("packId") || ""),
      String(formData.get("reason") || ""),
      session.sub
    );
    return done(["/users"]);
  } catch (error) {
    return fail(error);
  }
}

export async function grantProAction(formData: FormData): Promise<ActionResult> {
  const session = await requireAdminSession();
  try {
    enforceIdempotency("grant_pro", formData);
    await grantPro(
      String(formData.get("userId") || ""),
      Number(formData.get("days")),
      String(formData.get("reason") || ""),
      session.sub
    );
    return done(["/users"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Economy & Reward Rules
// ============================================================
export async function saveRulesAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  const rules: EconomyRules = {
    welcome_bonus_fish: Number(formData.get("welcome_bonus_fish")),
    daily_first_journal_fish: Number(formData.get("daily_first_journal_fish")),
    extra_journal_fish: Number(formData.get("extra_journal_fish")),
    daily_journal_fish_cap: Number(formData.get("daily_journal_fish_cap")),
    streak_7_bonus_fish: Number(formData.get("streak_7_bonus_fish")),
    pro_fish_multiplier: Number(formData.get("pro_fish_multiplier")),
  };
  try {
    await saveRules(rules);
    return done(["/economy"]);
  } catch (error) {
    return fail(error);
  }
}

export async function saveRewardRulesAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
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
      next[newReason] = {
        amount: Number(formData.get("new_amount") || 0),
        daily_cap: Number(formData.get("new_cap") || 0),
      };
    }
    await saveRewardRules(next);
    return done(["/economy"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Quests & Achievements
// ============================================================
export async function saveQuestAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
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
    return done(["/quests"]);
  } catch (error) {
    return fail(error);
  }
}

export async function deleteQuestAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const quests = (await loadQuests()).filter((q) => q.id !== id);
    await saveQuests(quests);
    return done(["/quests"]);
  } catch (error) {
    return fail(error);
  }
}

export async function saveAchievementAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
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
    return done(["/quests"]);
  } catch (error) {
    return fail(error);
  }
}

export async function deleteAchievementAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const achievements = (await loadAchievements()).filter((a) => a.id !== id);
    await saveAchievements(achievements);
    return done(["/quests"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Seasonal Events CRUD
// ============================================================
export async function saveEventAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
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
    return done(["/events"]);
  } catch (error) {
    return fail(error);
  }
}

export async function deleteEventAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    await deleteEvent(String(formData.get("id") || ""));
    return done(["/events"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Announcements & Penguin Letters CRUD
// ============================================================
export async function saveAnnouncementAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const isNew = !id;
    if (isNew) {
      enforceIdempotency("create_announcement", formData);
    }
    const existingList = isNew ? [] : await listAnnouncements();
    const existing = existingList.find((ann) => ann.id === id);
    const title = readI18n(formData, "title", existing?.title_i18n);
    const body = readI18n(formData, "body", existing?.body_i18n);
    requireBilingualOnCreate(title, isNew, "公告标题");
    requireBilingualOnCreate(body, isNew, "公告正文");

    const startsIso = parseOptionalTimestamp(formData.get("starts_at"), "开始时间") ?? new Date().toISOString();
    const endsIso = parseOptionalTimestamp(formData.get("ends_at"), "结束时间");
    const giftItemRaw = String(formData.get("gift_item_id") || "").trim();
    const minVerRaw = String(formData.get("min_app_version") || "").trim();

    await upsertAnnouncement({
      id,
      kind: String(formData.get("kind") || "announcement") as AnnouncementKind,
      title_i18n: title,
      body_i18n: body,
      gift_fish: Number(formData.get("gift_fish") || 0),
      gift_item_id: giftItemRaw || null,
      min_app_version: minVerRaw || null,
      starts_at: startsIso,
      ends_at: endsIso,
      is_active: formData.get("is_active") === "on",
    });
    return done(["/announcements"]);
  } catch (error) {
    return fail(error);
  }
}

export async function deleteAnnouncementAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    await deleteAnnouncement(String(formData.get("id") || ""));
    return done(["/announcements"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Curated Templates CRUD
// ============================================================
export async function saveTemplateAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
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

    await upsertTemplate({
      id,
      category: String(formData.get("category") || "daily").trim(),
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
      sort_order: Number(formData.get("sort_order") ?? 100),
    });
    return done(["/templates"]);
  } catch (error) {
    return fail(error);
  }
}

export async function deleteTemplateAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  try {
    await deleteTemplate(String(formData.get("id") || ""));
    return done(["/templates"]);
  } catch (error) {
    return fail(error);
  }
}

// ============================================================
// Quick toggles
// ============================================================
export async function toggleEntityAction(formData: FormData): Promise<ActionResult> {
  await requireAdminSession();
  const entity = String(formData.get("entity") || "");
  const id = String(formData.get("id") || "").trim();
  const on = formData.get("value") === "1";
  try {
    if (entity === "pack") {
      const pack = (await listPacks()).find((p) => p.id === id);
      if (!pack) throw new AdminError("未找到该贴纸包");
      await updatePack({ ...pack, status: on ? "published" : "draft" });
      return done(["/packs"]);
    }
    if (entity === "item") {
      const item = (await listShopItems()).find((i) => i.id === id);
      if (!item) throw new AdminError("未找到该商品");
      await upsertShopItem({ ...item, is_available: on });
      return done(["/items"]);
    }
    if (entity === "quest") {
      const quests = await loadQuests();
      if (!quests.some((q) => q.id === id)) throw new AdminError("未找到该任务");
      await saveQuests(quests.map((q) => (q.id === id ? { ...q, is_active: on } : q)));
      return done(["/quests"]);
    }
    if (entity === "achievement") {
      const achievements = await loadAchievements();
      if (!achievements.some((a) => a.id === id)) throw new AdminError("未找到该成就");
      await saveAchievements(achievements.map((a) => (a.id === id ? { ...a, is_active: on } : a)));
      return done(["/quests"]);
    }
    if (entity === "event") {
      const event = (await listEvents()).find((e) => e.id === id);
      if (!event) throw new AdminError("未找到该活动");
      await upsertEvent({ ...event, is_active: on });
      return done(["/events"]);
    }
    if (entity === "announcement") {
      const announcement = (await listAnnouncements()).find((a) => a.id === id);
      if (!announcement) throw new AdminError("未找到该公告");
      await upsertAnnouncement({ ...announcement, is_active: on });
      return done(["/announcements"]);
    }
    if (entity === "template") {
      const template = (await listTemplates()).find((t) => t.id === id);
      if (!template) throw new AdminError("未找到该模板");
      await upsertTemplate({ ...template, is_active: on });
      return done(["/templates"]);
    }
    throw new AdminError(`不支持的记录类型：${entity}`);
  } catch (error) {
    return fail(error);
  }
}
