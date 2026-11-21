import { execFile } from "child_process";
import fs from "fs";
import path from "path";
import { promisify } from "util";
import { adminEmail, loadStore, saveStore, usingRemote } from "./store";
import { AdminError, type AuditRow, type EconomyRules, type LedgerRow, type Pack, type Profile } from "./types";

const exec = promisify(execFile);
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
    items: row.sticker_items || row.items || [],
  }));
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
    }),
  });
}

export async function saveUpload(packId: string, bytes: Buffer, filename: string) {
  const safe = filename.replace(/[^a-zA-Z0-9._-]/g, "") || "sticker.png";
  const stamp = `${packId.slice(0, 8)}-${Date.now()}-${safe}`;
  fs.mkdirSync(uploads, { recursive: true });
  const full = path.join(uploads, stamp);
  fs.writeFileSync(full, bytes);
  const thumbName = `thumb-${stamp}`;
  const thumb = path.join(uploads, thumbName);
  try {
    await exec("sips", ["-z", "160", "160", full, "--out", thumb]);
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

export async function searchUser(query: string): Promise<{ user: Profile; ledger: LedgerRow[]; audit: AuditRow[] } | null> {
  const q = query.trim();
  if (!q) return null;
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
  const encoded = encodeURIComponent(q);
  let rows = (await supabase(`/rest/v1/user_profiles?display_code=ilike.${encoded}&limit=1`)) as Array<Record<string, unknown>>;
  if (!rows[0]) {
    rows = (await supabase(`/rest/v1/user_profiles?revenuecat_app_user_id=eq.${encoded}&limit=1`)) as Array<Record<string, unknown>>;
  }
  const row = rows[0];
  if (!row) return null;
  const id = String(row.id);
  const inventory = (await supabase(`/rest/v1/user_inventory?user_id=eq.${id}&select=pack_id`)) as Array<{ pack_id: string }>;
  const ledger = (await supabase(
    `/rest/v1/fish_ledger?user_id=eq.${id}&select=id,user_id,delta,balance_after,reason_type,note,created_at&order=created_at.desc&limit=40`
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
  await supabase("/rest/v1/app_remote_config?config_key=eq.economy_rules", {
    method: "PATCH",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({ config_value: rules }),
  });
}

export function readUpload(name: string) {
  const safe = path.basename(name);
  const full = path.join(uploads, safe);
  if (!full.startsWith(uploads) || !fs.existsSync(full)) return null;
  return fs.readFileSync(full);
}
