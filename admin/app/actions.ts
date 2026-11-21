"use server";

import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { adjustFish, grantPack, grantPro, listPacks, saveRules, saveUpload, updatePack } from "@/lib/backend";
import { AdminError, LOCALES, type EconomyRules } from "@/lib/types";

function bounce(path: string, error: unknown): never {
  const message = error instanceof AdminError ? error.message : "没有保存成功";
  redirect(`${path}${path.includes("?") ? "&" : "?"}error=${encodeURIComponent(message)}`);
}

export async function login(formData: FormData) {
  const email = String(formData.get("email") || "");
  const password = String(formData.get("password") || "");
  const expectedEmail = process.env.ADMIN_EMAIL || "admin@peelpage.app";
  const expectedPassword = process.env.ADMIN_PASSWORD || "peelpage-admin";
  if (email !== expectedEmail || password !== expectedPassword) {
    redirect("/login?error=1");
  }
  const jar = await cookies();
  jar.set("peel_admin", "ok", { httpOnly: true, sameSite: "lax", path: "/" });
  redirect("/packs");
}

export async function logout() {
  const jar = await cookies();
  jar.delete("peel_admin");
  redirect("/login");
}

export async function savePack(formData: FormData) {
  const id = String(formData.get("id") || "");
  try {
    const packs = await listPacks();
    const current = packs.find((pack) => pack.id === id);
    if (!current) throw new AdminError("没有这个贴纸包");
    const title = { ...current.title_i18n };
    const description = { ...current.description_i18n };
    for (const locale of LOCALES) {
      const nextTitle = String(formData.get(`title_${locale}`) ?? "");
      const nextBody = String(formData.get(`desc_${locale}`) ?? "");
      if (nextTitle) title[locale] = nextTitle;
      if (nextBody) description[locale] = nextBody;
    }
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
    });
  } catch (error) {
    bounce("/packs", error);
  }
  revalidatePath("/packs");
  redirect("/packs?saved=1");
}

export async function uploadCover(formData: FormData) {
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

export async function adjustFishAction(formData: FormData) {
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

export async function saveRulesAction(formData: FormData) {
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
