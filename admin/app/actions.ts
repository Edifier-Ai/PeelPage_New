"use server";

import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import {
  ADMIN_COOKIE_NAME,
  ADMIN_SESSION_TTL_SECONDS,
  createAdminSessionToken,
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
  listPacks,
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
import { inferAchievementMetric } from "@/lib/store";
import {
  AdminError,
  LOCALES,
  type AnnouncementKind,
  type EconomyRules,
  type RewardRules,
  type ShopItemKind,
} from "@/lib/types";

function bounce(path: string, error: unknown): never {
  const message = error instanceof AdminError ? error.message : "没有保存成功";
  redirect(`${path}${path.includes("?") ? "&" : "?"}error=${encodeURIComponent(message)}`);
}

function readI18n(formData: FormData, prefix: string, existing: Record<string, string> = {}): Record<string, string> {
  const result = { ...existing };
  for (const locale of LOCALES) {
    const value = formData.get(`${prefix}_${locale}`);
    if (value !== null) {
      const str = String(value);
      if (str.trim()) result[locale] = str;
    }
  }
  return result;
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

export async function login(formData: FormData) {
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
    redirect("/login?error=1");
  }
  const token = await createAdminSessionToken(email);
  const jar = await cookies();
  jar.set(ADMIN_COOKIE_NAME, token, {
    httpOnly: true,
    sameSite: "lax",
    secure: process.env.NODE_ENV === "production",
    path: "/",
    maxAge: ADMIN_SESSION_TTL_SECONDS,
  });
  redirect("/packs");
}

export async function logout() {
  const jar = await cookies();
  jar.delete(ADMIN_COOKIE_NAME);
  redirect("/login");
}

// ============================================================
// Packs (with E5 Creator fields)
// ============================================================
export async function savePack(formData: FormData) {
  await requireAdminSession();
  const id = String(formData.get("id") || "");
  try {
    const packs = await listPacks();
    const current = packs.find((pack) => pack.id === id);
    if (!current) throw new AdminError("没有这个贴纸包");
    const title = readI18n(formData, "title", current.title_i18n);
    const description = readI18n(formData, "desc", current.description_i18n);
    const from = String(formData.get("available_from") || "");
    const until = String(formData.get("available_until") || "");
    await updatePack({
      ...current,
      title_i18n: title,
      description_i18n: description,
      regular_price_fish: Number(formData.get("regular")),
      pro_price_fish: Number(formData.get("pro")),
      is_pro_exclusive: formData.get("exclusive") === "on",
      status: String(formData.get("status") || "draft"),
      sort_order: Number(formData.get("sort_order") || current.sort_order),
      available_from: from ? new Date(from).toISOString() : null,
      available_until: until ? new Date(until).toISOString() : null,
      author_name: String(formData.get("author_name") || "").trim(),
      author_url: String(formData.get("author_url") || "").trim(),
    });
  } catch (error) {
    bounce("/packs", error);
  }
  revalidatePath("/packs");
  redirect("/packs?saved=1");
}

export async function uploadCover(formData: FormData) {
  await requireAdminSession();
  const id = String(formData.get("id") || "");
  const file = formData.get("file");
  try {
    if (!(file instanceof File) || file.size === 0) throw new AdminError("请选择一张 PNG");
    const bytes = Buffer.from(await file.arrayBuffer());
    await saveUpload(id, bytes, file.name || "sticker.png");
  } catch (error) {
    bounce("/packs", error);
  }
  revalidatePath("/packs");
  redirect("/packs?saved=1");
}

// ============================================================
// Shop Items CRUD (E4)
// ============================================================
export async function saveShopItemAction(formData: FormData) {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const saleRaw = String(formData.get("sale_price_fish") || "").trim();
    const saleUntilRaw = String(formData.get("sale_until") || "").trim();
    const maxOwnedRaw = String(formData.get("max_owned") || "").trim();
    await upsertShopItem({
      id,
      kind: String(formData.get("kind") || "food") as ShopItemKind,
      title_i18n: readI18n(formData, "title"),
      description_i18n: readI18n(formData, "desc"),
      asset_key: String(formData.get("asset_key") || "").trim(),
      regular_price_fish: Number(formData.get("regular_price_fish")),
      pro_price_fish: Number(formData.get("pro_price_fish")),
      sale_price_fish: saleRaw ? Number(saleRaw) : null,
      sale_until: saleUntilRaw ? new Date(saleUntilRaw).toISOString() : null,
      is_pro_exclusive: formData.get("is_pro_exclusive") === "on",
      is_available: formData.get("is_available") === "on",
      stackable: formData.get("stackable") === "on",
      max_owned: maxOwnedRaw ? Number(maxOwnedRaw) : null,
      sort_order: Number(formData.get("sort_order") || 100),
      metadata_json: String(formData.get("metadata_json") || "{}").trim() || "{}",
    });
  } catch (error) {
    bounce("/items", error);
  }
  revalidatePath("/items");
  redirect("/items?saved=1");
}

export async function deleteShopItemAction(formData: FormData) {
  await requireAdminSession();
  try {
    await deleteShopItem(String(formData.get("id") || ""));
  } catch (error) {
    bounce("/items", error);
  }
  revalidatePath("/items");
  redirect("/items?saved=1");
}

// ============================================================
// Users & Support
// ============================================================
export async function adjustFishAction(formData: FormData) {
  await requireAdminSession();
  const code = String(formData.get("code") || "");
  const back = `/users?q=${encodeURIComponent(code)}`;
  try {
    await adjustFish(String(formData.get("userId") || ""), Number(formData.get("delta")), String(formData.get("reason") || ""));
  } catch (error) {
    bounce(back, error);
  }
  revalidatePath("/users");
  redirect(`${back}&saved=1`);
}

export async function grantPackAction(formData: FormData) {
  await requireAdminSession();
  const code = String(formData.get("code") || "");
  const back = `/users?q=${encodeURIComponent(code)}`;
  try {
    await grantPack(String(formData.get("userId") || ""), String(formData.get("packId") || ""), String(formData.get("reason") || ""));
  } catch (error) {
    bounce(back, error);
  }
  revalidatePath("/users");
  redirect(`${back}&saved=1`);
}

export async function grantProAction(formData: FormData) {
  await requireAdminSession();
  const code = String(formData.get("code") || "");
  const back = `/users?q=${encodeURIComponent(code)}`;
  try {
    await grantPro(String(formData.get("userId") || ""), Number(formData.get("days")), String(formData.get("reason") || ""));
  } catch (error) {
    bounce(back, error);
  }
  revalidatePath("/users");
  redirect(`${back}&saved=1`);
}

// ============================================================
// Economy & Reward Rules
// ============================================================
export async function saveRulesAction(formData: FormData) {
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
  } catch (error) {
    bounce("/economy", error);
  }
  revalidatePath("/economy");
  redirect("/economy?saved=1");
}

export async function saveRewardRulesAction(formData: FormData) {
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
  } catch (error) {
    bounce("/economy", error);
  }
  revalidatePath("/economy");
  redirect("/economy?saved=1");
}

// ============================================================
// Quests & Achievements (E4)
// ============================================================
export async function saveQuestAction(formData: FormData) {
  await requireAdminSession();
  try {
    const quests = await loadQuests();
    const id = String(formData.get("id") || "").trim();
    const entry = {
      id,
      title_i18n: readI18n(formData, "title"),
      description_i18n: readI18n(formData, "desc"),
      trigger_type: String(formData.get("trigger_type") || "write_journal").trim(),
      target_count: Number(formData.get("target_count") || 1),
      reward_fish: Number(formData.get("reward_fish") || 10),
      is_active: formData.get("is_active") === "on",
    };
    const idx = quests.findIndex((q) => q.id === id);
    if (idx >= 0) quests[idx] = entry;
    else quests.push(entry);
    await saveQuests(quests);
  } catch (error) {
    bounce("/quests", error);
  }
  revalidatePath("/quests");
  redirect("/quests?saved=1");
}

export async function deleteQuestAction(formData: FormData) {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const quests = (await loadQuests()).filter((q) => q.id !== id);
    await saveQuests(quests);
  } catch (error) {
    bounce("/quests", error);
  }
  revalidatePath("/quests");
  redirect("/quests?saved=1");
}

export async function saveAchievementAction(formData: FormData) {
  await requireAdminSession();
  try {
    const achievements = await loadAchievements();
    const id = String(formData.get("id") || "").trim();
    const metricRaw = String(formData.get("metric") || "").trim();
    const entry = {
      id,
      metric: inferAchievementMetric(id, metricRaw),
      title_i18n: readI18n(formData, "title"),
      description_i18n: readI18n(formData, "desc"),
      badge_asset_key: String(formData.get("badge_asset_key") || "").trim(),
      threshold: Number(formData.get("threshold") || 1),
      reward_fish: Number(formData.get("reward_fish") || 20),
      is_active: formData.get("is_active") === "on",
    };
    const idx = achievements.findIndex((a) => a.id === id);
    if (idx >= 0) achievements[idx] = entry;
    else achievements.push(entry);
    await saveAchievements(achievements);
  } catch (error) {
    bounce("/quests", error);
  }
  revalidatePath("/quests");
  redirect("/quests?saved=1");
}

export async function deleteAchievementAction(formData: FormData) {
  await requireAdminSession();
  try {
    const id = String(formData.get("id") || "").trim();
    const achievements = (await loadAchievements()).filter((a) => a.id !== id);
    await saveAchievements(achievements);
  } catch (error) {
    bounce("/quests", error);
  }
  revalidatePath("/quests");
  redirect("/quests?saved=1");
}

// ============================================================
// Seasonal Events CRUD (E4)
// ============================================================
export async function saveEventAction(formData: FormData) {
  await requireAdminSession();
  try {
    await upsertEvent({
      id: String(formData.get("id") || "").trim(),
      slug: String(formData.get("slug") || "").trim(),
      title_i18n: readI18n(formData, "title"),
      description_i18n: readI18n(formData, "desc"),
      available_from: new Date(String(formData.get("available_from") || "")).toISOString(),
      available_until: new Date(String(formData.get("available_until") || "")).toISOString(),
      tiers: parseJSON<unknown[]>(formData.get("tiers"), [], "奖励阶梯 tiers"),
      badge_asset_key: String(formData.get("badge_asset_key") || "stk_ui_event_lantern").trim(),
      is_active: formData.get("is_active") === "on",
    });
  } catch (error) {
    bounce("/events", error);
  }
  revalidatePath("/events");
  redirect("/events?saved=1");
}

export async function deleteEventAction(formData: FormData) {
  await requireAdminSession();
  try {
    await deleteEvent(String(formData.get("id") || ""));
  } catch (error) {
    bounce("/events", error);
  }
  revalidatePath("/events");
  redirect("/events?saved=1");
}

// ============================================================
// Announcements & Penguin Letters CRUD (E4)
// ============================================================
export async function saveAnnouncementAction(formData: FormData) {
  await requireAdminSession();
  try {
    const startsRaw = String(formData.get("starts_at") || "").trim();
    const endsRaw = String(formData.get("ends_at") || "").trim();
    const giftItemRaw = String(formData.get("gift_item_id") || "").trim();
    const minVerRaw = String(formData.get("min_app_version") || "").trim();
    await upsertAnnouncement({
      id: String(formData.get("id") || "").trim(),
      kind: String(formData.get("kind") || "announcement") as AnnouncementKind,
      title_i18n: readI18n(formData, "title"),
      body_i18n: readI18n(formData, "body"),
      gift_fish: Number(formData.get("gift_fish") || 0),
      gift_item_id: giftItemRaw || null,
      min_app_version: minVerRaw || null,
      starts_at: startsRaw ? new Date(startsRaw).toISOString() : new Date().toISOString(),
      ends_at: endsRaw ? new Date(endsRaw).toISOString() : null,
      is_active: formData.get("is_active") === "on",
    });
  } catch (error) {
    bounce("/announcements", error);
  }
  revalidatePath("/announcements");
  redirect("/announcements?saved=1");
}

export async function deleteAnnouncementAction(formData: FormData) {
  await requireAdminSession();
  try {
    await deleteAnnouncement(String(formData.get("id") || ""));
  } catch (error) {
    bounce("/announcements", error);
  }
  revalidatePath("/announcements");
  redirect("/announcements?saved=1");
}

// ============================================================
// Curated Templates CRUD (E4)
// ============================================================
export async function saveTemplateAction(formData: FormData) {
  await requireAdminSession();
  try {
    await upsertTemplate({
      id: String(formData.get("id") || "").trim(),
      category: String(formData.get("category") || "daily").trim(),
      title_i18n: readI18n(formData, "title"),
      description_i18n: readI18n(formData, "desc"),
      preview_asset_key: String(formData.get("preview_asset_key") || "").trim(),
      prompt_i18n: readI18n(formData, "prompt"),
      canvas_json: parseJSON<Record<string, unknown>>(formData.get("canvas_json"), { stickers: [] }, "canvas_json"),
      is_pro_only: formData.get("is_pro_only") === "on",
      is_active: formData.get("is_active") === "on",
      sort_order: Number(formData.get("sort_order") || 100),
    });
  } catch (error) {
    bounce("/templates", error);
  }
  revalidatePath("/templates");
  redirect("/templates?saved=1");
}

export async function deleteTemplateAction(formData: FormData) {
  await requireAdminSession();
  try {
    await deleteTemplate(String(formData.get("id") || ""));
  } catch (error) {
    bounce("/templates", error);
  }
  revalidatePath("/templates");
  redirect("/templates?saved=1");
}
