-- PeelPage Complete Production Bootstrap (Migrations 0001..20261229010000 + Catalog Seed)
-- Safe to run in Supabase SQL Editor on a fresh or existing project (100% idempotent).

-- ============================================================
-- MIGRATION: 0001_init.sql
-- ============================================================
-- PeelPage P0 schema.
-- Diary text never lands here. This database stores shop catalog, fish ledger, and membership.

create extension if not exists pgcrypto;

-- ============================================================
-- 1. Profiles
-- ============================================================
create table if not exists public.user_profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    revenuecat_app_user_id text unique not null,
    apple_sub text unique,
    display_code text unique not null,
    is_pro boolean not null default false,
    pro_source text default 'none',
    pro_expires_at timestamptz,
    fish_balance integer not null default 0 check (fish_balance >= 0),
    app_mode text not null default 'minimal',
    locale text not null default 'en',
    last_active_at timestamptz default now(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_user_profiles_display_code on public.user_profiles(display_code);
create index if not exists idx_user_profiles_rc_id on public.user_profiles(revenuecat_app_user_id);

-- ============================================================
-- 2. Sticker packs and items
-- ============================================================
create table if not exists public.sticker_packs (
    id uuid primary key default gen_random_uuid(),
    slug text unique not null,
    category text not null,
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    cover_image_url text not null default '',
    badge_tag text,
    regular_price_fish integer not null default 0 check (regular_price_fish >= 0),
    pro_price_fish integer not null default 0 check (pro_price_fish >= 0),
    is_pro_exclusive boolean not null default false,
    status text not null default 'draft',
    sort_order integer not null default 100,
    available_from timestamptz,
    available_until timestamptz,
    asset_version integer not null default 1,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_sticker_packs_active on public.sticker_packs(status, category, sort_order);

create table if not exists public.sticker_items (
    id uuid primary key default gen_random_uuid(),
    pack_id uuid not null references public.sticker_packs(id) on delete cascade,
    item_key text unique not null,
    image_url text not null default '',
    thumbnail_url text not null default '',
    width_px integer not null default 512,
    height_px integer not null default 512,
    is_mood_eligible boolean not null default false,
    sort_order integer not null default 0,
    created_at timestamptz not null default now()
);

create index if not exists idx_sticker_items_pack on public.sticker_items(pack_id, sort_order);

-- ============================================================
-- 3. Inventory, ledger, config, audit
-- ============================================================
create table if not exists public.user_inventory (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    pack_id uuid not null references public.sticker_packs(id) on delete restrict,
    acquired_via text not null,
    paid_fish integer not null default 0,
    acquired_at timestamptz not null default now(),
    unique(user_id, pack_id)
);

create index if not exists idx_user_inventory_user on public.user_inventory(user_id);

create table if not exists public.fish_ledger (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    delta integer not null,
    balance_after integer not null,
    reason_type text not null,
    ref_id text,
    idempotency_key text unique not null,
    note text,
    created_at timestamptz not null default now()
);

create index if not exists idx_fish_ledger_user_time on public.fish_ledger(user_id, created_at desc);
create index if not exists idx_fish_ledger_user_ref on public.fish_ledger(user_id, reason_type, ref_id);

create table if not exists public.app_remote_config (
    config_key text primary key,
    config_value jsonb not null,
    description text,
    updated_at timestamptz not null default now()
);

insert into public.app_remote_config (config_key, config_value, description) values
('economy_rules', '{
  "welcome_bonus_fish": 50,
  "daily_first_journal_fish": 30,
  "extra_journal_fish": 10,
  "daily_journal_fish_cap": 60,
  "streak_7_bonus_fish": 100,
  "pro_fish_multiplier": 1.25
}'::jsonb, 'Fish rewards and the daily journal cap'),
('paywall_config', '{
  "default_trial_days": 7,
  "highlight_plan": "annual",
  "show_lifetime_option": true,
  "annual_display": "$29.99",
  "monthly_display": "$4.99",
  "weekly_display": "$1.99",
  "lifetime_display": "$79.99"
}'::jsonb, 'Paywall display when StoreKit products are unavailable')
on conflict (config_key) do nothing;

create table if not exists public.admin_audit_logs (
    id uuid primary key default gen_random_uuid(),
    admin_email text not null,
    target_user_id uuid references public.user_profiles(id),
    action_type text not null,
    payload jsonb not null,
    created_at timestamptz not null default now()
);

-- ============================================================
-- Helpers
-- ============================================================
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists user_profiles_touch on public.user_profiles;
create trigger user_profiles_touch before update on public.user_profiles
for each row execute function public.touch_updated_at();
drop trigger if exists sticker_packs_touch on public.sticker_packs;
create trigger sticker_packs_touch before update on public.sticker_packs
for each row execute function public.touch_updated_at();

create or replace function public.generate_display_code()
returns text
language plpgsql
as $$
declare
    alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    code text;
begin
    loop
        code := 'PG-';
        for i in 1..6 loop
            code := code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
        end loop;
        exit when not exists (select 1 from public.user_profiles where display_code = code);
    end loop;
    return code;
end;
$$;

create or replace function public.economy_rules()
returns jsonb
language sql
stable
as $$
    select config_value from public.app_remote_config where config_key = 'economy_rules';
$$;

-- Positive or negative fish movement. Idempotent on p_idempotency_key.
create or replace function public.apply_fish_delta(
    p_user_id uuid,
    p_delta integer,
    p_reason text,
    p_idempotency_key text,
    p_ref_id text,
    p_note text default null
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    v_balance integer;
    v_existing integer;
begin
    select balance_after into v_existing
    from public.fish_ledger
    where idempotency_key = p_idempotency_key;
    if found then
        return v_existing;
    end if;

    if p_delta = 0 then
        select fish_balance into v_balance from public.user_profiles where id = p_user_id;
        return coalesce(v_balance, 0);
    end if;

    update public.user_profiles
    set fish_balance = fish_balance + p_delta
    where id = p_user_id
      and fish_balance + p_delta >= 0
    returning fish_balance into v_balance;

    if not found then
        raise exception 'INSUFFICIENT_FISH';
    end if;

    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, note)
    values (p_user_id, p_delta, v_balance, p_reason, p_ref_id, p_idempotency_key, p_note);

    return v_balance;
end;
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_bonus integer;
begin
    insert into public.user_profiles (id, revenuecat_app_user_id, display_code, fish_balance, locale)
    values (
        new.id,
        new.id::text,
        public.generate_display_code(),
        0,
        coalesce(new.raw_user_meta_data->>'locale', 'en')
    );

    v_bonus := coalesce((public.economy_rules()->>'welcome_bonus_fish')::int, 50);
    perform public.apply_fish_delta(new.id, v_bonus, 'welcome_gift', 'welcome:' || new.id::text, 'welcome', 'welcome');

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    select new.id, id, 'free_claim', 0
    from public.sticker_packs
    where status = 'published'
      and regular_price_fish = 0
      and is_pro_exclusive = false
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- ============================================================
-- Purchase. Same decisions as PenguinCore.DualPrice.
-- ============================================================
create or replace function public.purchase_sticker_pack(
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_is_pro_active boolean;
    v_final_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_existing_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select balance_after into v_existing_balance
    from public.fish_ledger where idempotency_key = p_idempotency_key;
    if found then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_pack from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());
    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (select 1 from public.user_inventory where user_id = v_user_id and pack_id = p_pack_id) then
        return jsonb_build_object('status', 'already_owned', 'fish_balance', v_profile.fish_balance);
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    if v_is_pro_active then
        v_final_price := v_pack.pro_price_fish;
        v_acquired_via := case when v_final_price = 0 then 'pro_free' else 'fish_pro_discount' end;
    else
        v_final_price := v_pack.regular_price_fish;
        v_acquired_via := case when v_final_price = 0 then 'free_claim' else 'fish_regular' end;
    end if;

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_final_price, 'shop_purchase', p_idempotency_key, p_pack_id::text, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_user_id, p_pack_id, v_acquired_via, v_final_price);

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_final_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance
    );
end;
$$;

-- Diary text stays on device. The server only enforces the cap and idempotency.
-- Dates older than 14 days are rejected so a modified client cannot mint a year of fish.
drop function if exists public.claim_journal_reward(text, text, integer);
create or replace function public.claim_journal_reward(
    p_date_key text,
    p_entry_id text,
    p_streak_days integer
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_count integer;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_streak_key text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_date_key !~ '^\d{4}-\d{2}-\d{2}$' or p_entry_id is null or length(p_entry_id) < 4 then
        raise exception 'BAD_DATE';
    end if;
    if p_date_key::date > (now() at time zone 'utc')::date + 1 then
        raise exception 'BAD_DATE';
    end if;
    if p_date_key::date < (now() at time zone 'utc')::date - 14 then
        raise exception 'REWARD_EXPIRED';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_rules := public.economy_rules();
    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.25) else 1 end;

    v_journal_key := 'journal:' || p_date_key || ':' || p_entry_id;
    if not exists (select 1 from public.fish_ledger where idempotency_key = v_journal_key) then
        select count(*), coalesce(sum(delta), 0)
          into v_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || p_date_key;

        v_base := case when v_count = 0
            then coalesce((v_rules->>'daily_first_journal_fish')::int, 30)
            else coalesce((v_rules->>'extra_journal_fish')::int, 10) end;
        v_scaled := round(v_base * v_multiplier);
        v_room := greatest(0, coalesce((v_rules->>'daily_journal_fish_cap')::int, 60) - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || p_date_key, null
            );
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));
        end if;
    else
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    end if;

    if coalesce(p_streak_days, 0) > 0 and p_streak_days % 7 = 0 then
        v_streak_key := 'streak7:' || p_date_key || ':' || p_streak_days::text;
        if not exists (select 1 from public.fish_ledger where idempotency_key = v_streak_key) then
            v_fish := coalesce((v_rules->>'streak_7_bonus_fish')::int, 100);
            if v_fish > 0 then
                v_balance := public.apply_fish_delta(
                    v_user_id, v_fish, 'streak_bonus', v_streak_key, 'streak:' || p_streak_days::text, null
                );
                v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                    'delta', v_fish, 'reason_type', 'streak_bonus', 'idempotency_key', v_streak_key, 'balance', v_balance
                ));
            end if;
        end if;
    end if;

    select fish_balance into v_balance from public.user_profiles where id = v_user_id;
    return jsonb_build_object('grants', v_grants, 'fish_balance', v_balance);
end;
$$;

-- Service-role helpers used by the admin and the RevenueCat webhook.
create or replace function public.assert_service_role()
returns void
language plpgsql
as $$
begin
    if coalesce(auth.role(), '') <> 'service_role' and current_user not in ('postgres', 'supabase_admin') then
        raise exception 'FORBIDDEN';
    end if;
end;
$$;

create or replace function public.service_adjust_fish(
    p_user_id uuid,
    p_delta integer,
    p_note text,
    p_admin_email text
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    v_balance integer;
    v_key text := 'admin:' || gen_random_uuid()::text;
begin
    perform public.assert_service_role();
    if p_note is null or length(trim(p_note)) < 2 then
        raise exception 'REASON_REQUIRED';
    end if;
    perform 1 from public.user_profiles where id = p_user_id for update;
    v_balance := public.apply_fish_delta(p_user_id, p_delta, 'admin_adjust', v_key, null, p_note);
    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (p_admin_email, p_user_id, case when p_delta >= 0 then 'grant_fish' else 'deduct_fish' end,
            jsonb_build_object('delta', p_delta, 'note', p_note, 'balance', v_balance));
    return v_balance;
end;
$$;

create or replace function public.service_grant_pack(
    p_user_id uuid,
    p_pack_id uuid,
    p_note text,
    p_admin_email text
) returns void
language plpgsql
security definer
set search_path = public
as $$
begin
    perform public.assert_service_role();
    if p_note is null or length(trim(p_note)) < 2 then
        raise exception 'REASON_REQUIRED';
    end if;
    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (p_user_id, p_pack_id, 'admin_grant', 0)
    on conflict (user_id, pack_id) do nothing;
    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (p_admin_email, p_user_id, 'grant_pack', jsonb_build_object('pack_id', p_pack_id, 'note', p_note));
end;
$$;

create or replace function public.service_grant_pro(
    p_user_id uuid,
    p_days integer,
    p_note text,
    p_admin_email text
) returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
    v_expires timestamptz;
begin
    perform public.assert_service_role();
    if p_note is null or length(trim(p_note)) < 2 then
        raise exception 'REASON_REQUIRED';
    end if;
    if p_days is null or p_days < 1 or p_days > 366 then
        raise exception 'BAD_DAYS';
    end if;
    v_expires := now() + make_interval(days => p_days);
    update public.user_profiles
    set is_pro = true,
        pro_source = 'admin_grant',
        pro_expires_at = greatest(coalesce(pro_expires_at, now()), now()) + make_interval(days => p_days)
    where id = p_user_id
    returning pro_expires_at into v_expires;
    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (p_admin_email, p_user_id, 'grant_pro_temp', jsonb_build_object('days', p_days, 'note', p_note, 'expires', v_expires));
    return v_expires;
end;
$$;

create or replace function public.service_apply_revenuecat(
    p_app_user_id text,
    p_event_type text,
    p_expires_at timestamptz,
    p_product_id text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user uuid;
begin
    perform public.assert_service_role();
    select id into v_user from public.user_profiles where revenuecat_app_user_id = p_app_user_id;
    if v_user is null then
        return;
    end if;

    if p_event_type in ('INITIAL_PURCHASE', 'RENEWAL', 'UNCANCELLATION', 'NON_RENEWING_PURCHASE', 'PRODUCT_CHANGE') then
        update public.user_profiles
        set is_pro = true,
            pro_source = case when p_expires_at is null then 'lifetime' else 'subscription' end,
            pro_expires_at = p_expires_at
        where id = v_user;
    elsif p_event_type = 'EXPIRATION' then
        update public.user_profiles
        set is_pro = false,
            pro_source = 'none',
            pro_expires_at = p_expires_at
        where id = v_user;
    end if;
end;
$$;

-- ============================================================
-- RLS
-- ============================================================
alter table public.user_profiles enable row level security;
alter table public.sticker_packs enable row level security;
alter table public.sticker_items enable row level security;
alter table public.user_inventory enable row level security;
alter table public.fish_ledger enable row level security;
alter table public.app_remote_config enable row level security;
alter table public.admin_audit_logs enable row level security;

drop policy if exists profile_select_own on public.user_profiles;
create policy profile_select_own on public.user_profiles
for select to authenticated using (id = auth.uid());

drop policy if exists profile_update_own on public.user_profiles;
create policy profile_update_own on public.user_profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

revoke update on public.user_profiles from authenticated;
grant update (locale, last_active_at, apple_sub) on public.user_profiles to authenticated;

drop policy if exists packs_read_published on public.sticker_packs;
create policy packs_read_published on public.sticker_packs
for select to authenticated
using (
    status = 'published'
    and (available_from is null or available_from <= now())
    and (available_until is null or available_until >= now())
);

drop policy if exists items_read_published on public.sticker_items;
create policy items_read_published on public.sticker_items
for select to authenticated
using (exists (
    select 1 from public.sticker_packs p
    where p.id = pack_id and p.status = 'published'
));

drop policy if exists inventory_read_own on public.user_inventory;
create policy inventory_read_own on public.user_inventory
for select to authenticated using (user_id = auth.uid());

drop policy if exists ledger_read_own on public.fish_ledger;
create policy ledger_read_own on public.fish_ledger
for select to authenticated using (user_id = auth.uid());

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to authenticated using (config_key in ('economy_rules', 'paywall_config'));

grant select on public.user_profiles, public.sticker_packs, public.sticker_items,
    public.user_inventory, public.fish_ledger, public.app_remote_config to authenticated;
grant execute on function public.purchase_sticker_pack(uuid, text) to authenticated;
grant execute on function public.claim_journal_reward(text, text, integer) to authenticated;

-- Security definer helpers must not be callable by the client. They mint fish.
revoke all on function public.apply_fish_delta(uuid, integer, text, text, text, text) from public, anon, authenticated;
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.assert_service_role() from public, anon, authenticated;
revoke all on function public.service_adjust_fish(uuid, integer, text, text) from public, anon, authenticated;
revoke all on function public.service_grant_pack(uuid, uuid, text, text) from public, anon, authenticated;
revoke all on function public.service_grant_pro(uuid, integer, text, text) from public, anon, authenticated;
revoke all on function public.service_apply_revenuecat(text, text, timestamptz, text) from public, anon, authenticated;
grant execute on function public.service_adjust_fish(uuid, integer, text, text) to service_role;
grant execute on function public.service_grant_pack(uuid, uuid, text, text) to service_role;
grant execute on function public.service_grant_pro(uuid, integer, text, text) to service_role;
grant execute on function public.service_apply_revenuecat(text, text, timestamptz, text) to service_role;

-- Seed catalog lives in shared/seed-catalog.json. Import it from the admin or:
--   psql "$DATABASE_URL" -f supabase/seed.sql

-- ============================================================
-- MIGRATION: 0002_core_items.sql
-- ============================================================
-- PeelPage Core Items, Generic Rewards, and Penguin State migration.

-- ============================================================
-- 1. Shop items & user item inventory
-- ============================================================
create table if not exists public.shop_items (
    id text primary key,
    kind text not null check (kind in ('food', 'consumable', 'decor', 'outfit', 'gacha', 'bundle')),
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    asset_key text not null default '',
    regular_price_fish integer not null default 0 check (regular_price_fish >= 0),
    pro_price_fish integer not null default 0 check (pro_price_fish >= 0),
    sale_price_fish integer check (sale_price_fish is null or sale_price_fish >= 0),
    sale_until timestamptz,
    is_pro_exclusive boolean not null default false,
    is_available boolean not null default true,
    stackable boolean not null default false,
    max_owned integer check (max_owned is null or max_owned >= 1),
    sort_order integer not null default 100,
    metadata_json text not null default '{}',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_shop_items_kind_active on public.shop_items(is_available, kind, sort_order);

drop trigger if exists shop_items_touch on public.shop_items;
create trigger shop_items_touch before update on public.shop_items
for each row execute function public.touch_updated_at();

create table if not exists public.user_items (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    item_id text not null references public.shop_items(id) on delete restrict,
    quantity integer not null default 0 check (quantity >= 0),
    updated_at timestamptz not null default now(),
    unique(user_id, item_id)
);

create index if not exists idx_user_items_user on public.user_items(user_id);

drop trigger if exists user_items_touch on public.user_items;
create trigger user_items_touch before update on public.user_items
for each row execute function public.touch_updated_at();

-- ============================================================
-- 2. Penguin state on user_profiles + reward_rules config
-- ============================================================
alter table public.user_profiles
    add column if not exists penguin_state jsonb not null default '{}'::jsonb;

insert into public.app_remote_config (config_key, config_value, description) values
('reward_rules', '{
  "quest": {"amount": 15, "daily_cap": 45},
  "friend_greeting": {"amount": 5, "daily_cap": 15},
  "adventure_return": {"amount": 20, "daily_cap": 60},
  "mood_jar": {"amount": 50, "daily_cap": 50},
  "return_gift": {"amount": 30, "daily_cap": 30}
}'::jsonb, 'Generic reward amounts and daily caps by reason')
on conflict (config_key) do nothing;

-- ============================================================
-- 3. RPCs: purchase_item, consume_item, claim_reward, save_penguin_state
-- ============================================================
create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = p_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item from public.shop_items
    where id = p_item_id and is_available = true;
    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = p_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', p_idempotency_key, p_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, p_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

create or replace function public.consume_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text,
    p_ref_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    update public.user_items
    set quantity = quantity - p_quantity
    where user_id = v_user_id
      and item_id = p_item_id
      and quantity >= p_quantity
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    return jsonb_build_object(
        'status', 'consumed',
        'item_id', p_item_id,
        'quantity', v_remaining
    );
end;
$$;

create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_rule jsonb;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_reason is null or length(trim(p_reason)) < 2 or p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->p_reason;
    if v_rule is null then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_amount := coalesce((v_rule->>'amount')::integer, 0);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);
    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = p_reason
      and delta > 0
      and created_at >= date_trunc('day', now() at time zone 'utc');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, p_reason, p_idempotency_key, p_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

create or replace function public.save_penguin_state(
    p_state jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_state is null or jsonb_typeof(p_state) <> 'object' then
        raise exception 'INVALID_PENGUIN_STATE';
    end if;
    if octet_length(p_state::text) > 32768 then
        raise exception 'PENGUIN_STATE_TOO_LARGE';
    end if;

    update public.user_profiles
    set penguin_state = p_state
    where id = v_user_id;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    return jsonb_build_object('status', 'saved');
end;
$$;

-- ============================================================
-- 4. RLS & Permissions
-- ============================================================
alter table public.shop_items enable row level security;
alter table public.user_items enable row level security;

drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
for select to authenticated using (is_available = true);

drop policy if exists user_items_select_own on public.user_items;
create policy user_items_select_own on public.user_items
for select to authenticated using (user_id = auth.uid());

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to authenticated using (config_key in ('economy_rules', 'paywall_config', 'reward_rules'));

grant select on public.shop_items, public.user_items to authenticated;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
revoke all on function public.consume_item(text, integer, text, text) from public, anon, authenticated;
revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
revoke all on function public.save_penguin_state(jsonb) from public, anon, authenticated;

grant execute on function public.purchase_item(text, integer, text) to authenticated;
grant execute on function public.consume_item(text, integer, text, text) to authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;
grant execute on function public.save_penguin_state(jsonb) to authenticated;

-- ============================================================
-- MIGRATION: 0003_progress.sql
-- ============================================================
-- PeelPage Progress: Server-computed streaks (G3), Streak Freezes (B5),
-- Gacha (B6), Pro Monthly Perks (E2), Timed Sales (E3), and Quest/Achievement rules (B4).

-- ============================================================
-- 1. E3: Timed fish-price sales on sticker_packs
-- ============================================================
alter table public.sticker_packs
    add column if not exists sale_price_fish integer check (sale_price_fish is null or sale_price_fish >= 0),
    add column if not exists sale_until timestamptz;

-- ============================================================
-- 2. B5: Streak freezes table & RPC
-- ============================================================
create table if not exists public.streak_freezes (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    day_key text not null check (day_key ~ '^\d{4}-\d{2}-\d{2}$'),
    created_at timestamptz not null default now(),
    unique (user_id, day_key)
);

create index if not exists idx_streak_freezes_user_day
    on public.streak_freezes(user_id, day_key);

alter table public.streak_freezes enable row level security;

drop policy if exists streak_freezes_read_own on public.streak_freezes;
create policy streak_freezes_read_own on public.streak_freezes
    for select to authenticated using (user_id = auth.uid());

grant select on public.streak_freezes to authenticated;

create or replace function public.apply_streak_freeze(
    p_day_key text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_day_key is null or p_day_key !~ '^\d{4}-\d{2}-\d{2}$' then
        raise exception 'BAD_DATE';
    end if;

    if exists (
        select 1 from public.streak_freezes
        where user_id = v_user_id and day_key = p_day_key
    ) then
        select coalesce(quantity, 0) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = 'item_streak_freeze';
        return jsonb_build_object(
            'status', 'already_frozen',
            'day_key', p_day_key,
            'remaining', coalesce(v_remaining, 0)
        );
    end if;

    update public.user_items
    set quantity = quantity - 1
    where user_id = v_user_id
      and item_id = 'item_streak_freeze'
      and quantity >= 1
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.streak_freezes (user_id, day_key)
    values (v_user_id, p_day_key)
    on conflict (user_id, day_key) do nothing;

    return jsonb_build_object(
        'status', 'frozen',
        'day_key', p_day_key,
        'remaining', v_remaining
    );
end;
$$;

revoke all on function public.apply_streak_freeze(text, text) from public, anon, authenticated;
grant execute on function public.apply_streak_freeze(text, text) to authenticated;

-- ============================================================
-- 3. G3: Server-computed streak in claim_journal_reward
-- ============================================================
create or replace function public.claim_journal_reward(
    p_date_key text,
    p_entry_id text,
    p_streak_days integer default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_count integer;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_streak_key text;
    v_computed_streak integer := 0;
    v_cursor date;
    v_steps integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_date_key !~ '^\d{4}-\d{2}-\d{2}$' or p_entry_id is null or length(p_entry_id) < 4 then
        raise exception 'BAD_DATE';
    end if;
    if p_date_key::date > (now() at time zone 'utc')::date + 1 then
        raise exception 'BAD_DATE';
    end if;
    if p_date_key::date < (now() at time zone 'utc')::date - 14 then
        raise exception 'REWARD_EXPIRED';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_rules := public.economy_rules();
    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.25) else 1 end;

    v_journal_key := 'journal:' || p_date_key || ':' || p_entry_id;
    if not exists (select 1 from public.fish_ledger where idempotency_key = v_journal_key) then
        select count(*), coalesce(sum(delta), 0)
          into v_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || p_date_key;

        v_base := case when v_count = 0
            then coalesce((v_rules->>'daily_first_journal_fish')::int, 30)
            else coalesce((v_rules->>'extra_journal_fish')::int, 10) end;
        v_scaled := round(v_base * v_multiplier);
        v_room := greatest(0, coalesce((v_rules->>'daily_journal_fish_cap')::int, 60) - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || p_date_key, null
            );
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));
        end if;
    else
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    end if;

    -- G3: Compute streak directly from server ledger (day: refs) + streak_freezes.
    -- Client p_streak_days is ignored so a modified client cannot forge streak bonuses.
    v_cursor := p_date_key::date;
    while v_steps < 3650 loop
        exit when not exists (
            select 1
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward'
              and ref_id = 'day:' || to_char(v_cursor, 'YYYY-MM-DD')
            union all
            select 1
            from public.streak_freezes
            where user_id = v_user_id
              and day_key = to_char(v_cursor, 'YYYY-MM-DD')
        );
        v_computed_streak := v_computed_streak + 1;
        v_cursor := v_cursor - 1;
        v_steps := v_steps + 1;
    end loop;

    if v_computed_streak > 0 and v_computed_streak % 7 = 0 then
        v_streak_key := 'streak7:' || p_date_key || ':' || v_computed_streak::text;
        if not exists (select 1 from public.fish_ledger where idempotency_key = v_streak_key) then
            v_fish := coalesce((v_rules->>'streak_7_bonus_fish')::int, 100);
            if v_fish > 0 then
                v_balance := public.apply_fish_delta(
                    v_user_id, v_fish, 'streak_bonus', v_streak_key, 'streak:' || v_computed_streak::text, null
                );
                v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                    'delta', v_fish, 'reason_type', 'streak_bonus', 'idempotency_key', v_streak_key, 'balance', v_balance
                ));
            end if;
        end if;
    end if;

    select fish_balance into v_balance from public.user_profiles where id = v_user_id;
    return jsonb_build_object(
        'grants', v_grants,
        'fish_balance', v_balance,
        'computed_streak', v_computed_streak
    );
end;
$$;

revoke all on function public.claim_journal_reward(text, text, integer) from public, anon, authenticated;
grant execute on function public.claim_journal_reward(text, text, integer) to authenticated;

-- ============================================================
-- 4. B4: Reward rules update for achievements
-- ============================================================
update public.app_remote_config
set config_value = coalesce(config_value, '{}'::jsonb) || jsonb_build_object(
    'achievement', jsonb_build_object('amount', 50, 'daily_cap', 500)
)
where config_key = 'reward_rules';

-- ============================================================
-- 5. E2: Pro monthly perks (monthly gift item + 1 free streak freeze/month)
-- ============================================================
create table if not exists public.pro_monthly_claims (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    month_key text not null check (month_key ~ '^\d{4}-\d{2}$'),
    claimed_at timestamptz not null default now(),
    primary key (user_id, month_key)
);

alter table public.pro_monthly_claims enable row level security;

drop policy if exists pro_monthly_claims_read_own on public.pro_monthly_claims;
create policy pro_monthly_claims_read_own on public.pro_monthly_claims
    for select to authenticated using (user_id = auth.uid());

grant select on public.pro_monthly_claims to authenticated;

-- Seed progress items in shop_items so foreign keys on user_items are satisfied.
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order
) values
(
    'item_streak_freeze', 'consumable',
    '{"en":"Ice Streak Freeze","zh":"冰块冻结卡"}'::jsonb,
    '{"en":"Protects your streak on a missed day. Hold up to 2.","zh":"漏写一天时自动保护连胜，最多持有 2 张。"}'::jsonb,
    'stk_item_streak_freeze', 50, 50, false, true, true, 2, 10
),
(
    'gacha_antarctic_box', 'gacha',
    '{"en":"Antarctic Mystery Box","zh":"南极扭蛋盲盒"}'::jsonb,
    '{"en":"Draw a random limited sticker or decor. Duplicates refund 15-20 fish.","zh":"随机抽取限定贴纸或小屋装饰，重复返还 15-20 小鱼干。"}'::jsonb,
    'stk_item_gacha_box', 60, 60, false, true, true, null, 20
),
(
    'pro_monthly_gift_item', 'decor',
    '{"en":"Pro Monthly Starlight Charm","zh":"Pro 月度星光挂饰"}'::jsonb,
    '{"en":"Exclusive monthly keepsake for PeelPage Pro members.","zh":"PeelPage Pro 会员每月免费领取的限定纪念物。"}'::jsonb,
    'stk_item_pro_monthly_gift', 0, 0, true, true, true, null, 30
),
(
    'gacha_aurora_seal', 'decor',
    '{"en":"Aurora Baby Seal","zh":"极光小海豹"}'::jsonb,
    '{"en":"Gacha collectible.","zh":"扭蛋限定收藏。"}'::jsonb,
    'stk_item_gacha_seal', 0, 0, false, false, false, 1, 901
),
(
    'gacha_ice_tea', 'food',
    '{"en":"Glacier Iced Tea","zh":"冰川冰茶"}'::jsonb,
    '{"en":"Gacha collectible.","zh":"扭蛋限定收藏。"}'::jsonb,
    'stk_item_gacha_tea', 0, 0, false, false, false, 1, 902
),
(
    'gacha_snow_globe', 'decor',
    '{"en":"Antarctic Snow Globe","zh":"南极水晶球"}'::jsonb,
    '{"en":"Gacha collectible.","zh":"扭蛋限定收藏。"}'::jsonb,
    'stk_item_gacha_globe', 0, 0, false, false, false, 1, 903
),
(
    'gacha_polaroid_aurora', 'decor',
    '{"en":"Aurora Polaroid Frame","zh":"极光拍立得相框"}'::jsonb,
    '{"en":"Gacha collectible.","zh":"扭蛋限定收藏。"}'::jsonb,
    'stk_item_gacha_frame', 0, 0, false, false, false, 1, 904
),
(
    'gacha_knit_hat', 'outfit',
    '{"en":"Cozy Knit Beanie","zh":"暖暖针织帽"}'::jsonb,
    '{"en":"Gacha collectible.","zh":"扭蛋限定收藏。"}'::jsonb,
    'stk_outfit_head_knit', 0, 0, false, false, false, 1, 905
),
(
    'gacha_star_lantern', 'decor',
    '{"en":"Starlight Lantern","zh":"星光小灯笼"}'::jsonb,
    '{"en":"Gacha collectible.","zh":"扭蛋限定收藏。"}'::jsonb,
    'stk_decor_slot_lantern', 0, 0, false, false, false, 1, 906
),
(
    'gacha_crown_penguin', 'outfit',
    '{"en":"Starry Penguin Crown","zh":"星空企鹅王冠"}'::jsonb,
    '{"en":"Epic gacha collectible.","zh":"史诗扭蛋限定收藏。"}'::jsonb,
    'stk_item_gacha_crown', 0, 0, false, false, false, 1, 907
),
(
    'gacha_crystal_igloo', 'decor',
    '{"en":"Crystal Igloo Window","zh":"水晶冰屋窗景"}'::jsonb,
    '{"en":"Epic gacha collectible.","zh":"史诗扭蛋限定收藏。"}'::jsonb,
    'stk_decor_window_crystal', 0, 0, false, false, false, 1, 908
)
on conflict (id) do nothing;

create or replace function public.claim_pro_monthly_perks(
    p_month_key text,
    p_idempotency_key text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_is_pro_active boolean;
    v_freeze_qty integer := 0;
    v_granted_freeze boolean := false;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_month_key is null or p_month_key !~ '^\d{4}-\d{2}$' then
        raise exception 'BAD_MONTH';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    if exists (
        select 1 from public.pro_monthly_claims
        where user_id = v_user_id and month_key = p_month_key
    ) then
        return jsonb_build_object('status', 'already_claimed', 'month_key', p_month_key);
    end if;

    insert into public.pro_monthly_claims (user_id, month_key)
    values (v_user_id, p_month_key);

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, 'pro_monthly_gift_item', 1)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + 1;

    select coalesce(quantity, 0) into v_freeze_qty
    from public.user_items
    where user_id = v_user_id and item_id = 'item_streak_freeze';

    if coalesce(v_freeze_qty, 0) < 2 then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, 'item_streak_freeze', 1)
        on conflict (user_id, item_id) do update
            set quantity = least(2, public.user_items.quantity + 1);
        v_granted_freeze := true;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'month_key', p_month_key,
        'gift_item_id', 'pro_monthly_gift_item',
        'granted_freeze', v_granted_freeze
    );
end;
$$;

revoke all on function public.claim_pro_monthly_perks(text, text) from public, anon, authenticated;
grant execute on function public.claim_pro_monthly_perks(text, text) to authenticated;

-- ============================================================
-- 6. B6: Server-authoritative Gacha pull RPC
-- ============================================================
create or replace function public.pull_gacha(
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_cost integer := 60;
    v_balance integer;
    v_roll integer;
    v_item_id text;
    v_rarity text;
    v_refund integer := 0;
    v_owned integer := 0;
    v_is_dup boolean := false;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    v_balance := public.apply_fish_delta(
        v_user_id, -v_cost, 'gacha_pull', p_idempotency_key, 'gacha_antarctic_box', 'gacha'
    );

    -- Weighted roll across 145 total weight (30+30+30+15+15+15+5+5)
    v_roll := floor(random() * 145)::integer;
    if v_roll < 30 then
        v_item_id := 'gacha_aurora_seal'; v_rarity := 'common';
    elsif v_roll < 60 then
        v_item_id := 'gacha_ice_tea'; v_rarity := 'common';
    elsif v_roll < 90 then
        v_item_id := 'gacha_snow_globe'; v_rarity := 'common';
    elsif v_roll < 105 then
        v_item_id := 'gacha_polaroid_aurora'; v_rarity := 'rare';
    elsif v_roll < 120 then
        v_item_id := 'gacha_knit_hat'; v_rarity := 'rare';
    elsif v_roll < 135 then
        v_item_id := 'gacha_star_lantern'; v_rarity := 'rare';
    elsif v_roll < 140 then
        v_item_id := 'gacha_crown_penguin'; v_rarity := 'epic';
    else
        v_item_id := 'gacha_crystal_igloo'; v_rarity := 'epic';
    end if;

    select coalesce(quantity, 0) into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id;

    if coalesce(v_owned, 0) > 0 then
        v_is_dup := true;
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', p_idempotency_key || ':refund', v_item_id, 'duplicate'
        );
    else
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = public.user_items.quantity + 1;
    end if;

    return jsonb_build_object(
        'status', 'pulled',
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.pull_gacha(text) from public, anon, authenticated;
grant execute on function public.pull_gacha(text) to authenticated;

-- ============================================================
-- MIGRATION: 0004_world.sql
-- ============================================================
-- PeelPage World: Cottage Decor, Bundles, Adventures, and Seasonal Events.

-- ============================================================
-- 1. Seed world decor & bundle items into shop_items
-- ============================================================
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, is_pro_exclusive, is_available,
    stackable, max_owned, sort_order, metadata_json
) values
(
    'decor_wallpaper_aurora', 'decor',
    '{"en":"Aurora Night Wallpaper","zh":"极光夜色壁纸"}'::jsonb,
    '{"en":"Soft pastel ribbons drifting across the cottage walls.","zh":"温柔的粉紫极光流动在小屋墙面上。"}'::jsonb,
    'stk_decor_wallpaper_aurora', 240, 160, false, true, false, 1, 301,
    '{"slot":"wallpaper","theme_tag":"aurora"}'
),
(
    'decor_wallpaper_cozy_wood', 'decor',
    '{"en":"Cozy Cream Paneling","zh":"暖奶油木饰墙"}'::jsonb,
    '{"en":"Warm cream and sage wainscoting for quiet journaling.","zh":"温暖奶油与鼠尾草绿的木质护墙板。"}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 180, 120, false, true, false, 1, 302,
    '{"slot":"wallpaper","theme_tag":"hygge"}'
),
(
    'decor_floor_ice', 'decor',
    '{"en":"Glacier Tile Floor","zh":"冰川浅蓝地板"}'::jsonb,
    '{"en":"Smooth pale glacier tiles that shimmer gently.","zh":"泛着柔光的浅蓝冰川方砖。"}'::jsonb,
    'stk_decor_floor_ice', 140, 90, false, true, false, 1, 303,
    '{"slot":"floor","theme_tag":"aurora"}'
),
(
    'decor_floor_oak', 'decor',
    '{"en":"Honey Oak Floor","zh":"蜂蜜橡木地板"}'::jsonb,
    '{"en":"Toasty oak planks that warm up snowy evenings.","zh":"让雪夜小屋瞬间暖融融的橡木地板。"}'::jsonb,
    'stk_decor_floor_oak', 160, 110, false, true, false, 1, 304,
    '{"slot":"floor","theme_tag":"hygge"}'
),
(
    'decor_window_arch', 'decor',
    '{"en":"Arched Sky Window","zh":"拱形观景窗"}'::jsonb,
    '{"en":"Frames the live sky, aurora, and snowfall outside.","zh":"把窗外的昼夜天光与雪景框成一幅画。"}'::jsonb,
    'stk_decor_window_arch', 220, 150, false, true, false, 1, 305,
    '{"slot":"window","theme_tag":"aurora"}'
),
(
    'decor_window_porthole', 'decor',
    '{"en":"Brass Porthole Window","zh":"黄铜舷窗"}'::jsonb,
    '{"en":"A cozy explorer porthole overlooking Antarctica.","zh":"像极地探险船一样的圆圆黄铜舷窗。"}'::jsonb,
    'stk_decor_window_porthole', 260, 170, false, true, false, 1, 306,
    '{"slot":"window","theme_tag":"hygge"}'
),
(
    'decor_rug_cream', 'decor',
    '{"en":"Woven Cream Rug","zh":"奶油编织地毯"}'::jsonb,
    '{"en":"Soft oval rug right under your penguin''s feet.","zh":"踩上去软绵绵的椭圆编织地毯。"}'::jsonb,
    'stk_decor_rug_cream', 90, 60, false, true, false, 1, 307,
    '{"slot":"rug","theme_tag":"hygge"}'
),
(
    'decor_desk_birch', 'decor',
    '{"en":"Birch Writing Desk","zh":"白桦手账书桌"}'::jsonb,
    '{"en":"A tidy little desk for fountain pens and postcards.","zh":"摆满钢笔和明信片的小巧白桦书桌。"}'::jsonb,
    'stk_decor_desk_birch', 200, 140, false, true, false, 1, 308,
    '{"slot":"desk","theme_tag":"hygge"}'
),
(
    'decor_lamp_warm', 'decor',
    '{"en":"Warm Table Lamp","zh":"暖光小台灯"}'::jsonb,
    '{"en":"Casts a gentle honey glow after sunset.","zh":"天黑后自动点亮温柔的琥珀光晕。"}'::jsonb,
    'stk_decor_lamp_warm', 120, 80, false, true, false, 1, 309,
    '{"slot":"lamp","theme_tag":"aurora"}'
),
(
    'decor_plant_fern', 'decor',
    '{"en":"Potted Frost Fern","zh":"霜叶小蕨盆栽"}'::jsonb,
    '{"en":"A cheerful touch of sage green in the corner.","zh":"给角落增添一抹清新鼠尾草绿。"}'::jsonb,
    'stk_decor_plant_fern', 80, 60, false, true, false, 1, 310,
    '{"slot":"plant","theme_tag":"hygge"}'
),
(
    'decor_shelf_jar', 'decor',
    '{"en":"Mood Jar Display Shelf","zh":"心情罐陈列架"}'::jsonb,
    '{"en":"Showcases miniature mood jars and travel keepsakes.","zh":"把迷你心情罐和南极纪念品摆在墙上。"}'::jsonb,
    'stk_decor_shelf_jar', 520, 360, false, true, false, 1, 311,
    '{"slot":"shelf","theme_tag":"aurora"}'
),
(
    'bundle_aurora_cottage', 'bundle',
    '{"en":"Aurora Cottage Set","zh":"极光小屋主题套装"}'::jsonb,
    '{"en":"Complete set: Aurora Wallpaper, Glacier Floor, Arched Window, Warm Lamp & Shelf.","zh":"整套包含极光壁纸、冰川地板、拱形窗、暖光台灯与陈列架。"}'::jsonb,
    'stk_decor_wallpaper_aurora', 980, 800, false, true, false, 1, 320,
    '{"item_ids":["decor_wallpaper_aurora","decor_floor_ice","decor_window_arch","decor_lamp_warm","decor_shelf_jar"],"theme_tag":"aurora"}'
),
(
    'bundle_woodland_hygge', 'bundle',
    '{"en":"Hygge Cabin Set","zh":"暖木小屋主题套装"}'::jsonb,
    '{"en":"Complete set: Cream Paneling, Honey Oak Floor, Porthole, Cream Rug, Birch Desk & Fern.","zh":"整套包含木饰墙、橡木地板、黄铜舷窗、编织地毯、白桦书桌与小蕨盆栽。"}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 880, 800, false, true, false, 1, 321,
    '{"item_ids":["decor_wallpaper_cozy_wood","decor_floor_oak","decor_window_porthole","decor_rug_cream","decor_desk_birch","decor_plant_fern"],"theme_tag":"hygge"}'
)
on conflict (id) do update set
    kind = excluded.kind,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    asset_key = excluded.asset_key,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    is_pro_exclusive = excluded.is_pro_exclusive,
    is_available = excluded.is_available,
    stackable = excluded.stackable,
    max_owned = excluded.max_owned,
    sort_order = excluded.sort_order,
    metadata_json = excluded.metadata_json;

-- Ensure reward_rules includes adventure_reward alias and seasonal_event
update public.app_remote_config
set config_value = config_value || '{
  "adventure_reward": {"amount": 20, "daily_cap": 60},
  "seasonal_event": {"amount": 20, "daily_cap": 100}
}'::jsonb
where config_key = 'reward_rules';

-- ============================================================
-- 2. Seasonal Events (B9)
-- ============================================================
create table if not exists public.seasonal_events (
    id text primary key,
    slug text not null unique,
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    available_from timestamptz not null,
    available_until timestamptz not null,
    tiers jsonb not null default '[]'::jsonb,
    badge_asset_key text not null default 'stk_ui_event_lantern',
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (available_until > available_from)
);

create index if not exists idx_seasonal_events_window
    on public.seasonal_events(is_active, available_from, available_until);

drop trigger if exists seasonal_events_touch on public.seasonal_events;
create trigger seasonal_events_touch before update on public.seasonal_events
for each row execute function public.touch_updated_at();

create table if not exists public.user_event_progress (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    event_id text not null references public.seasonal_events(id) on delete cascade,
    points integer not null default 0 check (points >= 0),
    claimed_free_tiers integer[] not null default '{}',
    claimed_pro_tiers integer[] not null default '{}',
    updated_at timestamptz not null default now(),
    primary key (user_id, event_id)
);

drop trigger if exists user_event_progress_touch on public.user_event_progress;
create trigger user_event_progress_touch before update on public.user_event_progress
for each row execute function public.touch_updated_at();

insert into public.seasonal_events (
    id, slug, title_i18n, description_i18n, available_from, available_until, tiers, badge_asset_key, is_active
) values (
    'evt_aurora_lantern_s1',
    'aurora-lantern',
    '{"en":"Aurora Lantern Festival","zh":"极光灯笼节","ja":"オーロラランタン祭"}'::jsonb,
    '{"en":"Journal daily during the 14-day festival to earn lantern points and cozy cottage rewards.","zh":"在14天极光节期间写手账攒积分，解锁免费与 Pro 专属小屋好礼。"}'::jsonb,
    now() - interval '3 days',
    now() + interval '11 days',
    '[
      {"tier":1,"points_required":20,"free_reward_fish":15,"pro_reward_fish":25},
      {"tier":2,"points_required":50,"free_reward_fish":20,"free_reward_item_id":"decor_lamp_warm","pro_reward_fish":30},
      {"tier":3,"points_required":90,"free_reward_fish":25,"pro_reward_fish":35,"pro_reward_item_id":"decor_window_arch"},
      {"tier":4,"points_required":140,"free_reward_fish":30,"free_reward_item_id":"decor_plant_fern","pro_reward_fish":45},
      {"tier":5,"points_required":200,"free_reward_fish":40,"pro_reward_fish":60,"pro_reward_item_id":"decor_wallpaper_aurora"},
      {"tier":6,"points_required":280,"free_reward_fish":50,"pro_reward_fish":80}
    ]'::jsonb,
    'stk_ui_event_lantern',
    true
)
on conflict (id) do nothing;

-- ============================================================
-- 3. RPC: claim_event_tier
-- ============================================================
create or replace function public.claim_event_tier(
    p_event_id text,
    p_tier integer,
    p_track text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_event public.seasonal_events%rowtype;
    v_progress public.user_event_progress%rowtype;
    v_tier_obj jsonb;
    v_points_req integer;
    v_fish integer := 0;
    v_item_id text;
    v_is_pro boolean;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_track not in ('free', 'pro') or p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_event from public.seasonal_events
    where id = p_event_id and is_active = true and now() between available_from and available_until;
    if not found then
        raise exception 'EVENT_NOT_ACTIVE';
    end if;

    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if p_track = 'pro' and not v_is_pro then
        raise exception 'PRO_REQUIRED';
    end if;

    select elem into v_tier_obj
    from jsonb_array_elements(v_event.tiers) as elem
    where (elem->>'tier')::integer = p_tier
    limit 1;
    if v_tier_obj is null then
        raise exception 'TIER_NOT_FOUND';
    end if;

    insert into public.user_event_progress (user_id, event_id, points)
    values (v_user_id, p_event_id, 0)
    on conflict (user_id, event_id) do nothing;

    select * into v_progress
    from public.user_event_progress
    where user_id = v_user_id and event_id = p_event_id
    for update;

    v_points_req := coalesce((v_tier_obj->>'points_required')::integer, 0);
    if v_progress.points < v_points_req then
        raise exception 'INSUFFICIENT_EVENT_POINTS';
    end if;

    if p_track = 'free' then
        if p_tier = any(v_progress.claimed_free_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'free_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'free_reward_item_id';
        update public.user_event_progress
        set claimed_free_tiers = array_append(claimed_free_tiers, p_tier)
        where user_id = v_user_id and event_id = p_event_id;
    else
        if p_tier = any(v_progress.claimed_pro_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'pro_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'pro_reward_item_id';
        update public.user_event_progress
        set claimed_pro_tiers = array_append(claimed_pro_tiers, p_tier)
        where user_id = v_user_id and event_id = p_event_id;
    end if;

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, 'seasonal_event', p_idempotency_key, p_event_id || ':' || p_track || ':' || p_tier, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_item_id is not null and v_item_id <> '' then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
        set quantity = least(1, public.user_items.quantity + 1);
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'delta', v_fish,
        'item_id', v_item_id,
        'fish_balance', v_balance
    );
end;
$$;

-- ============================================================
-- 4. RLS & Permissions
-- ============================================================
alter table public.seasonal_events enable row level security;
alter table public.user_event_progress enable row level security;

drop policy if exists seasonal_events_read_active on public.seasonal_events;
create policy seasonal_events_read_active on public.seasonal_events
for select to authenticated using (is_active = true);

drop policy if exists user_event_progress_own on public.user_event_progress;
create policy user_event_progress_own on public.user_event_progress
for select to authenticated using (user_id = auth.uid());

grant select on public.seasonal_events, public.user_event_progress to authenticated;

revoke all on function public.claim_event_tier(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.claim_event_tier(text, integer, text, text) to authenticated;

-- ============================================================
-- MIGRATION: 0005_social.sql
-- ============================================================
-- PeelPage Social (D1: Friends, Daily Greetings, Cottage Visits; D5: Gift Sticker Pack).
-- Strictly NO journal text, photos, or moods are stored or exposed here.
-- D3 (couple/partner) and D4 (public UGC gallery) are intentionally omitted.

-- ============================================================
-- 1. Tables: friendships, daily_greetings, sticker_pack_gifts
-- ============================================================
create table if not exists public.friendships (
    id uuid primary key default gen_random_uuid(),
    user_low uuid not null references public.user_profiles(id) on delete cascade,
    user_high uuid not null references public.user_profiles(id) on delete cascade,
    requester_id uuid not null references public.user_profiles(id) on delete cascade,
    status text not null check (status in ('pending', 'accepted', 'blocked')),
    blocked_by uuid references public.user_profiles(id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (user_low < user_high),
    unique (user_low, user_high)
);

create index if not exists idx_friendships_low on public.friendships(user_low, status);
create index if not exists idx_friendships_high on public.friendships(user_high, status);

drop trigger if exists friendships_touch on public.friendships;
create trigger friendships_touch before update on public.friendships
for each row execute function public.touch_updated_at();

create table if not exists public.daily_greetings (
    id uuid primary key default gen_random_uuid(),
    sender_id uuid not null references public.user_profiles(id) on delete cascade,
    recipient_id uuid not null references public.user_profiles(id) on delete cascade,
    day_key text not null,
    created_at timestamptz not null default now(),
    check (sender_id <> recipient_id),
    unique (sender_id, recipient_id, day_key)
);

create index if not exists idx_daily_greetings_sender_day on public.daily_greetings(sender_id, day_key);
create index if not exists idx_daily_greetings_recipient_day on public.daily_greetings(recipient_id, day_key);

create table if not exists public.sticker_pack_gifts (
    id uuid primary key default gen_random_uuid(),
    sender_id uuid not null references public.user_profiles(id) on delete cascade,
    recipient_id uuid not null references public.user_profiles(id) on delete cascade,
    pack_id uuid not null references public.sticker_packs(id) on delete restrict,
    paid_fish integer not null default 0 check (paid_fish >= 0),
    idempotency_key text unique not null,
    created_at timestamptz not null default now(),
    check (sender_id <> recipient_id)
);

create index if not exists idx_sticker_pack_gifts_recipient on public.sticker_pack_gifts(recipient_id, created_at desc);

-- ============================================================
-- 2. Public penguin subset helper (privacy-safe)
-- ============================================================
create or replace function public.public_penguin_subset(p_state jsonb)
returns jsonb
language sql
immutable
as $$
    select jsonb_build_object(
        'name', coalesce(nullif(p_state->>'name', ''), 'Pip'),
        'outfit', coalesce(case when jsonb_typeof(p_state->'outfit') = 'object' then p_state->'outfit' else '{}'::jsonb end, '{}'::jsonb),
        'mood', coalesce(nullif(p_state->>'mood', ''), 'calm'),
        'affectionXP', coalesce((p_state->>'affectionXP')::int, 0),
        'room', coalesce(case when jsonb_typeof(p_state->'room') = 'object' then p_state->'room' else '{}'::jsonb end, '{}'::jsonb)
    );
$$;

-- ============================================================
-- 3. Social RPCs
-- ============================================================
create or replace function public.friend_request(
    p_display_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(trim(coalesce(p_display_code, '')));
    v_target uuid;
    v_low uuid;
    v_high uuid;
    v_existing public.friendships%rowtype;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if v_code = '' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;

    select id into v_target
    from public.user_profiles
    where upper(display_code) = v_code;

    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if v_target = v_me then
        raise exception 'CANNOT_ADD_SELF';
    end if;

    v_low := least(v_me, v_target);
    v_high := greatest(v_me, v_target);

    select * into v_existing
    from public.friendships
    where user_low = v_low and user_high = v_high
    for update;

    if found then
        if v_existing.status = 'blocked' then
            raise exception 'FRIEND_BLOCKED';
        elsif v_existing.status = 'accepted' then
            return jsonb_build_object('status', 'already_friends', 'friend_id', v_target);
        elsif v_existing.status = 'pending' then
            if v_existing.requester_id = v_target then
                update public.friendships
                set status = 'accepted'
                where id = v_existing.id;
                return jsonb_build_object('status', 'accepted', 'friend_id', v_target);
            end if;
            return jsonb_build_object('status', 'pending', 'friend_id', v_target);
        end if;
    end if;

    insert into public.friendships (user_low, user_high, requester_id, status)
    values (v_low, v_high, v_me, 'pending');

    return jsonb_build_object('status', 'pending', 'friend_id', v_target);
end;
$$;

create or replace function public.friend_respond(
    p_friend_id uuid,
    p_accept boolean
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_low uuid;
    v_high uuid;
    v_existing public.friendships%rowtype;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    select * into v_existing
    from public.friendships
    where user_low = v_low and user_high = v_high
    for update;

    if not found or v_existing.status <> 'pending' then
        raise exception 'REQUEST_NOT_FOUND';
    end if;

    if v_existing.requester_id = v_me then
        raise exception 'CANNOT_RESPOND_OWN_REQUEST';
    end if;

    if coalesce(p_accept, false) then
        update public.friendships
        set status = 'accepted'
        where id = v_existing.id;
        return jsonb_build_object('status', 'accepted', 'friend_id', p_friend_id);
    else
        delete from public.friendships where id = v_existing.id;
        return jsonb_build_object('status', 'declined', 'friend_id', p_friend_id);
    end if;
end;
$$;

create or replace function public.friend_remove(
    p_friend_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_low uuid;
    v_high uuid;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    delete from public.friendships
    where user_low = v_low
      and user_high = v_high
      and (status in ('pending', 'accepted') or blocked_by = v_me);

    return jsonb_build_object('status', 'removed', 'friend_id', p_friend_id);
end;
$$;

create or replace function public.friend_block(
    p_friend_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_low uuid;
    v_high uuid;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    insert into public.friendships (user_low, user_high, requester_id, status, blocked_by)
    values (v_low, v_high, v_me, 'blocked', v_me)
    on conflict (user_low, user_high) do update
    set status = 'blocked',
        blocked_by = v_me;

    return jsonb_build_object('status', 'blocked', 'friend_id', p_friend_id);
end;
$$;

create or replace function public.list_friends()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_day text := to_char(now() at time zone 'utc', 'YYYY-MM-DD');
    v_friends jsonb;
    v_incoming jsonb;
    v_outgoing jsonb;
    v_sent_today integer := 0;
    v_rules jsonb;
    v_cap integer := 15;
    v_amount integer := 5;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    if v_rules ? 'friend_greeting' then
        v_amount := greatest(1, coalesce((v_rules->'friend_greeting'->>'amount')::int, 5));
        v_cap := greatest(0, coalesce((v_rules->'friend_greeting'->>'daily_cap')::int, 15));
    end if;

    select count(*) into v_sent_today
    from public.daily_greetings
    where sender_id = v_me and day_key = v_day;

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', public.public_penguin_subset(p.penguin_state),
        'greeted_today', exists(
            select 1 from public.daily_greetings g
            where g.sender_id = v_me and g.recipient_id = p.id and g.day_key = v_day
        ),
        'received_greeting_today', exists(
            select 1 from public.daily_greetings g
            where g.sender_id = p.id and g.recipient_id = v_me and g.day_key = v_day
        )
    ) order by f.updated_at desc), '[]'::jsonb)
    into v_friends
    from public.friendships f
    join public.user_profiles p
      on p.id = case when f.user_low = v_me then f.user_high else f.user_low end
    where (f.user_low = v_me or f.user_high = v_me)
      and f.status = 'accepted';

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', public.public_penguin_subset(p.penguin_state),
        'created_at', f.created_at
    ) order by f.created_at desc), '[]'::jsonb)
    into v_incoming
    from public.friendships f
    join public.user_profiles p on p.id = f.requester_id
    where (f.user_low = v_me or f.user_high = v_me)
      and f.status = 'pending'
      and f.requester_id <> v_me;

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', public.public_penguin_subset(p.penguin_state),
        'created_at', f.created_at
    ) order by f.created_at desc), '[]'::jsonb)
    into v_outgoing
    from public.friendships f
    join public.user_profiles p
      on p.id = case when f.user_low = v_me then f.user_high else f.user_low end
    where (f.user_low = v_me or f.user_high = v_me)
      and f.status = 'pending'
      and f.requester_id = v_me;

    return jsonb_build_object(
        'friends', v_friends,
        'incoming_requests', v_incoming,
        'outgoing_requests', v_outgoing,
        'greetings_sent_today', v_sent_today,
        'max_greetings_per_day', case when v_amount > 0 then (v_cap / v_amount) else 0 end
    );
end;
$$;

create or replace function public.friend_greet(
    p_friend_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_low uuid;
    v_high uuid;
    v_day text := to_char(now() at time zone 'utc', 'YYYY-MM-DD');
    v_rules jsonb;
    v_amount integer := 5;
    v_cap integer := 15;
    v_earned integer := 0;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    select * into v_profile from public.user_profiles where id = v_me for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    if exists (
        select 1 from public.daily_greetings
        where sender_id = v_me and recipient_id = p_friend_id and day_key = v_day
    ) then
        return jsonb_build_object('status', 'already_greeted', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    if v_rules ? 'friend_greeting' then
        v_amount := greatest(0, coalesce((v_rules->'friend_greeting'->>'amount')::int, 5));
        v_cap := greatest(0, coalesce((v_rules->'friend_greeting'->>'daily_cap')::int, 15));
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_me
      and reason_type = 'friend_greeting'
      and delta > 0
      and created_at >= date_trunc('day', now() at time zone 'utc');

    insert into public.daily_greetings (sender_id, recipient_id, day_key)
    values (v_me, p_friend_id, v_day);

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_me, v_fish, 'friend_greeting', p_idempotency_key, p_friend_id::text || ':' || v_day, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object(
        'status', 'greeted',
        'delta', v_fish,
        'fish_balance', v_balance,
        'day_key', v_day
    );
end;
$$;

create or replace function public.gift_sticker_pack(
    p_friend_display_code text,
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(trim(coalesce(p_friend_display_code, '')));
    v_profile public.user_profiles%rowtype;
    v_recipient public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_low uuid;
    v_high uuid;
    v_is_pro_active boolean;
    v_final_price integer;
    v_new_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if v_code = '' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;

    select * into v_profile from public.user_profiles where id = v_me for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.sticker_pack_gifts where idempotency_key = p_idempotency_key)
       or exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_recipient
    from public.user_profiles
    where upper(display_code) = v_code;

    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if v_recipient.id = v_me then
        raise exception 'CANNOT_GIFT_SELF';
    end if;

    v_low := least(v_me, v_recipient.id);
    v_high := greatest(v_me, v_recipient.id);

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (
        select 1 from public.user_inventory
        where user_id = v_recipient.id and pack_id = p_pack_id
    ) then
        raise exception 'RECIPIENT_ALREADY_OWNS';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_final_price := case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end;

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_me, -v_final_price, 'gift_sticker_pack', p_idempotency_key, p_pack_id::text, 'gift:' || v_recipient.display_code
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_recipient.id, p_pack_id, 'friend_gift', v_final_price)
    on conflict (user_id, pack_id) do nothing;

    insert into public.sticker_pack_gifts (sender_id, recipient_id, pack_id, paid_fish, idempotency_key)
    values (v_me, v_recipient.id, p_pack_id, v_final_price, p_idempotency_key);

    return jsonb_build_object(
        'status', 'gifted',
        'paid_fish', v_final_price,
        'fish_balance', v_new_balance,
        'recipient_display_code', v_recipient.display_code
    );
end;
$$;

-- ============================================================
-- 4. RLS & Permissions
-- ============================================================
alter table public.friendships enable row level security;
alter table public.daily_greetings enable row level security;
alter table public.sticker_pack_gifts enable row level security;

drop policy if exists friendships_select_own on public.friendships;
create policy friendships_select_own on public.friendships
for select to authenticated
using (user_low = auth.uid() or user_high = auth.uid());

drop policy if exists daily_greetings_select_own on public.daily_greetings;
create policy daily_greetings_select_own on public.daily_greetings
for select to authenticated
using (sender_id = auth.uid() or recipient_id = auth.uid());

drop policy if exists sticker_pack_gifts_select_own on public.sticker_pack_gifts;
create policy sticker_pack_gifts_select_own on public.sticker_pack_gifts
for select to authenticated
using (sender_id = auth.uid() or recipient_id = auth.uid());

grant select on public.friendships, public.daily_greetings, public.sticker_pack_gifts to authenticated;

revoke all on function public.public_penguin_subset(jsonb) from public, anon, authenticated;
revoke all on function public.friend_request(text) from public, anon, authenticated;
revoke all on function public.friend_respond(uuid, boolean) from public, anon, authenticated;
revoke all on function public.friend_remove(uuid) from public, anon, authenticated;
revoke all on function public.friend_block(uuid) from public, anon, authenticated;
revoke all on function public.list_friends() from public, anon, authenticated;
revoke all on function public.friend_greet(uuid, text) from public, anon, authenticated;
revoke all on function public.gift_sticker_pack(text, uuid, text) from public, anon, authenticated;

grant execute on function public.friend_request(text) to authenticated;
grant execute on function public.friend_respond(uuid, boolean) to authenticated;
grant execute on function public.friend_remove(uuid) to authenticated;
grant execute on function public.friend_block(uuid) to authenticated;
grant execute on function public.list_friends() to authenticated;
grant execute on function public.friend_greet(uuid, text) to authenticated;
grant execute on function public.gift_sticker_pack(text, uuid, text) to authenticated;

-- ============================================================
-- MIGRATION: 0006_platform.sql
-- ============================================================
-- PeelPage Platform: Privacy-safe analytics events (NO diary content).

create table if not exists public.analytics_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid references public.user_profiles(id) on delete set null,
    event_name text not null check (char_length(event_name) between 1 and 80),
    properties jsonb not null default '{}'::jsonb,
    app_version text not null default '',
    platform text not null default 'ios' check (platform in ('ios', 'admin', 'web')),
    created_at timestamptz not null default now()
);

create index if not exists idx_analytics_events_created_at
    on public.analytics_events(created_at desc);

create index if not exists idx_analytics_events_name_created
    on public.analytics_events(event_name, created_at desc);

alter table public.analytics_events enable row level security;

drop policy if exists analytics_insert_own on public.analytics_events;
create policy analytics_insert_own on public.analytics_events
    for insert to authenticated
    with check (auth.uid() = user_id);

-- Clients cannot read aggregate analytics; only service_role / admin reads analytics_events.

create or replace function public.record_analytics_events(
    p_events jsonb
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item jsonb;
    v_name text;
    v_props jsonb;
    v_inserted integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_events is null or jsonb_typeof(p_events) <> 'array' then
        raise exception 'INVALID_PAYLOAD';
    end if;

    if jsonb_array_length(p_events) > 50 then
        raise exception 'BATCH_TOO_LARGE';
    end if;

    for v_item in select * from jsonb_array_elements(p_events)
    loop
        v_name := coalesce(trim(v_item->>'event_name'), '');
        if char_length(v_name) between 1 and 80 then
            v_props := coalesce(v_item->'properties', '{}'::jsonb);
            if jsonb_typeof(v_props) <> 'object' then
                v_props := '{}'::jsonb;
            end if;
            -- Defense-in-depth: strip any keys that could ever hold diary text or media.
            v_props := v_props - array['text', 'body', 'content', 'title', 'diary', 'journal', 'photo', 'note', 'entry', 'mood_text'];

            insert into public.analytics_events (user_id, event_name, properties, app_version, platform, created_at)
            values (
                v_user_id,
                v_name,
                v_props,
                left(coalesce(v_item->>'app_version', ''), 32),
                case when (v_item->>'platform') in ('ios', 'admin', 'web') then (v_item->>'platform') else 'ios' end,
                coalesce((v_item->>'created_at')::timestamptz, now())
            );
            v_inserted := v_inserted + 1;
        end if;
    end loop;

    return v_inserted;
end;
$$;

revoke all on function public.record_analytics_events(jsonb) from public, anon, authenticated;
grant execute on function public.record_analytics_events(jsonb) to authenticated;

-- ============================================================
-- MIGRATION: 0007_admin.sql
-- ============================================================
-- PeelPage Admin, Creator Attribution, Announcements, Curated Templates, and Quest/Achievement Remote Config.
-- Diary text, photos, and moods NEVER land in this database.
-- Note: seasonal_events is created by 0004_world.sql and analytics_events by 0006_platform.sql.

-- ============================================================
-- 1. E5: Creator fields on sticker_packs
-- ============================================================
alter table public.sticker_packs
    add column if not exists author_name text not null default '',
    add column if not exists author_url text not null default '';

-- ============================================================
-- 2. E4: Announcements & Penguin Letters
-- ============================================================
create table if not exists public.announcements (
    id uuid primary key default gen_random_uuid(),
    kind text not null default 'announcement' check (kind in ('announcement', 'penguin_letter', 'compensation')),
    title_i18n jsonb not null default '{}'::jsonb,
    body_i18n jsonb not null default '{}'::jsonb,
    gift_fish integer not null default 0 check (gift_fish >= 0),
    gift_item_id text references public.shop_items(id) on delete set null,
    min_app_version text,
    starts_at timestamptz not null default now(),
    ends_at timestamptz,
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_announcements_active on public.announcements(is_active, starts_at desc);

drop trigger if exists announcements_touch on public.announcements;
create trigger announcements_touch before update on public.announcements
for each row execute function public.touch_updated_at();

create or replace function public.claim_announcement_gift(
    p_announcement_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_ann public.announcements%rowtype;
    v_balance integer;
    v_key text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_key := 'ann:' || p_announcement_id::text || ':' || v_user_id::text;
    if exists (select 1 from public.fish_ledger where idempotency_key = v_key or idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_ann from public.announcements
    where id = p_announcement_id
      and is_active = true
      and starts_at <= now()
      and (ends_at is null or ends_at > now());
    if not found then
        raise exception 'ANNOUNCEMENT_UNAVAILABLE';
    end if;

    v_balance := v_profile.fish_balance;
    if v_ann.gift_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_ann.gift_fish, 'announcement_gift', v_key, p_announcement_id::text, v_ann.kind
        );
    end if;

    if v_ann.gift_item_id is not null then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_ann.gift_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = public.user_items.quantity + 1;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'gift_fish', v_ann.gift_fish,
        'gift_item_id', v_ann.gift_item_id,
        'fish_balance', v_balance
    );
end;
$$;

-- ============================================================
-- 3. E4: Admin-curated Templates (replaces D4)
-- ============================================================
create table if not exists public.templates (
    id text primary key,
    category text not null default 'daily',
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    preview_asset_key text not null default '',
    prompt_i18n jsonb not null default '{}'::jsonb,
    canvas_json jsonb not null default '{}'::jsonb,
    is_pro_only boolean not null default false,
    is_active boolean not null default true,
    sort_order integer not null default 100,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_templates_active on public.templates(is_active, sort_order);

drop trigger if exists templates_touch on public.templates;
create trigger templates_touch before update on public.templates
for each row execute function public.touch_updated_at();

-- ============================================================
-- 4. Quest & Achievement remote config seeds
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
('quest_definitions', '[
  {"id": "q_write_today", "title_i18n": {"en": "Write today''s page", "zh": "写下今天的一页"}, "description_i18n": {"en": "Save a journal entry or quick check-in", "zh": "保存一篇手账或快速心情打卡"}, "trigger_type": "journal_save", "target_count": 1, "reward_fish": 15, "is_active": true},
  {"id": "q_place_sticker", "title_i18n": {"en": "Peel & place a sticker", "zh": "贴上一枚贴纸"}, "description_i18n": {"en": "Decorate any page with a sticker", "zh": "在手账页上贴一枚贴纸"}, "trigger_type": "sticker_place", "target_count": 1, "reward_fish": 10, "is_active": true},
  {"id": "q_care_penguin", "title_i18n": {"en": "Care for your penguin", "zh": "照顾小企鹅"}, "description_i18n": {"en": "Pet or feed your penguin today", "zh": "今天摸摸或喂食一次小企鹅"}, "trigger_type": "penguin_care", "target_count": 1, "reward_fish": 10, "is_active": true}
]'::jsonb, 'Daily quest definitions'),
('achievement_definitions', '[
  {"id": "ach_entries_10", "title_i18n": {"en": "First Ten Pages", "zh": "最初的十页"}, "description_i18n": {"en": "Write 10 journal entries", "zh": "累计写下 10 篇手账"}, "badge_asset_key": "stk_ach_entries_10", "threshold": 10, "reward_fish": 40, "is_active": true},
  {"id": "ach_entries_50", "title_i18n": {"en": "Cozy Chronicler", "zh": "温暖记录者"}, "description_i18n": {"en": "Write 50 journal entries", "zh": "累计写下 50 篇手账"}, "badge_asset_key": "stk_ach_entries_50", "threshold": 50, "reward_fish": 120, "is_active": true},
  {"id": "ach_moods_5", "title_i18n": {"en": "Mood Explorer", "zh": "情绪收集家"}, "description_i18n": {"en": "Collect 5 distinct mood stickers", "zh": "收集 5 种不同的心情贴纸"}, "badge_asset_key": "stk_ach_moods_5", "threshold": 5, "reward_fish": 30, "is_active": true}
]'::jsonb, 'Milestone achievement definitions')
on conflict (config_key) do nothing;

-- ============================================================
-- 5. RLS & Permissions
-- ============================================================
alter table public.announcements enable row level security;
alter table public.templates enable row level security;

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
for select to authenticated using (is_active = true);

drop policy if exists templates_read on public.templates;
create policy templates_read on public.templates
for select to authenticated using (is_active = true);

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to authenticated using (
    config_key in ('economy_rules', 'paywall_config', 'reward_rules', 'quest_definitions', 'achievement_definitions')
);

grant select on public.announcements, public.templates to authenticated;

revoke all on function public.claim_announcement_gift(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_announcement_gift(uuid, text) to authenticated;

-- ============================================================
-- MIGRATION: 0008_cleanup_and_fixes.sql
-- ============================================================
-- PeelPage 0008: Cleanup legacy Minimalist Mode column & permissions
-- User Decision 2: Remove historical app_mode column and update column-level grants.

alter table if exists public.user_profiles
    drop column if exists app_mode;

alter table if exists public.profiles
    drop column if exists app_mode;

revoke update on public.user_profiles from authenticated;
grant update (locale, last_active_at, apple_sub) on public.user_profiles to authenticated;

-- ============================================================
-- MIGRATION: 0009_production_catalog_and_cleanup.sql
-- ============================================================
-- PeelPage 0009: Production catalog sync, storage bucket, gacha_refund rule, and zero fake active events.

-- 1. Upsert complete 7-language shop_items catalog (penguin food, outfits, progress items, cottage decor & bundles)
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, sale_price_fish, sale_until,
    is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json
) values
(
    'food_dried_fish', 'food',
    '{"en":"Dried Anchovy","ja":"煮干しおやつ","ko":"말린 멸치","de":"Getrocknete Sardelle","fr":"Anchois séché","es":"Anchoa seca","zh":"香酥小鱼干"}'::jsonb,
    '{"en":"A crisp bite-sized snack. +20 hunger, +10 affection.","ja":"カリッと軽いおやつ。おなか+20、なかよし+10。","ko":"바삭한 한입 간식. 배고픔+20, 애정+10.","de":"Ein knuspriger Snack. +20 Hunger, +10 Zuneigung.","fr":"Une petite bouchée croquante. +20 faim, +10 affection.","es":"Un bocadito crujiente. +20 hambre, +10 cariño.","zh":"酥脆一口小零食。饱腹+20，亲密度+10。"}'::jsonb,
    'stk_food_dried_fish', 10, 8, null, null,
    false, true, true, null, 10, '{"hunger_gain":20,"affection_gain":10,"pose":"eating","line_key":"penguin.feed.line.dried_fish"}'
),
(
    'food_cocoa', 'food',
    '{"en":"Warm Cocoa","ja":"ホットココア","ko":"따뜻한 코코아","de":"Warmer Kakao","fr":"Chocolat chaud","es":"Cacao caliente","zh":"热可可"}'::jsonb,
    '{"en":"Steaming mug with a tiny marshmallow. +25 hunger, +18 affection.","ja":"マシュマロ浮かぶ温かいココア。おなか+25、なかよし+18。","ko":"마시멜로가 동동 뜬 코코아. 배고픔+25, 애정+18.","de":"Dampfende Tasse mit Marshmallow. +25 Hunger, +18 Zuneigung.","fr":"Tasse fumante avec guimauve. +25 faim, +18 affection.","es":"Taza humeante con nube dulce. +25 hambre, +18 cariño.","zh":"飘着棉花糖的热可可。饱腹+25，亲密度+18。"}'::jsonb,
    'stk_food_cocoa', 20, 15, null, null,
    false, true, true, null, 20, '{"hunger_gain":25,"affection_gain":18,"pose":"happy","line_key":"penguin.feed.line.cocoa"}'
),
(
    'food_berry_tart', 'food',
    '{"en":"Polar Berry Tart","ja":"極地ベリータルト","ko":"극지 베리 타르트","de":"Polarbeerentarte","fr":"Tartelette aux baies","es":"Tartaleta polar","zh":"极地浆果挞"}'::jsonb,
    '{"en":"Sweet baked tartlet. +35 hunger, +22 affection.","ja":"甘酸っぱい焼きタルト。おなか+35、なかよし+22。","ko":"달콤한 베리 타르트. 배고픔+35, 애정+22.","de":"Süßes Beerentörtchen. +35 Hunger, +22 Zuneigung.","fr":"Douce tartelette dorée. +35 faim, +22 affection.","es":"Dulce tartaleta horneada. +35 hambre, +22 cariño.","zh":"香甜浆果小挞。饱腹+35，亲密度+22。"}'::jsonb,
    'stk_food_berry_tart', 30, 20, null, null,
    false, true, true, null, 30, '{"hunger_gain":35,"affection_gain":22,"pose":"cheer","line_key":"penguin.feed.line.berry_tart"}'
),
(
    'food_salmon', 'food',
    '{"en":"Salmon Sashimi","ja":"サーモンお刺身","ko":"연어 사시미","de":"Lachssashimi","fr":"Sashimi de saumon","es":"Sashimi de salmón","zh":"三文鱼刺身"}'::jsonb,
    '{"en":"A penguin''s favorite feast! +45 hunger, +30 affection.","ja":"ペンギンの大好物！おなか+45、なかよし+30。","ko":"펭귄이 가장 좋아하는 특식! 배고픔+45, 애정+30.","de":"Das Lieblingsfestmahl! +45 Hunger, +30 Zuneigung.","fr":"Son festin préféré ! +45 faim, +30 affection.","es":"¡Su festín favorito! +45 hambre, +30 cariño.","zh":"小企鹅最爱的盛宴！饱腹+45，亲密度+30。"}'::jsonb,
    'stk_food_salmon', 40, 28, null, null,
    false, true, true, null, 40, '{"hunger_gain":45,"affection_gain":30,"pose":"happy","line_key":"penguin.feed.line.salmon"}'
),
(
    'outfit_head_bow', 'outfit',
    '{"en":"Lavender Ribbon Bow","ja":"ラベンダーリボン","ko":"라벤더 리본","de":"Lavendelschleife","fr":"Ruban lavande","es":"Lazo lavanda","zh":"薰衣草蝴蝶结"}'::jsonb,
    '{"en":"Head slot · Soft pastel bow.","ja":"あたま枠・やさしい色のリボン。","ko":"머리 슬롯 · 파스텔 리본.","de":"Kopf-Slot · Pastellschleife.","fr":"Tête · Ruban pastel doux.","es":"Cabeza · Lazo pastel suave.","zh":"头饰 · 温柔薰衣草蝴蝶结。"}'::jsonb,
    'stk_outfit_head_bow', 80, 50, null, null,
    false, true, false, 1, 110, '{"slot":"head"}'
),
(
    'outfit_head_beanie', 'outfit',
    '{"en":"Cozy Knit Beanie","ja":"ぽかぽかニット帽","ko":"포근한 비니","de":"Kuschelige Mütze","fr":"Bonnet tricoté","es":"Gorro tejido","zh":"暖暖针织帽"}'::jsonb,
    '{"en":"Head slot · Hand-knitted winter beanie.","ja":"あたま枠・手編みのニット帽。","ko":"머리 슬롯 · 손뜨개 겨울 비니.","de":"Kopf-Slot · Handgestrickte Mütze.","fr":"Tête · Bonnet tricoté d''hiver.","es":"Cabeza · Gorro de lana cálido.","zh":"头饰 · 手工针织冬日毛线帽。"}'::jsonb,
    'stk_outfit_head_beanie', 140, 95, null, null,
    false, true, false, 1, 120, '{"slot":"head"}'
),
(
    'outfit_neck_sage', 'outfit',
    '{"en":"Sage Knit Scarf","ja":"セージの手編みマフラー","ko":"세이지 손뜨개 목도리","de":"Salbei-Strickschal","fr":"Écharpe tricotée sauge","es":"Bufanda tejida salvia","zh":"鼠尾草针织围巾"}'::jsonb,
    '{"en":"Neck slot · Pip''s signature cozy sage wool scarf.","ja":"くび枠・お気に入りのセージ色ウールマフラー。","ko":"목 슬롯 · 포근한 세이지 울 목도리.","de":"Hals-Slot · Kuscheliger Salbei-Wollschal.","fr":"Cou · Douce écharpe en laine sauge.","es":"Cuello · Suave bufanda de lana salvia.","zh":"颈饰 · 小企鹅最爱的暖呼呼鼠尾草绿毛线围巾。"}'::jsonb,
    'stk_outfit_neck_sage', 0, 0, null, null,
    false, true, false, 1, 125, '{"slot":"neck"}'
),
(
    'outfit_neck_scarf', 'outfit',
    '{"en":"Coral Knit Scarf","ja":"コーラルマフラー","ko":"코랄 목도리","de":"Korallenschal","fr":"Écharpe corail","es":"Bufanda coral","zh":"珊瑚绒围巾"}'::jsonb,
    '{"en":"Neck slot · Warm coral-tinted scarf.","ja":"くび枠・あたたかいマフラー。","ko":"목 슬롯 · 따뜻한 코랄 목도리.","de":"Hals-Slot · Warmer Korallenschal.","fr":"Cou · Écharpe chaude corail.","es":"Cuello · Bufanda cálida coral.","zh":"颈饰 · 暖呼呼珊瑚色围巾。"}'::jsonb,
    'stk_outfit_neck_scarf', 90, 60, null, null,
    false, true, false, 1, 130, '{"slot":"neck"}'
),
(
    'outfit_neck_bell', 'outfit',
    '{"en":"Golden Jingle Bell","ja":"きんの鈴リボン","ko":"황금 방울 목걸이","de":"Goldenes Glöckchen","fr":"Grelot doré","es":"Cascabel dorado","zh":"金色小铃铛"}'::jsonb,
    '{"en":"Neck slot · Rings softly when hopping.","ja":"くび枠・歩くとちりん♪","ko":"목 슬롯 · 걸을 때마다 딸랑거려요.","de":"Hals-Slot · Klingelt leise beim Hüpfen.","fr":"Cou · Tinte doucement en marchant.","es":"Cuello · Suena suave al saltar.","zh":"颈饰 · 蹦跳时会轻轻响。"}'::jsonb,
    'stk_outfit_neck_bell', 120, 80, null, null,
    false, true, false, 1, 140, '{"slot":"neck"}'
),
(
    'outfit_body_sweater', 'outfit',
    '{"en":"Sage Cable Sweater","ja":"セージのセーター","ko":"세이지 니트 스웨터","de":"Salbei-Strickpullover","fr":"Pull torsadé sauge","es":"Suéter tejido salvia","zh":"鼠尾草麻花毛衣"}'::jsonb,
    '{"en":"Body slot · Cozy knitted sweater.","ja":"からだ枠・ゆったりセーター。","ko":"몸통 슬롯 · 포근한 니트 스웨터.","de":"Körper-Slot · Gemütlicher Pullover.","fr":"Corps · Pull en maille douillet.","es":"Cuerpo · Suéter cómodo.","zh":"服饰 · 温柔鼠尾草绿毛衣。"}'::jsonb,
    'stk_outfit_body_sweater', 180, 120, null, null,
    false, true, false, 1, 150, '{"slot":"body"}'
),
(
    'outfit_body_raincoat', 'outfit',
    '{"en":"Butter Raincoat","ja":"バター色のレインコート","ko":"버터빛 우비","de":"Buttergelber Regenmantel","fr":"Imperméable beurre","es":"Chubasquero mantequilla","zh":"奶油黄小雨衣"}'::jsonb,
    '{"en":"Body slot · Ready for snowy or rainy days.","ja":"からだ枠・雨の日も雪の日も安心。","ko":"몸통 슬롯 · 비 오는 날도 끄떡없어요.","de":"Körper-Slot · Bereit für Regen und Schnee.","fr":"Corps · Parfait sous la pluie ou la neige.","es":"Cuerpo · Listo para días de lluvia.","zh":"服饰 · 下雨下雪都不怕。"}'::jsonb,
    'stk_outfit_body_raincoat', 220, 150, null, null,
    false, true, false, 1, 160, '{"slot":"body"}'
),
(
    'outfit_hand_pencil', 'outfit',
    '{"en":"Tiny Sketch Pencil","ja":"ちいさな色鉛筆","ko":"작은 색연필","de":"Kleiner Zeichenstift","fr":"Petit crayon","es":"Lápiz pequeño","zh":"迷你小铅笔"}'::jsonb,
    '{"en":"Hand slot · Loves journaling beside you.","ja":"もちもの枠・いっしょにメモを書くよ。","ko":"손 슬롯 · 옆에서 함께 일기를 적어요.","de":"Hand-Slot · Schreibt gern neben dir.","fr":"Main · Adore écrire à tes côtés.","es":"Mano · Le encanta escribir contigo.","zh":"手持 · 陪你一起记笔记的小铅笔。"}'::jsonb,
    'stk_outfit_hand_pencil', 110, 75, null, null,
    false, true, false, 1, 170, '{"slot":"hand"}'
),
(
    'outfit_hand_lantern', 'outfit',
    '{"en":"Polar Paper Lantern","ja":"極地の紙ランタン","ko":"극지 종이 등불","de":"Polar-Papierlaterne","fr":"Lanterne polaire","es":"Farolillo polar","zh":"极地小灯笼"}'::jsonb,
    '{"en":"Hand slot · Warm glow for late-night pages.","ja":"もちもの枠・夜の手帳をやさしく照らす。","ko":"손 슬롯 · 밤 일기를 은은하게 밝혀요.","de":"Hand-Slot · Warmes Licht für späte Seiten.","fr":"Main · Douce lueur pour écrire la nuit.","es":"Mano · Luz cálida para páginas nocturnas.","zh":"手持 · 照亮深夜手账的暖光灯笼。"}'::jsonb,
    'stk_outfit_hand_lantern', 160, 110, null, null,
    false, true, false, 1, 180, '{"slot":"hand"}'
),
(
    'outfit_aura_star', 'outfit',
    '{"en":"Twinkle Star Aura","ja":"きらきら星オーラ","ko":"반짝 별 아우라","de":"Funkelstern-Aura","fr":"Aura d''étoiles","es":"Aura de estrellas","zh":"闪闪星光环"}'::jsonb,
    '{"en":"Aura slot · Soft golden sparkles.","ja":"オーラ枠・やさしい星のきらめき。","ko":"아우라 슬롯 · 부드러운 금빛 별빛.","de":"Aura-Slot · Sanftes goldenes Funkeln.","fr":"Aura · Douces étincelles dorées.","es":"Aura · Destellos dorados suaves.","zh":"光环 · 柔和金色小星星。"}'::jsonb,
    'stk_outfit_aura_star', 200, 135, null, null,
    false, true, false, 1, 190, '{"slot":"aura"}'
),
(
    'outfit_aura_snow', 'outfit',
    '{"en":"Snowflake Aura","ja":"雪の結晶オーラ","ko":"눈꽃 아우라","de":"Schneeflocken-Aura","fr":"Aura flocons","es":"Aura de nieve","zh":"雪花光环"}'::jsonb,
    '{"en":"Aura slot · Gentle drifting snow.","ja":"オーラ枠・ひらひら舞う雪。","ko":"아우라 슬롯 · 살랑이는 눈꽃.","de":"Aura-Slot · Leise rieselnder Schnee.","fr":"Aura · Flocons légers autour de toi.","es":"Aura · Copos de nieve suaves.","zh":"光环 · 轻柔飘落的雪花。"}'::jsonb,
    'stk_outfit_aura_snow', 240, 160, null, null,
    false, true, false, 1, 200, '{"slot":"aura"}'
),
(
    'item_streak_freeze', 'consumable',
    '{"en":"Ice Streak Freeze","ja":"氷の連続記録フリーズ","ko":"얼음 연속 기록 보호권","de":"Eis-Serienschutz","fr":"Glaçon de série","es":"Hielo protector de racha","zh":"冰块冻结卡"}'::jsonb,
    '{"en":"Automatically protects your writing streak if you miss a day. Hold up to 2.","ja":"書き忘れた日に自動で連続記録を守ります（最大2個）。","ko":"하루 쉬어도 연속 기록을 자동으로 지켜줍니다 (최대 2개).","de":"Schützt deine Serie automatisch an einem verpassten Tag (max. 2).","fr":"Protège automatiquement ta série un jour manqué (max 2).","es":"Protege tu racha automáticamente si faltas un día (máx. 2).","zh":"漏写一天时自动保护你的连胜，最多持有 2 张。"}'::jsonb,
    'stk_item_streak_freeze', 50, 50, null, null,
    false, true, true, 2, 10, '{}'
),
(
    'gacha_antarctic_box', 'gacha',
    '{"en":"Antarctic Mystery Box","ja":"南極ガチャボックス","ko":"남극 가챠 박스","de":"Antarktis-Überraschungsbox","fr":"Boîte mystère antarctique","es":"Caja misteriosa antártica","zh":"南极扭蛋盲盒"}'::jsonb,
    '{"en":"Pull a limited sticker, outfit, or decor. Duplicates refund 15–20 fish.","ja":"限定アイテムをランダムで1つ獲得。重複時は15〜20小魚を返還。","ko":"한정 아이템을 랜덤으로 뽑습니다. 중복 시 15~20 물고기 환급.","de":"Ziehe ein limitiertes Item. Duplikate erstatten 15–20 Fische.","fr":"Tire un objet limité. Les doublons remboursent 15–20 poissons.","es":"Consigue un artículo limitado. Duplicados devuelven 15–20 peces.","zh":"随机抽取限定贴纸、装扮或装饰。重复抽取返还 15–20 小鱼干。"}'::jsonb,
    'stk_item_gacha_box', 60, 60, null, null,
    false, true, true, null, 20, '{}'
),
(
    'pro_monthly_gift_item', 'decor',
    '{"en":"Starlight Monthly Charm","ja":"今月の星あかりチャーム","ko":"이달의 별빛 참","de":"Monatlicher Sternenanhänger","fr":"Breloque étoilée du mois","es":"Amuleto estelar del mes","zh":"月度星光挂饰"}'::jsonb,
    '{"en":"Monthly Pro keepsake for your penguin''s cottage.","ja":"Pro会員向けの月替わり記念アイテム。","ko":"Pro 회원을 위한 이달의 기념 장식.","de":"Monatliches Pro-Andenken für das Iglu.","fr":"Souvenir mensuel Pro pour le cottage.","es":"Recuerdo mensual Pro para la casita.","zh":"Pro 会员每月限定免费领取的小屋纪念挂饰。"}'::jsonb,
    'stk_item_pro_monthly_gift', 0, 0, null, null,
    true, true, true, null, 30, '{}'
),
(
    'item_aurora_snow_charm', 'decor',
    '{"en":"Aurora Snow Charm","ja":"オーロラ雪チャーム","ko":"오로라 눈꽃 참","de":"Polarlicht-Schneeschmuck","fr":"Breloque neige aurore","es":"Amuleto nieve aurora","zh":"极光雪花挂件"}'::jsonb,
    '{"en":"Limited-time seasonal charm for your penguin''s shelf.","ja":"期間限定セールの季節チャーム。","ko":"기간 한정 세일 시즌 장식.","de":"Zeitlich begrenzter Saison-Schmuck im Angebot.","fr":"Décoration saisonnière en promotion limitée.","es":"Adorno de temporada en oferta por tiempo limitado.","zh":"限时小鱼干特惠的季节小屋挂件。"}'::jsonb,
    'stk_decor_slot_aurora_charm', 180, 120, 90, '2026-12-31T23:59:59Z'::timestamptz,
    false, true, false, 1, 40, '{}'
),
(
    'decor_wallpaper_aurora', 'decor',
    '{"en":"Aurora Night Wallpaper","zh":"极光夜色壁纸","ja":"オーロラ壁紙","ko":"오로라 벽지","de":"Polarlicht-Tapete","fr":"Papier peint Aurore","es":"Papel tapiz Aurora"}'::jsonb,
    '{"en":"Soft pastel ribbons drifting across the cottage walls.","zh":"温柔的粉紫极光流动在小屋墙面上。","ja":"やさしいオーロラが揺れる壁紙。","ko":"부드러운 오로라가 감도는 벽지.","de":"Sanfte Polarlichter an der Wand.","fr":"Douces aurores boréales sur les murs.","es":"Suaves auroras en la pared."}'::jsonb,
    'stk_decor_wallpaper_aurora', 240, 160, null, null,
    false, true, false, 1, 301, '{"slot":"wallpaper","theme_tag":"aurora"}'
),
(
    'decor_wallpaper_cozy_wood', 'decor',
    '{"en":"Cozy Cream Paneling","zh":"暖奶油木饰墙","ja":"クリーム木壁","ko":"크림 우드 벽지","de":"Creme-Holzvertäfelung","fr":"Boiserie crème","es":"Panel de madera crema"}'::jsonb,
    '{"en":"Warm cream and sage wainscoting for quiet journaling.","zh":"温暖奶油与鼠尾草绿的木质护墙板。","ja":"あたたかなクリーム色の木壁。","ko":"따뜻한 크림 톤 원목 벽지.","de":"Warme Creme-Holzwand.","fr":"Boiserie chaleureuse crème et sauge.","es":"Panel cálido color crema."}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 180, 120, null, null,
    false, true, false, 1, 302, '{"slot":"wallpaper","theme_tag":"hygge"}'
),
(
    'decor_floor_ice', 'decor',
    '{"en":"Glacier Tile Floor","zh":"冰川浅蓝地板","ja":"氷河タイル床","ko":"빙하 타일 바닥","de":"Gletscherfliesen","fr":"Sol carreaux glacier","es":"Suelo glaciar"}'::jsonb,
    '{"en":"Smooth pale glacier tiles that shimmer gently.","zh":"泛着柔光的浅蓝冰川方砖。","ja":"ほのかに輝く氷河の床。","ko":"은은하게 빛나는 빙하 바닥.","de":"Sanft schimmernde Eisfliesen.","fr":"Carreaux glacier doux.","es":"Baldosas de glaciar suaves."}'::jsonb,
    'stk_decor_floor_ice', 140, 90, null, null,
    false, true, false, 1, 303, '{"slot":"floor","theme_tag":"aurora"}'
),
(
    'decor_floor_oak', 'decor',
    '{"en":"Honey Oak Floor","zh":"蜂蜜橡木地板","ja":"ハニーオーク床","ko":"허니 오크 바닥","de":"Honig-Eichenboden","fr":"Parquet chêne miel","es":"Suelo roble miel"}'::jsonb,
    '{"en":"Toasty oak planks that warm up snowy evenings.","zh":"让雪夜小屋瞬间暖融融的橡木地板。","ja":"ぬくもりのあるオークの床。","ko":"포근한 오크 원목 바닥.","de":"Warmer Eichenholzboden.","fr":"Parquet chaleureux en chêne.","es":"Tarima cálida de roble."}'::jsonb,
    'stk_decor_floor_oak', 160, 110, null, null,
    false, true, false, 1, 304, '{"slot":"floor","theme_tag":"hygge"}'
),
(
    'decor_window_arch', 'decor',
    '{"en":"Arched Sky Window","zh":"拱形观景窗","ja":"アーチ窓","ko":"아치형 창문","de":"Bogenfenster","fr":"Fenêtre cintrée","es":"Ventana en arco"}'::jsonb,
    '{"en":"Frames the live sky, aurora, and snowfall outside.","zh":"把窗外的昼夜天光与雪景框成一幅画。","ja":"空や雪景色を映すアーチ窓。","ko":"바깥 하늘과 눈을 담는 아치형 창.","de":"Zeigt Himmel und Schnee draußen.","fr":"Encadre le ciel et la neige.","es":"Enmarca el cielo y la nieve."}'::jsonb,
    'stk_decor_window_arch', 220, 150, null, null,
    false, true, false, 1, 305, '{"slot":"window","theme_tag":"aurora"}'
),
(
    'decor_window_porthole', 'decor',
    '{"en":"Brass Porthole Window","zh":"黄铜舷窗","ja":"丸い真鍮窓","ko":"황동 둥근 창","de":"Messing-Bullauge","fr":"Hublot en laiton","es":"Ojo de buey"}'::jsonb,
    '{"en":"A cozy explorer porthole overlooking Antarctica.","zh":"像极地探险船一样的圆圆黄铜舷窗。","ja":"南極を望む丸い探検窓。","ko":"남극을 내다보는 둥근 탐험 창.","de":"Gemütliches Entdecker-Bullauge.","fr":"Hublot d''explorateur polaire.","es":"Ventana redonda de explorador."}'::jsonb,
    'stk_decor_window_porthole', 260, 170, null, null,
    false, true, false, 1, 306, '{"slot":"window","theme_tag":"hygge"}'
),
(
    'decor_rug_cream', 'decor',
    '{"en":"Woven Cream Rug","zh":"奶油编织地毯","ja":"クリームラグ","ko":"크림 러그","de":"Gewebter Teppich","fr":"Tapis tissé crème","es":"Alfombra tejida crema"}'::jsonb,
    '{"en":"Soft oval rug right under your penguin''s feet.","zh":"踩上去软绵绵的椭圆编织地毯。","ja":"ふわふわの丸いラグ。","ko":"폭신한 크림색 원형 러그.","de":"Weicher ovaler Teppich.","fr":"Doux tapis ovale.","es":"Suave alfombra ovalada."}'::jsonb,
    'stk_decor_rug_cream', 90, 60, null, null,
    false, true, false, 1, 307, '{"slot":"rug","theme_tag":"hygge"}'
),
(
    'decor_desk_birch', 'decor',
    '{"en":"Birch Writing Desk","zh":"白桦手账书桌","ja":"白樺の机","ko":"자작나무 책상","de":"Birkenschreibtisch","fr":"Bureau en bouleau","es":"Escritorio de abedul"}'::jsonb,
    '{"en":"A tidy little desk for fountain pens and postcards.","zh":"摆满钢笔和明信片的小巧白桦书桌。","ja":"ペンと葉書を置く小さな机。","ko":"만년필과 엽서를 두는 작은 책상.","de":"Kleiner Schreibtisch für Postkarten.","fr":"Petit bureau pour vos cartes postales.","es":"Pequeño escritorio para postales."}'::jsonb,
    'stk_decor_desk_birch', 200, 140, null, null,
    false, true, false, 1, 308, '{"slot":"desk","theme_tag":"hygge"}'
),
(
    'decor_lamp_warm', 'decor',
    '{"en":"Warm Table Lamp","zh":"暖光小台灯","ja":"あたたかいランプ","ko":"따뜻한 탁상 스탠드","de":"Warme Tischlampe","fr":"Lampe de chevet douce","es":"Lámpara cálida"}'::jsonb,
    '{"en":"Casts a gentle honey glow after sunset.","zh":"天黑后自动点亮温柔的琥珀光晕。","ja":"夜にやさしく灯るランプ。","ko":"밤이 되면 은은하게 켜지는 조명.","de":"Leuchtet abends sanft.","fr":"Diffuse une lumière dorée le soir.","es":"Ilumina suavemente al anochecer."}'::jsonb,
    'stk_decor_lamp_warm', 120, 80, null, null,
    false, true, false, 1, 309, '{"slot":"lamp","theme_tag":"aurora"}'
),
(
    'decor_plant_fern', 'decor',
    '{"en":"Potted Frost Fern","zh":"霜叶小蕨盆栽","ja":"シダの鉢植え","ko":"작은 고사리 화분","de":"Topffarn","fr":"Fougère en pot","es":"Helecho en maceta"}'::jsonb,
    '{"en":"A cheerful touch of sage green in the corner.","zh":"给角落增添一抹清新鼠尾草绿。","ja":"お部屋に彩りを添える観葉植物。","ko":"방 구석에 생기를 더하는 화분.","de":"Frisches Grün für die Ecke.","fr":"Une touche de verdure apaisante.","es":"Un toque verde para tu rincón."}'::jsonb,
    'stk_decor_plant_fern', 80, 60, null, null,
    false, true, false, 1, 310, '{"slot":"plant","theme_tag":"hygge"}'
),
(
    'decor_shelf_jar', 'decor',
    '{"en":"Mood Jar Display Shelf","zh":"心情罐陈列架","ja":"ムード瓶の棚","ko":"감정 병 선반","de":"Stimmungsglas-Regal","fr":"Étagère à bocaux","es":"Estante de frascos"}'::jsonb,
    '{"en":"Showcases miniature mood jars and travel keepsakes.","zh":"把迷你心情罐和南极纪念品摆在墙上。","ja":"思い出の瓶を飾る棚。","ko":"감정 병과 기념품을 진열하는 선반.","de":"Präsentiert Erinnerungsgläser.","fr":"Expose vos bocaux d''humeur.","es":"Muestra tus frascos de ánimo."}'::jsonb,
    'stk_decor_shelf_jar', 520, 360, null, null,
    false, true, false, 1, 311, '{"slot":"shelf","theme_tag":"aurora"}'
),
(
    'bundle_aurora_cottage', 'bundle',
    '{"en":"Aurora Cottage Set","zh":"极光小屋主题套装","ja":"オーロラコテージセット","ko":"오로라 오두막 세트","de":"Polarlicht-Hütten-Set","fr":"Pack Chalet Aurore","es":"Set Cabaña Aurora"}'::jsonb,
    '{"en":"Complete set: Aurora Wallpaper, Glacier Floor, Arched Window, Warm Lamp & Shelf.","zh":"整套包含极光壁纸、冰川地板、拱形窗、暖光台灯与陈列架。","ja":"オーロラ壁紙・床・窓・ランプ・棚のフルセット。","ko":"오로라 벽지, 바닥, 창문, 조명, 선반 풀세트.","de":"Komplettset mit Tapete, Boden, Fenster, Lampe & Regal.","fr":"Ensemble complet chalet aurore.","es":"Conjunto completo Cabaña Aurora."}'::jsonb,
    'stk_decor_wallpaper_aurora', 980, 800, null, null,
    false, true, false, 1, 320, '{"item_ids":["decor_wallpaper_aurora","decor_floor_ice","decor_window_arch","decor_lamp_warm","decor_shelf_jar"],"theme_tag":"aurora"}'
),
(
    'bundle_woodland_hygge', 'bundle',
    '{"en":"Hygge Cabin Set","zh":"暖木小屋主题套装","ja":"ヒュッゲキャビンセット","ko":"휘게 오두막 세트","de":"Hygge-Hütten-Set","fr":"Pack Cabane Hygge","es":"Set Cabaña Hygge"}'::jsonb,
    '{"en":"Complete set: Cream Paneling, Honey Oak Floor, Porthole, Cream Rug, Birch Desk & Fern.","zh":"整套包含木饰墙、橡木地板、黄铜舷窗、编织地毯、白桦书桌与小蕨盆栽。","ja":"木壁・オーク床・丸窓・ラグ・机・鉢植えのセット。","ko":"원목 벽지, 오크 바닥, 둥근 창, 러그, 책상, 화분 세트.","de":"Gemütliches Holz-Komplettset.","fr":"Ensemble complet cabane chaleureuse.","es":"Conjunto completo Cabaña Hygge."}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 880, 800, null, null,
    false, true, false, 1, 321, '{"item_ids":["decor_wallpaper_cozy_wood","decor_floor_oak","decor_window_porthole","decor_rug_cream","decor_desk_birch","decor_plant_fern"],"theme_tag":"hygge"}'
)
on conflict (id) do update set
    kind = excluded.kind,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    asset_key = excluded.asset_key,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    sale_price_fish = excluded.sale_price_fish,
    sale_until = excluded.sale_until,
    is_pro_exclusive = excluded.is_pro_exclusive,
    is_available = excluded.is_available,
    stackable = excluded.stackable,
    max_owned = excluded.max_owned,
    sort_order = excluded.sort_order,
    metadata_json = excluded.metadata_json;

-- 2. Ensure reward_rules includes gacha_refund alongside all production reward reasons
update public.app_remote_config
set config_value = coalesce(config_value, '{}'::jsonb) || '{"gacha_refund": {"amount": 15, "daily_cap": 120}}'::jsonb
where config_key = 'reward_rules';

-- 3. Align achievement_definitions badge_asset_key with bundled iOS artwork
insert into public.app_remote_config (config_key, config_value, description) values
('achievement_definitions', '[{"id":"first_page","title_i18n":{"en":"First Page","zh":"第一页手账"},"description_i18n":{"en":"Save your very first journal entry","zh":"写下并保存你的第一篇手账"},"badge_asset_key":"stk_ach_first_page","threshold":1,"reward_fish":20,"is_active":true},{"id":"ten_pages","title_i18n":{"en":"First Ten Pages","zh":"最初的十页"},"description_i18n":{"en":"Write 10 journal entries","zh":"累计写下 10 篇手账"},"badge_asset_key":"stk_ach_ten_pages","threshold":10,"reward_fish":50,"is_active":true},{"id":"fifty_pages","title_i18n":{"en":"Cozy Chronicler","zh":"温暖记录者"},"description_i18n":{"en":"Write 50 journal entries","zh":"累计写下 50 篇手账"},"badge_asset_key":"stk_ach_fifty_pages","threshold":50,"reward_fish":150,"is_active":true},{"id":"hundred_pages","title_i18n":{"en":"Hundred-Page Keeper","zh":"百页珍藏家"},"description_i18n":{"en":"Write 100 journal entries","zh":"累计写下 100 篇手账"},"badge_asset_key":"stk_ach_hundred_pages","threshold":100,"reward_fish":300,"is_active":true},{"id":"five_moods","title_i18n":{"en":"Mood Explorer","zh":"情绪收集家"},"description_i18n":{"en":"Record 5 distinct mood stickers","zh":"记录 5 种不同的心情贴纸"},"badge_asset_key":"stk_ach_five_moods","threshold":5,"reward_fish":30,"is_active":true},{"id":"streak_7","title_i18n":{"en":"7-Day Warm Streak","zh":"连续记录 7 天"},"description_i18n":{"en":"Keep a 7-day journaling streak","zh":"达成 7 天连续手账记录"},"badge_asset_key":"stk_ach_streak_7","threshold":7,"reward_fish":50,"is_active":true},{"id":"streak_30","title_i18n":{"en":"30-Day Polar Companion","zh":"连续记录 30 天"},"description_i18n":{"en":"Keep a 30-day journaling streak","zh":"达成 30 天连续手账记录"},"badge_asset_key":"stk_ach_streak_30","threshold":30,"reward_fish":150,"is_active":true},{"id":"night_owl","title_i18n":{"en":"Quiet Night Owl","zh":"深夜静思者"},"description_i18n":{"en":"Write a late-night page after midnight","zh":"在午夜后写下一篇安静的夜读手账"},"badge_asset_key":"stk_ach_night_owl","threshold":1,"reward_fish":25,"is_active":true},{"id":"collector","title_i18n":{"en":"Cottage Collector","zh":"南极收藏家"},"description_i18n":{"en":"Own 5 sticker packs or cottage items","zh":"拥有 5 件贴纸包或小屋好物"},"badge_asset_key":"stk_ach_collector","threshold":5,"reward_fish":40,"is_active":true}]'::jsonb, 'Milestone achievement definitions')
on conflict (config_key) do update set config_value = excluded.config_value, updated_at = now();

-- 4. Keep sample seasonal event inactive by default until operator explicitly activates it in Admin
update public.seasonal_events set is_active = false where id = 'evt_aurora_lantern_s1';

-- 5. Provision public stickers storage bucket for Admin pack cover uploads
insert into storage.buckets (id, name, public)
values ('stickers', 'stickers', true)
on conflict (id) do update set public = true;

drop policy if exists stickers_public_read on storage.objects;
create policy stickers_public_read on storage.objects
for select to public using (bucket_id = 'stickers');

-- Grant full table & sequence access to service_role for Next.js Admin dashboard
grant usage on schema public to anon, authenticated, service_role;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant all on sequences to service_role;

-- Allow public catalog/config/announcement/template reads for anon as well as authenticated
grant select on
    public.sticker_packs,
    public.sticker_items,
    public.shop_items,
    public.seasonal_events,
    public.announcements,
    public.templates,
    public.app_remote_config
to anon, authenticated;

drop policy if exists packs_read_published on public.sticker_packs;
create policy packs_read_published on public.sticker_packs
for select to anon, authenticated
using (
    status = 'published'
    and (available_from is null or available_from <= now())
    and (available_until is null or available_until >= now())
);

drop policy if exists items_read_published on public.sticker_items;
create policy items_read_published on public.sticker_items
for select to anon, authenticated
using (exists (
    select 1 from public.sticker_packs p
    where p.id = pack_id and p.status = 'published'
));

drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
for select to anon, authenticated
using (is_available = true);

drop policy if exists seasonal_events_read_active on public.seasonal_events;
create policy seasonal_events_read_active on public.seasonal_events
for select to anon, authenticated
using (is_active = true);

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
for select to anon, authenticated
using (is_active = true);

drop policy if exists templates_read on public.templates;
create policy templates_read on public.templates
for select to anon, authenticated
using (is_active = true);

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to anon, authenticated
using (
    config_key in ('economy_rules', 'paywall_config', 'reward_rules', 'quest_definitions', 'achievement_definitions')
);

grant insert on public.analytics_events to authenticated;

-- ============================================================
-- MIGRATION: 0010_audit_fixes_and_sync.sql
-- ============================================================
-- PeelPage 0010: Audit fixes, Gacha keepsake slots & authoritative unlocks,
-- 1:1 Frontend-Backend Quest/Achievement definitions, and Admin Analytics RPC.

-- ============================================================
-- 1. Upsert Gacha collectibles with 7-locale copy & Cottage/Wardrobe slot metadata
-- ============================================================
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, sale_price_fish, sale_until,
    is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json
) values
(
    'gacha_aurora_seal', 'decor',
    '{"en":"Aurora Baby Seal","ja":"オーロラアザラシ","ko":"오로라 아기 물범","de":"Polarlicht-Robbe","fr":"Bébé phoque aurore","es":"Foca aurora","zh":"极光小海豹"}'::jsonb,
    '{"en":"Keepsake · Gacha collectible figurine for your cottage & journal.","ja":"記念品・小屋と手帳で使えるガチャ限定マスコット。","ko":"기념품 · 오두막과 일기장에 꾸밀 수 있는 가챠 한정 피규어.","de":"Andenken · Gacha-Sammelfigur für Iglu und Tagebuch.","fr":"Souvenir · Figurine Gacha pour ta cabane et ton cahier.","es":"Recuerdo · Figurita Gacha para tu cabaña y diario.","zh":"纪念摆件 · 可摆在小屋或贴进手账的扭蛋限定海豹。"}'::jsonb,
    'stk_item_gacha_seal', 0, 0, null, null,
    false, false, false, 1, 901, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_ice_tea', 'food',
    '{"en":"Glacier Iced Tea","ja":"氷河アイスティー","ko":"빙하 아이스티","de":"Gletscher-Eistee","fr":"Thé glacé du glacier","es":"Té helado glaciar","zh":"冰川冰茶"}'::jsonb,
    '{"en":"Refreshing polar tea collectible (+25 hunger) & journal sticker.","ja":"ひんやり極地アイスティー。おなか+25＆シール対応。","ko":"시원한 극지 아이스티 간식 및 다이어리 스티커.","de":"Erfrischender Gletscher-Eistee & Tagebuch-Sticker.","fr":"Thé glacé polaire rafraîchissant et sticker de journal.","es":"Té helado polar refrescante y pegatina de diario.","zh":"清爽冰川冰茶，可投喂企鹅也可作为手账贴纸。"}'::jsonb,
    'stk_item_gacha_tea', 0, 0, null, null,
    false, false, false, 1, 902, '{"hunger_gain":25,"affection_gain":20,"pose":"happy","line_key":"penguin.feed.line.cocoa"}'
),
(
    'gacha_snow_globe', 'decor',
    '{"en":"Antarctic Snow Globe","ja":"南極スノードーム","ko":"남극 스노우볼","de":"Antarktis-Schneekugel","fr":"Boule à neige","es":"Bola de nieve","zh":"南极水晶球"}'::jsonb,
    '{"en":"Keepsake · Tiny snow-swirling globe for your cottage & journal.","ja":"記念品・粉雪が舞う南極スノードーム。","ko":"기념품 · 눈꽃이 흩날리는 남극 스노우볼.","de":"Andenken · Kleine Schneekugel für Iglu und Tagebuch.","fr":"Souvenir · Petite boule à neige pour ta cabane.","es":"Recuerdo · Pequeña bola de nieve para tu cabaña.","zh":"纪念摆件 · 飘着细雪的南极微缩水晶球。"}'::jsonb,
    'stk_item_gacha_globe', 0, 0, null, null,
    false, false, false, 1, 903, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_polaroid_aurora', 'decor',
    '{"en":"Aurora Polaroid Frame","ja":"オーロラチェキ枠","ko":"오로라 폴라로이드","de":"Polarlicht-Rahmen","fr":"Cadre Polaroid aurore","es":"Marco Polaroid aurora","zh":"极光拍立得相框"}'::jsonb,
    '{"en":"Keepsake · Rare aurora snapshot stand for cottage & journal.","ja":"記念品・オーロラを閉じ込めたチェキスタンド。","ko":"기념품 · 오로라 빛을 담은 폴라로이드 액자.","de":"Andenken · Polarlicht-Sofortbildrahmen.","fr":"Souvenir · Cadre photo instantané d''aurore.","es":"Recuerdo · Marco instantáneo de aurora polar.","zh":"纪念摆件 · 定格极光夜色的拍立得纪念相框。"}'::jsonb,
    'stk_item_gacha_frame', 0, 0, null, null,
    false, false, false, 1, 904, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_knit_hat', 'outfit',
    '{"en":"Cozy Knit Beanie","ja":"ぬくぬくニット帽","ko":"포근 니트 모자","de":"Gemütliche Strickmütze","fr":"Bonnet en tricot","es":"Gorro de punto","zh":"暖暖针织帽"}'::jsonb,
    '{"en":"Head slot · Rare gacha hand-knitted winter hat.","ja":"あたま枠・ガチャ限定の手編みニット帽。","ko":"머리 슬롯 · 가챠 한정 손뜨개 겨울 모자.","de":"Kopf-Slot · Seltene handgestrickte Gacha-Mütze.","fr":"Tête · Bonnet tricoté rare du Gacha.","es":"Cabeza · Gorro tejido raro de Gacha.","zh":"头饰 · 扭蛋限定的暖绒针织毛线帽。"}'::jsonb,
    'stk_outfit_head_knit', 0, 0, null, null,
    false, false, false, 1, 905, '{"slot":"head"}'
),
(
    'gacha_star_lantern', 'decor',
    '{"en":"Starlight Lantern","ja":"星あかりランタン","ko":"별빛 랜턴","de":"Sternenlaterne","fr":"Lanterne étoilée","es":"Farol estelar","zh":"星光小灯笼"}'::jsonb,
    '{"en":"Keepsake · Rare glowing lantern for your cottage & journal.","ja":"記念品・星あかりが灯る小さなランタン。","ko":"기념품 · 은은한 별빛이 켜지는 작은 랜턴.","de":"Andenken · Sanft leuchtende Sternenlaterne.","fr":"Souvenir · Lanterne étoilée à douce lueur.","es":"Recuerdo · Pequeño farol de luz estelar.","zh":"纪念摆件 · 点亮柔和星光的极地小提灯。"}'::jsonb,
    'stk_decor_slot_lantern', 0, 0, null, null,
    false, false, false, 1, 906, '{"slot":"keepsake","theme_tag":"aurora"}'
),
(
    'gacha_crown_penguin', 'outfit',
    '{"en":"Starry Penguin Crown","ja":"星空の王冠","ko":"별빛 펭귄 왕관","de":"Sternenkrone","fr":"Couronne étoilée","es":"Corona estelar","zh":"星空企鹅王冠"}'::jsonb,
    '{"en":"Head slot · Epic gacha crown dusted with polar starlight.","ja":"あたま枠・星くずが輝くエピック王冠。","ko":"머리 슬롯 · 별빛이 내려앉은 에픽 왕관.","de":"Kopf-Slot · Epische Krone mit Sternenglanz.","fr":"Tête · Couronne épique poussière d''étoiles.","es":"Cabeza · Corona épica con brillo estelar.","zh":"头饰 · 缀满南极星辉的史诗扭蛋小王冠。"}'::jsonb,
    'stk_item_gacha_crown', 0, 0, null, null,
    false, false, false, 1, 907, '{"slot":"head"}'
),
(
    'gacha_crystal_igloo', 'decor',
    '{"en":"Crystal Igloo Window","ja":"クリスタルイグルー窓","ko":"수정 이글루 창문","de":"Kristall-Iglu-Fenster","fr":"Fenêtre igloo cristal","es":"Ventana iglú cristal","zh":"水晶冰屋窗景"}'::jsonb,
    '{"en":"Window slot · Epic faceted ice window framing polar skies.","ja":"窓枠・氷の結晶が輝くエピック窓。","ko":"창문 슬롯 · 극지 하늘을 비추는 에픽 수정 창문.","de":"Fenster-Slot · Episches Kristallfenster.","fr":"Fenêtre · Hublot en cristal de glace épique.","es":"Ventana · Ventanal épico de cristal glaciar.","zh":"窗户 · 折射极光夜色的史诗水晶冰屋窗。"}'::jsonb,
    'stk_decor_window_crystal', 0, 0, null, null,
    false, false, false, 1, 908, '{"slot":"window","theme_tag":"aurora"}'
)
on conflict (id) do update set
    kind = excluded.kind,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    asset_key = excluded.asset_key,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    is_pro_exclusive = excluded.is_pro_exclusive,
    is_available = excluded.is_available,
    stackable = excluded.stackable,
    max_owned = excluded.max_owned,
    sort_order = excluded.sort_order,
    metadata_json = excluded.metadata_json;

-- Allow clients to read Gacha item definitions in shop_items while purchase_item still enforces is_available = true
drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
for select to anon, authenticated
using (is_available = true or id like 'gacha_%');

-- ============================================================
-- 2. Server-authoritative pull_gacha with companion Cottage/Wardrobe unlocks
-- ============================================================
create or replace function public.pull_gacha(
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_cost integer := 60;
    v_balance integer;
    v_roll integer;
    v_item_id text;
    v_rarity text;
    v_refund integer := 0;
    v_owned integer := 0;
    v_is_dup boolean := false;
    v_bonus_items text[] := array[]::text[];
    v_bonus_id text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    v_balance := public.apply_fish_delta(
        v_user_id, -v_cost, 'gacha_pull', p_idempotency_key, 'gacha_antarctic_box', 'gacha'
    );

    -- Weighted roll across 145 total weight (30+30+30+15+15+15+5+5)
    v_roll := floor(random() * 145)::integer;
    if v_roll < 30 then
        v_item_id := 'gacha_aurora_seal'; v_rarity := 'common';
    elsif v_roll < 60 then
        v_item_id := 'gacha_ice_tea'; v_rarity := 'common';
        v_bonus_items := array['food_cocoa'];
    elsif v_roll < 90 then
        v_item_id := 'gacha_snow_globe'; v_rarity := 'common';
        v_bonus_items := array['item_aurora_snow_charm'];
    elsif v_roll < 105 then
        v_item_id := 'gacha_polaroid_aurora'; v_rarity := 'rare';
    elsif v_roll < 120 then
        v_item_id := 'gacha_knit_hat'; v_rarity := 'rare';
        v_bonus_items := array['outfit_head_beanie'];
    elsif v_roll < 135 then
        v_item_id := 'gacha_star_lantern'; v_rarity := 'rare';
        v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
    elsif v_roll < 140 then
        v_item_id := 'gacha_crown_penguin'; v_rarity := 'epic';
        v_bonus_items := array['outfit_aura_star'];
    else
        v_item_id := 'gacha_crystal_igloo'; v_rarity := 'epic';
        v_bonus_items := array['decor_window_arch'];
    end if;

    select coalesce(quantity, 0) into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id;

    if coalesce(v_owned, 0) > 0 then
        v_is_dup := true;
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', p_idempotency_key || ':refund', v_item_id, 'duplicate'
        );
    else
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(1, public.user_items.quantity);

        foreach v_bonus_id in array v_bonus_items loop
            if exists (select 1 from public.shop_items where id = v_bonus_id) then
                insert into public.user_items (user_id, item_id, quantity)
                values (v_user_id, v_bonus_id, 1)
                on conflict (user_id, item_id) do update
                    set quantity = case
                        when (select stackable from public.shop_items where id = v_bonus_id)
                        then public.user_items.quantity + 1
                        else greatest(1, public.user_items.quantity)
                    end;
            end if;
        end loop;

        if v_item_id = 'gacha_polaroid_aurora' and exists (
            select 1 from public.sticker_packs where id = 'a1000000-0000-4000-8000-000000000006'::uuid
        ) then
            insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
            values (v_user_id, 'a1000000-0000-4000-8000-000000000006'::uuid, 'gacha', 0)
            on conflict (user_id, pack_id) do nothing;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'pulled',
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.pull_gacha(text) from public, anon, authenticated;
grant execute on function public.pull_gacha(text) to authenticated;

-- ============================================================
-- 3. 1:1 Frontend-Backend Quests, Achievements & Reward Rules
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
(
    'reward_rules',
    '{
      "quest": {"amount": 15, "daily_cap": 45},
      "achievement": {"amount": 50, "daily_cap": 500},
      "friend_greeting": {"amount": 5, "daily_cap": 15},
      "adventure_return": {"amount": 20, "daily_cap": 60},
      "seasonal_event": {"amount": 20, "daily_cap": 100},
      "gacha_refund": {"amount": 15, "daily_cap": 120},
      "mood_jar": {"amount": 50, "daily_cap": 50},
      "return_gift": {"amount": 30, "daily_cap": 30}
    }'::jsonb,
    'Generic reward amounts and daily caps by reason'
),
(
    'quest_definitions',
    '[
      {
        "id": "write_journal",
        "title_i18n": {"en": "Write a journal entry today", "ja": "きょう1ページ書く", "ko": "오늘 일기 1편 쓰기", "de": "Heute einen Eintrag schreiben", "fr": "Écrire une page aujourd''hui", "es": "Escribir una entrada hoy", "zh": "今天写 1 篇日记"},
        "description_i18n": {"en": "Save any journal entry or quick mood check-in today.", "ja": "きょうの日記または10秒気分チェックを保存しよう。", "ko": "오늘 일기나 빠른 기분 기록을 저장하세요.", "de": "Speichere heute einen Eintrag oder Stimmungs-Check-in.", "fr": "Enregistre une page ou une humeur rapide aujourd''hui.", "es": "Guarda una entrada o estado rápido hoy.", "zh": "今天保存任意一篇手账或 10 秒快速打卡。"},
        "trigger_type": "write_journal",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "place_sticker",
        "title_i18n": {"en": "Decorate a page with a sticker", "ja": "ページにステッカーを貼る", "ko": "페이지에 스티커 붙이기", "de": "Seite mit Sticker verzieren", "fr": "Ajouter un sticker sur une page", "es": "Decorar con una pegatina", "zh": "在手账页贴 1 张贴纸"},
        "description_i18n": {"en": "Peel and place at least one sticker on today''s page.", "ja": "きょうのページにステッカーを1枚以上貼ろう。", "ko": "오늘 페이지에 스티커를 1장 이상 붙여보세요.", "de": "Klebe mindestens einen Sticker auf die heutige Seite.", "fr": "Ajoute au moins un sticker sur la page du jour.", "es": "Coloca al menos una pegatina en la página de hoy.", "zh": "在今天的手账页上贴至少 1 张贴纸。"},
        "trigger_type": "place_sticker",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "care_penguin",
        "title_i18n": {"en": "Feed or pet your penguin", "ja": "ペンギンにごはん・なでなで", "ko": "펭귄 돌봐주기", "de": "Pinguin füttern oder streicheln", "fr": "Nourrir ou caresser le pingouin", "es": "Alimentar o acariciar al pingüino", "zh": "喂食或摸摸小企鹅"},
        "description_i18n": {"en": "Visit the cottage to pet or feed your penguin today.", "ja": "小屋でペンギンをなでるかおやつをあげよう。", "ko": "오두막에서 펭귄을 쓰다듬거나 간식을 주세요.", "de": "Streichle oder füttere deinen Pinguin heute im Iglu.", "fr": "Caresse ou nourris ton pingouin au chalet aujourd''hui.", "es": "Acaricia o alimenta a tu pingüino hoy en la cabaña.", "zh": "今天去小屋摸摸或投喂一次小企鹅。"},
        "trigger_type": "care_penguin",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "mood_checkin",
        "title_i18n": {"en": "Log today''s mood", "ja": "きょうの気分を記録する", "ko": "오늘의 기분 기록하기", "de": "Heutige Stimmung festhalten", "fr": "Noter ton humeur du jour", "es": "Registrar tu estado de ánimo", "zh": "记录今天的心情"},
        "description_i18n": {"en": "Drop a mood sticker into your jar for today.", "ja": "きょうの気分ステッカーを瓶に入れよう。", "ko": "오늘의 기분 스티커를 유리병에 담아보세요.", "de": "Lege heute einen Stimmungssticker ins Glas.", "fr": "Glisse une humeur du jour dans ton bocal.", "es": "Guarda tu estado de ánimo de hoy en el frasco.", "zh": "记录今天的心情贴纸并投进心情罐。"},
        "trigger_type": "mood_checkin",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "extra_journal",
        "title_i18n": {"en": "Write a second note today", "ja": "きょう2つ目のメモを書く", "ko": "오늘 두 번째 기록 남기기", "de": "Zweite Notiz heute schreiben", "fr": "Écrire une deuxième note", "es": "Escribir una segunda nota", "zh": "今天再写 1 篇记录"},
        "description_i18n": {"en": "Save 2 journal entries on the same day.", "ja": "同じ日に2つの日記を保存しよう。", "ko": "오늘 하루 동안 기록 2개를 저장하세요.", "de": "Speichere heute 2 Einträge.", "fr": "Enregistre 2 notes aujourd''hui.", "es": "Guarda 2 entradas hoy.", "zh": "同一天内保存 2 篇手账记录。"},
        "trigger_type": "extra_journal",
        "target_count": 2,
        "reward_fish": 15,
        "is_active": true
      }
    ]'::jsonb,
    'Daily quest definitions'
),
(
    'achievement_definitions',
    '[
      {
        "id": "first_page",
        "metric": "total_entries",
        "title_i18n": {"en": "First Page", "ja": "はじめの一歩", "ko": "첫 페이지", "de": "Erste Seite", "fr": "Première page", "es": "Primera página", "zh": "第一页"},
        "description_i18n": {"en": "Write your very first journal entry.", "ja": "はじめての日記を書こう。", "ko": "첫 번째 일기를 작성하세요.", "de": "Schreibe deinen ersten Eintrag.", "fr": "Écris ta toute première page.", "es": "Escribe tu primera entrada.", "zh": "写下你的第一篇手账。"},
        "badge_asset_key": "stk_ach_first_page",
        "threshold": 1,
        "reward_fish": 20,
        "is_active": true
      },
      {
        "id": "ten_pages",
        "metric": "total_entries",
        "title_i18n": {"en": "Cozy Habit", "ja": "10ページの思い出", "ko": "10편의 기록", "de": "10 Seiten", "fr": "10 pages", "es": "10 páginas", "zh": "十页日记"},
        "description_i18n": {"en": "Save 10 journal entries.", "ja": "日記を10件保存しよう。", "ko": "일기 10편을 저장하세요.", "de": "Speichere 10 Einträge.", "fr": "Enregistre 10 pages.", "es": "Guarda 10 entradas.", "zh": "累计保存 10 篇手账。"},
        "badge_asset_key": "stk_ach_ten_pages",
        "threshold": 10,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "fifty_pages",
        "metric": "total_entries",
        "title_i18n": {"en": "Paper Keeper", "ja": "50ページの物語", "ko": "50편의 이야기", "de": "50 Seiten", "fr": "50 pages", "es": "50 páginas", "zh": "五十页故事"},
        "description_i18n": {"en": "Save 50 journal entries.", "ja": "日記を50件保存しよう。", "ko": "일기 50편을 저장하세요.", "de": "Speichere 50 Einträge.", "fr": "Enregistre 50 pages.", "es": "Guarda 50 entradas.", "zh": "累计保存 50 篇手账。"},
        "badge_asset_key": "stk_ach_fifty_pages",
        "threshold": 50,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "hundred_pages",
        "metric": "total_entries",
        "title_i18n": {"en": "Penguin Chronicler", "ja": "100ページの旅", "ko": "100편의 여정", "de": "100 Seiten", "fr": "100 pages", "es": "100 páginas", "zh": "百页手账家"},
        "description_i18n": {"en": "Save 100 journal entries.", "ja": "日記を100件保存しよう。", "ko": "일기 100편을 저장하세요.", "de": "Speichere 100 Einträge.", "fr": "Enregistre 100 pages.", "es": "Guarda 100 entradas.", "zh": "累计保存 100 篇手账。"},
        "badge_asset_key": "stk_ach_hundred_pages",
        "threshold": 100,
        "reward_fish": 300,
        "is_active": true
      },
      {
        "id": "five_moods",
        "metric": "unique_moods",
        "title_i18n": {"en": "Mood Collector", "ja": "5つの気分", "ko": "5가지 기분", "de": "5 Stimmungen", "fr": "5 humeurs", "es": "5 emociones", "zh": "五彩心情"},
        "description_i18n": {"en": "Use 5 different mood stickers.", "ja": "5種類の気分ステッカーを使おう。", "ko": "5가지 다른 기분 스티커를 사용하세요.", "de": "Nutze 5 verschiedene Stimmungen.", "fr": "Utilise 5 humeurs différentes.", "es": "Usa 5 estados distintos.", "zh": "收集并使用 5 种不同心情贴纸。"},
        "badge_asset_key": "stk_ach_five_moods",
        "threshold": 5,
        "reward_fish": 30,
        "is_active": true
      },
      {
        "id": "streak_7",
        "metric": "streak_days",
        "title_i18n": {"en": "7-Day Flame", "ja": "7日連続", "ko": "7일 연속", "de": "7-Tage-Serie", "fr": "Série de 7 jours", "es": "Racha de 7 días", "zh": "七日连胜"},
        "description_i18n": {"en": "Keep a 7-day writing streak.", "ja": "7日連続で日記を続けよう。", "ko": "7일 연속 일기를 이어가세요.", "de": "Halte eine 7-Tage-Serie.", "fr": "Tiens une série de 7 jours.", "es": "Mantén 7 días seguidos.", "zh": "达成连续 7 天写作连胜。"},
        "badge_asset_key": "stk_ach_streak_7",
        "threshold": 7,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "streak_30",
        "metric": "streak_days",
        "title_i18n": {"en": "Winter Legend", "ja": "30日連続", "ko": "30일 연속", "de": "30-Tage-Serie", "fr": "Série de 30 jours", "es": "Racha de 30 días", "zh": "三十日传奇"},
        "description_i18n": {"en": "Keep a 30-day writing streak.", "ja": "30日連続で日記を続けよう。", "ko": "30일 연속 일기를 이어가세요.", "de": "Halte eine 30-Tage-Serie.", "fr": "Tiens une série de 30 jours.", "es": "Mantén 30 días seguidos.", "zh": "达成连续 30 天写作连胜。"},
        "badge_asset_key": "stk_ach_streak_30",
        "threshold": 30,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "night_owl",
        "metric": "midnight_entry",
        "title_i18n": {"en": "Night Owl Penguin", "ja": "夜ふかしペンギン", "ko": "올빼미 펭귄", "de": "Nachteule", "fr": "Oiseau de nuit", "es": "Búho nocturno", "zh": "夜猫子企鹅"},
        "description_i18n": {"en": "Write a page after midnight.", "ja": "深夜0時〜5時に日記を書こう。", "ko": "자정 이후에 일기를 작성하세요.", "de": "Schreibe nach Mitternacht.", "fr": "Écris après minuit.", "es": "Escribe después de medianoche.", "zh": "在午夜 0 点至 5 点之间写一次手账。"},
        "badge_asset_key": "stk_ach_night_owl",
        "threshold": 1,
        "reward_fish": 25,
        "is_active": true
      },
      {
        "id": "collector",
        "metric": "owned_collection",
        "title_i18n": {"en": "Cottage Collector", "ja": "コレクター", "ko": "수집가", "de": "Sammler", "fr": "Collectionneur", "es": "Coleccionista", "zh": "小屋收藏家"},
        "description_i18n": {"en": "Own 5 packs or shop items.", "ja": "パックやアイテムを5つ集めよう。", "ko": "팩이나 아이템을 5개 모으세요.", "de": "Besitze 5 Pakete oder Items.", "fr": "Possède 5 packs ou objets.", "es": "Ten 5 paquetes u objetos.", "zh": "拥有 5 件商店物品或贴纸包。"},
        "badge_asset_key": "stk_ach_collector",
        "threshold": 5,
        "reward_fish": 40,
        "is_active": true
      }
    ]'::jsonb,
    'Milestone achievement definitions'
)
on conflict (config_key) do update set
    config_value = excluded.config_value,
    description = excluded.description,
    updated_at = now();

-- Upgrade claim_reward so quest & achievement claims grant exact configured reward_fish
create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_rule jsonb;
    v_defs jsonb;
    v_quest_id text;
    v_custom_fish integer;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_reason is null or length(trim(p_reason)) < 2 or p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    -- Milestone achievements are one-time per (user_id, ref_id)
    if p_reason = 'achievement' and p_ref_id is not null and exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and reason_type = 'achievement' and ref_id = p_ref_id
    ) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->p_reason;
    if v_rule is null then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_amount := coalesce((v_rule->>'amount')::integer, 0);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);

    if p_reason = 'quest' and p_ref_id is not null then
        v_quest_id := case
            when position(':' in p_ref_id) > 0 then split_part(p_ref_id, ':', 2)
            else p_ref_id
        end;
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'quest_definitions';
        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_quest_id
        limit 1;
        if v_custom_fish is not null and v_custom_fish > 0 then
            v_amount := v_custom_fish;
        end if;
    elsif p_reason = 'achievement' and p_ref_id is not null then
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'achievement_definitions';
        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = p_ref_id
        limit 1;
        if v_custom_fish is not null and v_custom_fish > 0 then
            v_amount := v_custom_fish;
        end if;
    end if;

    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = p_reason
      and delta > 0
      and created_at >= date_trunc('day', now() at time zone 'utc');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, p_reason, p_idempotency_key, p_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;

-- ============================================================
-- 4. Admin Analytics Server-Side Aggregation RPC (No Row-Limit Truncation)
-- ============================================================
create or replace function public.service_analytics_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_total_users bigint := 0;
    v_pro_users bigint := 0;
    v_total_fish bigint := 0;
    v_total_pack_purchases bigint := 0;
    v_total_events_7d bigint := 0;
    v_event_counts jsonb := '[]'::jsonb;
    v_ledger_by_reason jsonb := '[]'::jsonb;
    v_pack_sales jsonb := '[]'::jsonb;
begin
    select
        count(*),
        count(*) filter (where is_pro = true and (pro_expires_at is null or pro_expires_at > now())),
        coalesce(sum(fish_balance), 0)
    into v_total_users, v_pro_users, v_total_fish
    from public.user_profiles;

    select count(*)
    into v_total_pack_purchases
    from public.user_inventory;

    select count(*)
    into v_total_events_7d
    from public.analytics_events
    where created_at >= now() - interval '7 days';

    select coalesce(jsonb_agg(jsonb_build_object(
        'event_name', t.event_name,
        'count', t.cnt
    ) order by t.cnt desc), '[]'::jsonb)
    into v_event_counts
    from (
        select event_name, count(*)::bigint as cnt
        from public.analytics_events
        where created_at >= now() - interval '7 days'
        group by event_name
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'reason_type', t.reason_type,
        'total_delta', t.total_delta,
        'tx_count', t.tx_count
    ) order by abs(t.total_delta) desc), '[]'::jsonb)
    into v_ledger_by_reason
    from (
        select
            reason_type,
            coalesce(sum(delta), 0)::bigint as total_delta,
            count(*)::bigint as tx_count
        from public.fish_ledger
        group by reason_type
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'pack_id', t.pack_id::text,
        'count', t.cnt,
        'total_fish', t.total_fish
    ) order by t.cnt desc), '[]'::jsonb)
    into v_pack_sales
    from (
        select
            pack_id,
            count(*)::bigint as cnt,
            coalesce(sum(paid_fish), 0)::bigint as total_fish
        from public.user_inventory
        group by pack_id
    ) t;

    return jsonb_build_object(
        'total_users', v_total_users,
        'pro_users', v_pro_users,
        'total_fish_circulation', v_total_fish,
        'total_pack_purchases', v_total_pack_purchases,
        'total_events_7d', v_total_events_7d,
        'event_counts', v_event_counts,
        'ledger_by_reason', v_ledger_by_reason,
        'pack_sales', v_pack_sales
    );
end;
$$;

revoke all on function public.service_analytics_overview() from public, anon, authenticated;
grant execute on function public.service_analytics_overview() to service_role;

-- ============================================================
-- MIGRATION: 0011_v21_full_audit_fixes.sql
-- ============================================================
-- PeelPage 0011: v2.1.0 Full Audit Fixes
-- Covers:
-- 1. v2.1.0 reward_rules (penguin_energized_bonus, ad_fish_topup, penguin_level_gift, penguin_level_gift_double)
--    + 7-locale quest_definitions (journal_save / sticker_place / penguin_care) & achievement_definitions.
-- 2. Full 6-pack / 26-item sticker catalog idempotent upsert matching shared/seed-catalog.json.
-- 3. StoreKit 2 client Pro sync RPC (sync_client_pro_status) + lifetime/admin_grant protection in
--    service_grant_pro and service_apply_revenuecat.
-- 4. Bundle unpacking in purchase_item, idempotent consume_item (item_consumption_log),
--    idempotent pure-item claim_announcement_gift (announcement_gift_claims),
--    recipient row-locking in gift_sticker_pack, monthly mood_jar dedup in claim_reward.
-- 5. assert_service_role() guard in service_analytics_overview() + time-window RLS on announcements & seasonal_events.

-- ============================================================
-- 1. Remote Config: v2.1.0 Reward Rules + 7-Locale Quests & Achievements
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
(
    'reward_rules',
    '{
      "quest": {"amount": 15, "daily_cap": 45},
      "achievement": {"amount": 50, "daily_cap": 500},
      "friend_greeting": {"amount": 5, "daily_cap": 15},
      "adventure_return": {"amount": 20, "daily_cap": 60},
      "adventure_reward": {"amount": 20, "daily_cap": 60},
      "seasonal_event": {"amount": 20, "daily_cap": 100},
      "gacha_refund": {"amount": 15, "daily_cap": 120},
      "mood_jar": {"amount": 50, "daily_cap": 50},
      "return_gift": {"amount": 30, "daily_cap": 30},
      "penguin_energized_bonus": {"amount": 5, "daily_cap": 15},
      "ad_fish_topup": {"amount": 20, "daily_cap": 60},
      "penguin_level_gift": {"amount": 15, "daily_cap": 300},
      "penguin_level_gift_double": {"amount": 30, "daily_cap": 300}
    }'::jsonb,
    'Generic reward amounts and daily caps by reason'
)
on conflict (config_key) do update set
    config_value = excluded.config_value || coalesce(public.app_remote_config.config_value, '{}'::jsonb) || '{
      "penguin_energized_bonus": {"amount": 5, "daily_cap": 15},
      "ad_fish_topup": {"amount": 20, "daily_cap": 60},
      "penguin_level_gift": {"amount": 15, "daily_cap": 300},
      "penguin_level_gift_double": {"amount": 30, "daily_cap": 300}
    }'::jsonb,
    description = excluded.description,
    updated_at = now();

insert into public.app_remote_config (config_key, config_value, description) values
(
    'quest_definitions',
    '[
      {
        "id": "q_write_today",
        "title_i18n": {
          "en": "Write today''s page",
          "ja": "きょうの1ページを書く",
          "ko": "오늘의 한 페이지 쓰기",
          "de": "Heutige Seite schreiben",
          "fr": "Écrire la page du jour",
          "es": "Escribir la página de hoy",
          "zh": "写下今天的一页"
        },
        "description_i18n": {
          "en": "Save a journal entry or quick check-in",
          "ja": "日記またはクイック気分チェックを保存しよう",
          "ko": "일기 또는 빠른 기분 기록을 저장하세요",
          "de": "Speichere einen Eintrag oder Stimmungs-Check-in",
          "fr": "Enregistre une page ou une humeur rapide",
          "es": "Guarda una entrada o registro rápido de ánimo",
          "zh": "保存一篇手账或快速心情打卡"
        },
        "trigger_type": "journal_save",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "q_place_sticker",
        "title_i18n": {
          "en": "Peel & place a sticker",
          "ja": "ステッカーを1枚貼る",
          "ko": "스티커 한 장 붙이기",
          "de": "Einen Sticker aufkleben",
          "fr": "Coller un autocollant",
          "es": "Colocar una pegatina",
          "zh": "贴上一枚贴纸"
        },
        "description_i18n": {
          "en": "Decorate any page with a sticker",
          "ja": "ページにステッカーを貼って飾ろう",
          "ko": "일기장 페이지에 스티커를 붙여 꾸며보세요",
          "de": "Verziere eine Seite mit einem Sticker",
          "fr": "Décore une page avec un autocollant",
          "es": "Decora cualquier página con una pegatina",
          "zh": "在手账页上贴一枚贴纸"
        },
        "trigger_type": "sticker_place",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "q_care_penguin",
        "title_i18n": {
          "en": "Care for your penguin",
          "ja": "ペンギンのお世話をする",
          "ko": "아기 펭귄 돌보기",
          "de": "Kümmere dich um deinen Pinguin",
          "fr": "Prendre soin du pingouin",
          "es": "Cuidar a tu pingüino",
          "zh": "照顾小企鹅"
        },
        "description_i18n": {
          "en": "Pet or feed your penguin today",
          "ja": "きょうペンギンをなでるかおやつをあげよう",
          "ko": "오늘 펭귄을 쓰다듬거나 간식을 주세요",
          "de": "Streichle oder füttere deinen Pinguin heute",
          "fr": "Caresse ou nourris ton pingouin aujourd''hui",
          "es": "Acaricia o alimenta a tu pingüino hoy",
          "zh": "今天摸摸或喂食一次小企鹅"
        },
        "trigger_type": "penguin_care",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      }
    ]'::jsonb,
    'Daily quest definitions'
),
(
    'achievement_definitions',
    '[
      {
        "id": "first_page",
        "metric": "total_entries",
        "title_i18n": {
          "en": "First Page",
          "ja": "はじめの1ページ",
          "ko": "첫 번째 페이지",
          "de": "Erste Seite",
          "fr": "Première page",
          "es": "Primera página",
          "zh": "第一页手账"
        },
        "description_i18n": {
          "en": "Save your very first journal entry",
          "ja": "はじめての日記を書いて保存する",
          "ko": "첫 번째 일기를 작성하고 저장하세요",
          "de": "Speichere deinen allerersten Tagebucheintrag",
          "fr": "Enregistre ta toute première page de journal",
          "es": "Guarda tu primera entrada de diario",
          "zh": "写下并保存你的第一篇手账"
        },
        "badge_asset_key": "stk_ach_first_page",
        "threshold": 1,
        "reward_fish": 20,
        "is_active": true
      },
      {
        "id": "ten_pages",
        "metric": "total_entries",
        "title_i18n": {
          "en": "First Ten Pages",
          "ja": "最初の10ページ",
          "ko": "처음 열 페이지",
          "de": "Die ersten zehn Seiten",
          "fr": "Dix premières pages",
          "es": "Primeras diez páginas",
          "zh": "最初的十页"
        },
        "description_i18n": {
          "en": "Write 10 journal entries",
          "ja": "日記を累計10件書く",
          "ko": "일기를 누적 10편 작성하세요",
          "de": "Schreibe insgesamt 10 Tagebucheinträge",
          "fr": "Écris 10 pages de journal au total",
          "es": "Escribe 10 entradas de diario",
          "zh": "累计写下 10 篇手账"
        },
        "badge_asset_key": "stk_ach_ten_pages",
        "threshold": 10,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "fifty_pages",
        "metric": "total_entries",
        "title_i18n": {
          "en": "Cozy Chronicler",
          "ja": "ぬくもりの記録者",
          "ko": "따스한 기록가",
          "de": "Gemütlicher Chronist",
          "fr": "Chroniqueur douillet",
          "es": "Cronista acogedor",
          "zh": "温暖记录者"
        },
        "description_i18n": {
          "en": "Write 50 journal entries",
          "ja": "日記を累計50件書く",
          "ko": "일기를 누적 50편 작성하세요",
          "de": "Schreibe insgesamt 50 Tagebucheinträge",
          "fr": "Écris 50 pages de journal au total",
          "es": "Escribe 50 entradas de diario",
          "zh": "累计写下 50 篇手账"
        },
        "badge_asset_key": "stk_ach_fifty_pages",
        "threshold": 50,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "hundred_pages",
        "metric": "total_entries",
        "title_i18n": {
          "en": "Hundred-Page Keeper",
          "ja": "100ページの守り手",
          "ko": "백 페이지 수집가",
          "de": "Hundert-Seiten-Hüter",
          "fr": "Gardien des cent pages",
          "es": "Guardián de cien páginas",
          "zh": "百页珍藏家"
        },
        "description_i18n": {
          "en": "Write 100 journal entries",
          "ja": "日記を累計100件書く",
          "ko": "일기를 누적 100편 작성하세요",
          "de": "Schreibe insgesamt 100 Tagebucheinträge",
          "fr": "Écris 100 pages de journal au total",
          "es": "Escribe 100 entradas de diario",
          "zh": "累计写下 100 篇手账"
        },
        "badge_asset_key": "stk_ach_hundred_pages",
        "threshold": 100,
        "reward_fish": 300,
        "is_active": true
      },
      {
        "id": "five_moods",
        "metric": "unique_moods",
        "title_i18n": {
          "en": "Mood Explorer",
          "ja": "気分の探検家",
          "ko": "감정 수집가",
          "de": "Stimmungsentdecker",
          "fr": "Explorateur d''humeurs",
          "es": "Explorador de emociones",
          "zh": "情绪收集家"
        },
        "description_i18n": {
          "en": "Record 5 distinct mood stickers",
          "ja": "5種類の気分ステッカーを記録する",
          "ko": "서로 다른 5가지 기분 스티커를 기록하세요",
          "de": "Halte 5 verschiedene Stimmungssticker fest",
          "fr": "Enregistre 5 autocollants d''humeur différents",
          "es": "Registra 5 pegatinas de ánimo distintas",
          "zh": "记录 5 种不同的心情贴纸"
        },
        "badge_asset_key": "stk_ach_five_moods",
        "threshold": 5,
        "reward_fish": 30,
        "is_active": true
      },
      {
        "id": "streak_7",
        "metric": "streak_days",
        "title_i18n": {
          "en": "7-Day Warm Streak",
          "ja": "7日連続記録",
          "ko": "7일 연속 기록",
          "de": "7-Tage-Serie",
          "fr": "Série de 7 jours",
          "es": "Racha de 7 días",
          "zh": "连续记录 7 天"
        },
        "description_i18n": {
          "en": "Keep a 7-day journaling streak",
          "ja": "7日間連続で手帳を記録する",
          "ko": "7일 연속으로 일기를 기록하세요",
          "de": "Halte eine 7-tägige Tagebuchserie",
          "fr": "Maintiens une série de 7 jours d''écriture",
          "es": "Mantén una racha de 7 días escribiendo",
          "zh": "达成 7 天连续手账记录"
        },
        "badge_asset_key": "stk_ach_streak_7",
        "threshold": 7,
        "reward_fish": 50,
        "is_active": true
      },
      {
        "id": "streak_30",
        "metric": "streak_days",
        "title_i18n": {
          "en": "30-Day Polar Companion",
          "ja": "30日連続記録",
          "ko": "30일 연속 기록",
          "de": "30-Tage-Polarbegleiter",
          "fr": "Compagnon polaire 30 jours",
          "es": "Racha polar de 30 días",
          "zh": "连续记录 30 天"
        },
        "description_i18n": {
          "en": "Keep a 30-day journaling streak",
          "ja": "30日間連続で手帳を記録する",
          "ko": "30일 연속으로 일기를 기록하세요",
          "de": "Halte eine 30-tägige Tagebuchserie",
          "fr": "Maintiens une série de 30 jours d''écriture",
          "es": "Mantén una racha de 30 días escribiendo",
          "zh": "达成 30 天连续手账记录"
        },
        "badge_asset_key": "stk_ach_streak_30",
        "threshold": 30,
        "reward_fish": 150,
        "is_active": true
      },
      {
        "id": "night_owl",
        "metric": "midnight_entry",
        "title_i18n": {
          "en": "Quiet Night Owl",
          "ja": "深夜の静かな読書家",
          "ko": "고즈넉한 밤올빼미",
          "de": "Stille Nachteule",
          "fr": "Oiseau de nuit paisible",
          "es": "Búho nocturno sereno",
          "zh": "深夜静思者"
        },
        "description_i18n": {
          "en": "Write a late-night page after midnight",
          "ja": "深夜0時過ぎに静かな1ページを書く",
          "ko": "자정 이후 조용한 밤의 일기를 작성하세요",
          "de": "Schreibe nach Mitternacht eine ruhige Seite",
          "fr": "Écris une page paisible après minuit",
          "es": "Escribe una página tranquila después de medianoche",
          "zh": "在午夜后写下一篇安静的夜读手账"
        },
        "badge_asset_key": "stk_ach_night_owl",
        "threshold": 1,
        "reward_fish": 25,
        "is_active": true
      },
      {
        "id": "collector",
        "metric": "owned_collection",
        "title_i18n": {
          "en": "Cottage Collector",
          "ja": "南極コレクター",
          "ko": "남극 수집가",
          "de": "Hütten-Sammler",
          "fr": "Collectionneur du chalet",
          "es": "Coleccionista polar",
          "zh": "南极收藏家"
        },
        "description_i18n": {
          "en": "Own 5 sticker packs or cottage items",
          "ja": "ステッカーパックまたは小屋アイテムを5つ集める",
          "ko": "스티커 팩이나 오두막 아이템을 5개 모으세요",
          "de": "Besitze 5 Stickerpakete oder Hütten-Items",
          "fr": "Possède 5 packs d''autocollants ou objets du chalet",
          "es": "Consigue 5 paquetes de pegatinas u objetos",
          "zh": "拥有 5 件贴纸包或小屋好物"
        },
        "badge_asset_key": "stk_ach_collector",
        "threshold": 5,
        "reward_fish": 40,
        "is_active": true
      }
    ]'::jsonb,
    'Milestone achievement definitions'
)
on conflict (config_key) do update set
    config_value = excluded.config_value,
    description = excluded.description,
    updated_at = now();

-- ============================================================
-- 2. Sync Full 6-Pack / 26-Item Bundled Sticker Catalog
-- ============================================================
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values
('a1000000-0000-4000-8000-000000000001'::uuid, 'mood_basics', 'mood_set', '{"en": "Daily Moods", "ja": "きょうの気分", "ko": "오늘의 기분", "de": "Tageslaune", "fr": "Humeurs du jour", "es": "Ánimos del día", "zh": "今日心情"}'::jsonb, '{"en": "Everyday penguins and peelable paper stickers for your page.", "ja": "気分ジャーとページを彩る、毎日のペンギンとシール。", "ko": "기분 항아리와 일기장을 꾸미는 데일리 펭귄 스티커.", "de": "Alltags-Pinguine und Papiersticker fürs Stimmungsglas.", "fr": "Pingouins du quotidien et autocollants pour vos pages.", "es": "Pingüinos de diario y pegatinas de papel para tu página.", "zh": "投进心情罐、装饰手账页的日常小企鹅与卷边贴纸。"}'::jsonb, 'free', 0, 0, false, 'published', 10),
('a1000000-0000-4000-8000-000000000002'::uuid, 'cozy_winter', 'sticker_pack', '{"en": "Cozy Winter", "ja": "こたつ冬", "ko": "포근한 겨울", "de": "Warmer Winter", "fr": "Hiver douillet", "es": "Invierno cálido", "zh": "暖冬物语"}'::jsonb, '{"en": "Knitted mittens, marshmallow cocoa, snowflakes, and warm scarves.", "ja": "ミトンとマシュマロココア、雪の結晶とマフラー。", "ko": "손뜨개 벙어리장갑, 마시멜로 코코아, 눈꽃과 목도리.", "de": "Fäustlinge, Kakao, Schneeflocken und warme Schals.", "fr": "Moufles tricotées, cacao, flocons et écharpes douces.", "es": "Manoplas, cacao, copos de nieve y bufandas cálidas.", "zh": "毛线连指手套、棉花糖热可可、冰晶雪花与暖围巾企鹅。"}'::jsonb, 'hot', 300, 0, false, 'published', 20),
('a1000000-0000-4000-8000-000000000003'::uuid, 'daily_life', 'sticker_pack', '{"en": "Daily Life", "ja": "日常カフェ", "ko": "일상 카페", "de": "Alltag & Café", "fr": "Quotidien", "es": "Día a día", "zh": "日常咖啡馆"}'::jsonb, '{"en": "Latte art, flaky croissants, pocket notebooks, and reading glasses.", "ja": "ラテアートとクロワッサン、革の手帳と丸メガネ。", "ko": "라떼 아트, 크루아상, 가죽 수첩과 안경.", "de": "Latte Art, Croissant, Notizbuch und Lesebrille.", "fr": "Latte art, croissant doré, carnet cuir et lunettes.", "es": "Café latte, croissant, libreta de cuero y gafas.", "zh": "拉花拿铁、酥脆牛角包、皮质随身本与复古圆框眼镜。"}'::jsonb, 'new', 300, 100, false, 'published', 30),
('a1000000-0000-4000-8000-000000000004'::uuid, 'pro_scarf_club', 'sticker_pack', '{"en": "Scarf Club", "ja": "マフラー部", "ko": "목도리 클럽", "de": "Schalclub", "fr": "Club de l''écharpe", "es": "Club de la bufanda", "zh": "金围巾俱乐部"}'::jsonb, '{"en": "Members-only penguin in a butter-gold knitted scarf.", "ja": "会員だけの、金の編み込みマフラーペンギン。", "ko": "회원만 받는 버터골드 목도리 아기 펭귄.", "de": "Ein Pinguin mit Goldschal, nur für Mitglieder.", "fr": "Un pingouin à l''écharpe dorée, réservé aux membres.", "es": "Un pingüino con bufanda dorada, solo para miembros.", "zh": "会员专属的奶油金星章针织围巾小企鹅。"}'::jsonb, 'pro_gift', 0, 0, true, 'published', 40),
('a1000000-0000-4000-8000-000000000005'::uuid, 'sage_washi', 'washi_tape', '{"en": "Sage Tape", "ja": "セージのテープ", "ko": "세이지 테이프", "de": "Salbeiband", "fr": "Ruban sauge", "es": "Cinta salvia", "zh": "鼠尾草和纸胶带"}'::jsonb, '{"en": "Hand-torn plaid sage and lavender washi strips for photos.", "ja": "写真を留める、手ちぎりの格子柄マスキングテープ。", "ko": "사진과 메모를 붙이는 체크무늬 마스킹 테이프.", "de": "Handgerissene Washistreifen für Fotos und Notizen.", "fr": "Rubans washi quadrillés pour vos photos.", "es": "Tiras de cinta washi para tus fotos.", "zh": "手撕格纹鼠尾草绿与薰衣草紫和纸胶带。"}'::jsonb, null, 120, 0, false, 'published', 50),
('a1000000-0000-4000-8000-000000000006'::uuid, 'cream_frames', 'polaroid_frame', '{"en": "Cream Frames", "ja": "クリームのフレーム", "ko": "크림 프레임", "de": "Rahmrahmen", "fr": "Cadres crème", "es": "Marcos crema", "zh": "奶油拍立得相框"}'::jsonb, '{"en": "Taped cream polaroid frames for treasured snapshots.", "ja": "大切な写真をページに留める、テープ付きフレーム。", "ko": "소중한 사진을 페이지에 붙이는 테이프 폴라로이드 프레임.", "de": "Abgeklebte Polaroid-Rahmen für Fotos auf der Seite.", "fr": "Cadres polaroid scotchés pour vos souvenirs.", "es": "Marcos polaroid con cinta para tus recuerdos.", "zh": "把珍藏照片贴在手账页上的奶油胶带拍立得相框。"}'::jsonb, null, 120, 40, false, 'published', 60)
on conflict (id) do update set
    slug = excluded.slug,
    category = excluded.category,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    badge_tag = excluded.badge_tag,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    is_pro_exclusive = excluded.is_pro_exclusive,
    status = excluded.status,
    sort_order = excluded.sort_order;

insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values
('a2000000-0000-4000-8000-000000000001'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_calm', true, 0),
('a2000000-0000-4000-8000-000000000002'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_happy', true, 1),
('a2000000-0000-4000-8000-000000000003'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_sleepy', true, 2),
('a2000000-0000-4000-8000-000000000004'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_writing', true, 3),
('a2000000-0000-4000-8000-000000000005'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_fish', true, 4),
('a2000000-0000-4000-8000-000000000006'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_rainy', true, 5),
('a2000000-0000-4000-8000-000000000017'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_deco_gold_star', false, 6),
('a2000000-0000-4000-8000-000000000018'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_deco_coral_heart', false, 7),
('a2000000-0000-4000-8000-000000000007'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cozy', true, 0),
('a2000000-0000-4000-8000-000000000008'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cocoa', true, 1),
('a2000000-0000-4000-8000-000000000009'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_shy', true, 2),
('a2000000-0000-4000-8000-000000000010'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_star', true, 3),
('a2000000-0000-4000-8000-000000000019'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_cocoa_mug', false, 4),
('a2000000-0000-4000-8000-000000000020'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_mittens', false, 5),
('a2000000-0000-4000-8000-000000000021'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_snowflake', false, 6),
('a2000000-0000-4000-8000-000000000011'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_coffee', true, 0),
('a2000000-0000-4000-8000-000000000012'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_cheer', true, 1),
('a2000000-0000-4000-8000-000000000022'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_latte', false, 2),
('a2000000-0000-4000-8000-000000000023'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_croissant', false, 3),
('a2000000-0000-4000-8000-000000000024'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_notebook', false, 4),
('a2000000-0000-4000-8000-000000000025'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_glasses', false, 5),
('a2000000-0000-4000-8000-000000000026'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_deco_compass', false, 6),
('a2000000-0000-4000-8000-000000000013'::uuid, 'a1000000-0000-4000-8000-000000000004'::uuid, 'stk_pro_scarf', true, 0),
('a2000000-0000-4000-8000-000000000014'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_sage_grid', false, 0),
('a2000000-0000-4000-8000-000000000015'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_lavender', false, 1),
('a2000000-0000-4000-8000-000000000016'::uuid, 'a1000000-0000-4000-8000-000000000006'::uuid, 'frame_cream_tape', false, 0)
on conflict (item_key) do update set
    pack_id = excluded.pack_id,
    is_mood_eligible = excluded.is_mood_eligible,
    sort_order = excluded.sort_order;

-- ============================================================
-- 3. StoreKit 2 Pro Sync & Lifetime Membership Protection
-- ============================================================
create or replace function public.sync_client_pro_status(
    p_is_pro boolean,
    p_is_lifetime boolean default false,
    p_expires_at timestamptz default null,
    p_product_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_has_active_admin_grant boolean;
    v_next_expires timestamptz;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_lifetime_now := coalesce(v_profile.pro_source, '') = 'lifetime'
        or (v_profile.is_pro = true and v_profile.pro_expires_at is null);
    v_has_active_admin_grant := coalesce(v_profile.pro_source, '') = 'admin_grant'
        and v_profile.is_pro = true
        and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_is_lifetime_now then
        if v_profile.pro_source is distinct from 'lifetime' or v_profile.is_pro = false then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = v_user_id
            returning * into v_profile;
        end if;
        return jsonb_build_object(
            'status', 'protected_lifetime',
            'is_pro', true,
            'pro_source', 'lifetime',
            'pro_expires_at', null
        );
    end if;

    if coalesce(p_is_pro, false) = true then
        if coalesce(p_is_lifetime, false) = true or coalesce(p_product_id, '') = 'peelpage.pro.lifetime' then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = v_user_id
            returning * into v_profile;
        else
            if v_has_active_admin_grant and v_profile.pro_expires_at is not null and p_expires_at is not null then
                v_next_expires := greatest(v_profile.pro_expires_at, p_expires_at);
            else
                v_next_expires := coalesce(p_expires_at, v_profile.pro_expires_at, now() + interval '31 days');
            end if;
            update public.user_profiles
            set is_pro = true,
                pro_source = 'subscription',
                pro_expires_at = v_next_expires
            where id = v_user_id
            returning * into v_profile;
        end if;
    else
        if not v_has_active_admin_grant then
            update public.user_profiles
            set is_pro = false,
                pro_source = 'none'
            where id = v_user_id
            returning * into v_profile;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'synced',
        'is_pro', v_profile.is_pro,
        'pro_source', v_profile.pro_source,
        'pro_expires_at', v_profile.pro_expires_at
    );
end;
$$;

revoke all on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) from public, anon, authenticated;
grant execute on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) to authenticated;

create or replace function public.service_grant_pro(
    p_user_id uuid,
    p_days integer,
    p_note text,
    p_admin_email text
) returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
declare
    v_profile public.user_profiles%rowtype;
    v_expires timestamptz;
begin
    perform public.assert_service_role();
    if p_note is null or length(trim(p_note)) < 2 then
        raise exception 'REASON_REQUIRED';
    end if;
    if p_days is null or p_days < 1 or p_days > 366 then
        raise exception 'BAD_DAYS';
    end if;

    select * into v_profile from public.user_profiles where id = p_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if coalesce(v_profile.pro_source, '') = 'lifetime'
       or (v_profile.is_pro = true and v_profile.pro_expires_at is null) then
        update public.user_profiles
        set is_pro = true,
            pro_source = 'lifetime',
            pro_expires_at = null
        where id = p_user_id;

        insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
        values (
            p_admin_email,
            p_user_id,
            'grant_pro_temp',
            jsonb_build_object('days', p_days, 'note', p_note, 'expires', null, 'protected_lifetime', true)
        );
        return null;
    end if;

    update public.user_profiles
    set is_pro = true,
        pro_source = 'admin_grant',
        pro_expires_at = greatest(coalesce(pro_expires_at, now()), now()) + make_interval(days => p_days)
    where id = p_user_id
    returning pro_expires_at into v_expires;

    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (p_admin_email, p_user_id, 'grant_pro_temp', jsonb_build_object('days', p_days, 'note', p_note, 'expires', v_expires));
    return v_expires;
end;
$$;

revoke all on function public.service_grant_pro(uuid, integer, text, text) from public, anon, authenticated;
grant execute on function public.service_grant_pro(uuid, integer, text, text) to service_role;

create or replace function public.service_apply_revenuecat(
    p_app_user_id text,
    p_event_type text,
    p_expires_at timestamptz,
    p_product_id text
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_profile public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_incoming_lifetime boolean;
begin
    perform public.assert_service_role();
    select * into v_profile
    from public.user_profiles
    where revenuecat_app_user_id = p_app_user_id
    for update;

    if not found then
        return;
    end if;

    v_is_lifetime_now := coalesce(v_profile.pro_source, '') = 'lifetime'
        or (v_profile.is_pro = true and v_profile.pro_expires_at is null);
    if v_is_lifetime_now then
        return;
    end if;

    v_incoming_lifetime := p_expires_at is null or coalesce(p_product_id, '') = 'peelpage.pro.lifetime';

    if p_event_type in ('INITIAL_PURCHASE', 'RENEWAL', 'UNCANCELLATION', 'NON_RENEWING_PURCHASE', 'PRODUCT_CHANGE') then
        update public.user_profiles
        set is_pro = true,
            pro_source = case when v_incoming_lifetime then 'lifetime' else 'subscription' end,
            pro_expires_at = case when v_incoming_lifetime then null else p_expires_at end
        where id = v_profile.id;
    elsif p_event_type = 'EXPIRATION' then
        if coalesce(v_profile.pro_source, '') = 'admin_grant'
           and v_profile.is_pro = true
           and v_profile.pro_expires_at is not null
           and v_profile.pro_expires_at > now() then
            return;
        end if;
        update public.user_profiles
        set is_pro = false,
            pro_source = 'none',
            pro_expires_at = p_expires_at
        where id = v_profile.id;
    end if;
end;
$$;

revoke all on function public.service_apply_revenuecat(text, text, timestamptz, text) from public, anon, authenticated;
grant execute on function public.service_apply_revenuecat(text, text, timestamptz, text) to service_role;

-- ============================================================
-- 4. Bundle Unpacking in purchase_item + Idempotent consume_item
-- ============================================================
create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
    v_meta jsonb;
    v_child_id text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = p_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item from public.shop_items
    where id = p_item_id and is_available = true;
    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = p_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        if v_item.kind = 'bundle' then
            begin
                v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
            exception when others then
                v_meta := '{}'::jsonb;
            end;
            if jsonb_typeof(v_meta->'item_ids') = 'array' then
                for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                    if exists (select 1 from public.shop_items where id = v_child_id) then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end loop;
            end if;
        end if;
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', p_idempotency_key, p_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, p_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    if v_item.kind = 'bundle' then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                if exists (select 1 from public.shop_items where id = v_child_id) then
                    insert into public.user_items (user_id, item_id, quantity)
                    values (v_user_id, v_child_id, 1)
                    on conflict (user_id, item_id) do update
                        set quantity = greatest(1, public.user_items.quantity);
                end if;
            end loop;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
grant execute on function public.purchase_item(text, integer, text) to authenticated;

create table if not exists public.item_consumption_log (
    idempotency_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    item_id text not null,
    quantity integer not null check (quantity >= 1),
    remaining_quantity integer not null check (remaining_quantity >= 0),
    ref_id text,
    created_at timestamptz not null default now()
);

create index if not exists idx_item_consumption_log_user
    on public.item_consumption_log(user_id, created_at desc);

alter table public.item_consumption_log enable row level security;

drop policy if exists item_consumption_log_select_own on public.item_consumption_log;
create policy item_consumption_log_select_own on public.item_consumption_log
    for select to authenticated using (user_id = auth.uid());

grant select on public.item_consumption_log to authenticated;

create or replace function public.consume_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text,
    p_ref_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_existing public.item_consumption_log%rowtype;
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_quantity is null or p_quantity < 1 then
        raise exception 'INVALID_QUANTITY';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    perform 1 from public.user_profiles where id = v_user_id for update;

    select * into v_existing
    from public.item_consumption_log
    where idempotency_key = p_idempotency_key;

    if found then
        if v_existing.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, v_existing.remaining_quantity) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = p_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'item_id', p_item_id,
            'quantity', coalesce(v_remaining, v_existing.remaining_quantity)
        );
    end if;

    update public.user_items
    set quantity = quantity - p_quantity
    where user_id = v_user_id
      and item_id = p_item_id
      and quantity >= p_quantity
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.item_consumption_log (idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id)
    values (p_idempotency_key, v_user_id, p_item_id, p_quantity, v_remaining, p_ref_id);

    return jsonb_build_object(
        'status', 'consumed',
        'item_id', p_item_id,
        'quantity', v_remaining
    );
end;
$$;

revoke all on function public.consume_item(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.consume_item(text, integer, text, text) to authenticated;

-- ============================================================
-- 5. Idempotent Announcements, Locked Gifting & Monthly Mood Jar Dedup
-- ============================================================
create table if not exists public.announcement_gift_claims (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    announcement_id uuid not null references public.announcements(id) on delete cascade,
    idempotency_key text not null,
    claimed_at timestamptz not null default now(),
    primary key (user_id, announcement_id)
);

alter table public.announcement_gift_claims enable row level security;

drop policy if exists announcement_gift_claims_select_own on public.announcement_gift_claims;
create policy announcement_gift_claims_select_own on public.announcement_gift_claims
    for select to authenticated using (user_id = auth.uid());

grant select on public.announcement_gift_claims to authenticated;

create or replace function public.claim_announcement_gift(
    p_announcement_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_ann public.announcements%rowtype;
    v_balance integer;
    v_key text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_key := 'ann:' || p_announcement_id::text || ':' || v_user_id::text;
    if exists (
        select 1 from public.announcement_gift_claims
        where (user_id = v_user_id and announcement_id = p_announcement_id)
           or idempotency_key = p_idempotency_key
    ) or exists (
        select 1 from public.fish_ledger
        where idempotency_key = v_key or idempotency_key = p_idempotency_key
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_ann from public.announcements
    where id = p_announcement_id
      and is_active = true
      and starts_at <= now()
      and (ends_at is null or ends_at > now());
    if not found then
        raise exception 'ANNOUNCEMENT_UNAVAILABLE';
    end if;

    insert into public.announcement_gift_claims (user_id, announcement_id, idempotency_key)
    values (v_user_id, p_announcement_id, p_idempotency_key);

    v_balance := v_profile.fish_balance;
    if v_ann.gift_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_ann.gift_fish, 'announcement_gift', v_key, p_announcement_id::text, v_ann.kind
        );
    end if;

    if v_ann.gift_item_id is not null then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_ann.gift_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = case
                when coalesce((select stackable from public.shop_items where id = v_ann.gift_item_id), true)
                then public.user_items.quantity + 1
                else greatest(1, public.user_items.quantity)
            end;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'gift_fish', v_ann.gift_fish,
        'gift_item_id', v_ann.gift_item_id,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_announcement_gift(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_announcement_gift(uuid, text) to authenticated;

create or replace function public.gift_sticker_pack(
    p_friend_display_code text,
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(trim(coalesce(p_friend_display_code, '')));
    v_recipient_id uuid;
    v_profile public.user_profiles%rowtype;
    v_recipient public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_low uuid;
    v_high uuid;
    v_is_pro_active boolean;
    v_final_price integer;
    v_new_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if v_code = '' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;

    select id into v_recipient_id
    from public.user_profiles
    where upper(display_code) = v_code;

    if v_recipient_id is null then
        raise exception 'FRIEND_NOT_FOUND';
    end if;
    if v_recipient_id = v_me then
        raise exception 'CANNOT_GIFT_SELF';
    end if;

    v_low := least(v_me, v_recipient_id);
    v_high := greatest(v_me, v_recipient_id);

    -- Lock both sender and recipient rows in deterministic UUID order to prevent deadlocks
    -- and serialize concurrent gifts targeting the same recipient.
    perform 1 from public.user_profiles where id in (v_low, v_high) order by id for update;

    select * into v_profile from public.user_profiles where id = v_me;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_recipient from public.user_profiles where id = v_recipient_id;
    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if exists (select 1 from public.sticker_pack_gifts where idempotency_key = p_idempotency_key)
       or exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (
        select 1 from public.user_inventory
        where user_id = v_recipient.id and pack_id = p_pack_id
    ) then
        raise exception 'RECIPIENT_ALREADY_OWNS';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_final_price := case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_recipient.id, p_pack_id, 'friend_gift', v_final_price);

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_me, -v_final_price, 'gift_sticker_pack', p_idempotency_key, p_pack_id::text, 'gift:' || v_recipient.display_code
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.sticker_pack_gifts (sender_id, recipient_id, pack_id, paid_fish, idempotency_key)
    values (v_me, v_recipient.id, p_pack_id, v_final_price, p_idempotency_key);

    return jsonb_build_object(
        'status', 'gifted',
        'paid_fish', v_final_price,
        'fish_balance', v_new_balance,
        'recipient_display_code', v_recipient.display_code
    );
end;
$$;

revoke all on function public.gift_sticker_pack(text, uuid, text) from public, anon, authenticated;
grant execute on function public.gift_sticker_pack(text, uuid, text) to authenticated;

create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_rule jsonb;
    v_defs jsonb;
    v_quest_id text;
    v_custom_fish integer;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_reason is null or length(trim(p_reason)) < 2 or p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    -- Milestone achievements and monthly mood_jar bonuses are one-time per (user_id, reason_type, ref_id)
    if p_reason in ('achievement', 'mood_jar') and p_ref_id is not null and length(trim(p_ref_id)) > 0 and exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and reason_type = p_reason and ref_id = p_ref_id
    ) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->p_reason;
    if v_rule is null then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_amount := coalesce((v_rule->>'amount')::integer, 0);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);

    if p_reason = 'quest' and p_ref_id is not null then
        v_quest_id := case
            when position(':' in p_ref_id) > 0 then split_part(p_ref_id, ':', 2)
            else p_ref_id
        end;
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'quest_definitions';
        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_quest_id
        limit 1;
        if v_custom_fish is not null and v_custom_fish > 0 then
            v_amount := v_custom_fish;
        end if;
    elsif p_reason = 'achievement' and p_ref_id is not null then
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'achievement_definitions';
        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = p_ref_id
        limit 1;
        if v_custom_fish is not null and v_custom_fish > 0 then
            v_amount := v_custom_fish;
        end if;
    end if;

    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = p_reason
      and delta > 0
      and created_at >= date_trunc('day', now() at time zone 'utc');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, p_reason, p_idempotency_key, p_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;

-- ============================================================
-- 6. Admin Analytics Service Role Guard & Time-Window RLS Hardening
-- ============================================================
create or replace function public.service_analytics_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_total_users bigint := 0;
    v_pro_users bigint := 0;
    v_total_fish bigint := 0;
    v_total_pack_purchases bigint := 0;
    v_total_item_purchases bigint := 0;
    v_total_gacha_pulls bigint := 0;
    v_total_events_7d bigint := 0;
    v_event_counts jsonb := '[]'::jsonb;
    v_ledger_by_reason jsonb := '[]'::jsonb;
    v_pack_sales jsonb := '[]'::jsonb;
    v_item_sales jsonb := '[]'::jsonb;
begin
    perform public.assert_service_role();

    select
        count(*),
        count(*) filter (where is_pro = true and (pro_expires_at is null or pro_expires_at > now())),
        coalesce(sum(fish_balance), 0)
    into v_total_users, v_pro_users, v_total_fish
    from public.user_profiles;

    select count(*)
    into v_total_pack_purchases
    from public.user_inventory;

    select count(*)
    into v_total_item_purchases
    from public.fish_ledger
    where reason_type = 'item_purchase';

    select count(*)
    into v_total_gacha_pulls
    from public.fish_ledger
    where reason_type = 'gacha_pull';

    select count(*)
    into v_total_events_7d
    from public.analytics_events
    where created_at >= now() - interval '7 days';

    select coalesce(jsonb_agg(jsonb_build_object(
        'event_name', t.event_name,
        'count', t.cnt
    ) order by t.cnt desc), '[]'::jsonb)
    into v_event_counts
    from (
        select event_name, count(*)::bigint as cnt
        from public.analytics_events
        where created_at >= now() - interval '7 days'
        group by event_name
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'reason_type', t.reason_type,
        'total_delta', t.total_delta,
        'tx_count', t.tx_count
    ) order by abs(t.total_delta) desc), '[]'::jsonb)
    into v_ledger_by_reason
    from (
        select
            reason_type,
            coalesce(sum(delta), 0)::bigint as total_delta,
            count(*)::bigint as tx_count
        from public.fish_ledger
        group by reason_type
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'pack_id', t.pack_id::text,
        'count', t.cnt,
        'total_fish', t.total_fish
    ) order by t.cnt desc), '[]'::jsonb)
    into v_pack_sales
    from (
        select
            pack_id,
            count(*)::bigint as cnt,
            coalesce(sum(paid_fish), 0)::bigint as total_fish
        from public.user_inventory
        group by pack_id
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'item_id', t.item_id,
        'count', t.cnt,
        'total_fish', t.total_fish
    ) order by t.cnt desc), '[]'::jsonb)
    into v_item_sales
    from (
        select
            coalesce(ref_id, 'unknown') as item_id,
            count(*)::bigint as cnt,
            coalesce(sum(abs(delta)), 0)::bigint as total_fish
        from public.fish_ledger
        where reason_type = 'item_purchase'
        group by coalesce(ref_id, 'unknown')
    ) t;

    return jsonb_build_object(
        'total_users', v_total_users,
        'pro_users', v_pro_users,
        'total_fish_circulation', v_total_fish,
        'total_pack_purchases', v_total_pack_purchases,
        'total_item_purchases', v_total_item_purchases,
        'total_gacha_pulls', v_total_gacha_pulls,
        'total_events_7d', v_total_events_7d,
        'event_counts', v_event_counts,
        'ledger_by_reason', v_ledger_by_reason,
        'pack_sales', v_pack_sales,
        'item_sales', v_item_sales
    );
end;
$$;

revoke all on function public.service_analytics_overview() from public, anon, authenticated;
grant execute on function public.service_analytics_overview() to service_role;

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
    for select to authenticated
    using (
        is_active = true
        and starts_at <= now()
        and (ends_at is null or ends_at > now())
    );

drop policy if exists seasonal_events_read_active on public.seasonal_events;
create policy seasonal_events_read_active on public.seasonal_events
    for select to authenticated
    using (
        is_active = true
        and available_from <= now()
        and available_until >= now()
    );

-- ============================================================
-- MIGRATION: 0012_expand_market_catalog.sql
-- ============================================================
-- PeelPage 0012: Expanded Market Catalog (+9 Sticker Packs, +9 Treats, +9 Outfits, +9 Decor, +9 Items/Bundles, +8 Gacha Collectibles)

-- 1. Upsert new Sticker Packs
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000007', 'polar_bakery', 'sticker_pack', '{"en": "Polar Bakery", "ja": "極地ベーカリー", "ko": "극지 베이커리", "de": "Polar-Bäckerei", "fr": "Boulangerie polaire", "es": "Panadería polar", "zh": "极地烘焙坊"}'::jsonb, '{"en": "Maple pancake penguin, strawberry shortcake, golden melonpan, and sea-salt pretzels.", "ja": "メープルパンケーキのペンギン、苺ショート、メロンパンとプレッツェル。", "ko": "메이플 팬케이크 펭귄, 딸기 케이크, 멜론빵과 프레첼.", "de": "Pfannkuchen-Pinguin, Erdbeerkuchen, Melonpan und Brezel.", "fr": "Pingouin aux pancakes, fraisier, melonpan doré et bretzel.", "es": "Pingüino con tortitas, pastel de fresa, melonpan y pretzel.", "zh": "捧着枫糖松饼的小企鹅、草莓奶油蛋糕、菠萝包与海盐碱水结。"}'::jsonb, 'free', 0, 0, false, 'published', 15) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000007', 'stk_mood_pancake', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000007', 'stk_bakery_shortcake', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000007', 'stk_bakery_melonpan', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000007', 'stk_bakery_pretzel', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000008', 'starry_camp', 'sticker_pack', '{"en": "Starry Camp", "ja": "星空キャンプ", "ko": "별밤 캠핑", "de": "Sternencamp", "fr": "Camp étoilé", "es": "Campamento estelar", "zh": "星夜露营"}'::jsonb, '{"en": "Roasted marshmallows, sage dome tents, speckled enamel mugs, and rolled trail maps.", "ja": "焼きマシュマロペンギン、ドームテント、ホーローマグと冒険地図。", "ko": "마시멜로 굽는 펭귄, 돔 텐트, 법랑 머그컵과 탐험 지도.", "de": "Geröstete Marshmallows, Kuppelzelt, Emaillebecher und Karte.", "fr": "Guimauves grillées, tente dôme, tasse émaillée et carte.", "es": "Malvaviscos asados, tienda, taza esmaltada y mapa.", "zh": "篝火烤棉花糖企鹅、鼠尾草圆顶帐篷、森林搪瓷杯与探险地图卷。"}'::jsonb, 'new', 240, 180, false, 'published', 32) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000008', 'stk_mood_campfire', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000008', 'stk_camp_tent', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000008', 'stk_camp_enamel_mug', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000008', 'stk_camp_compass_map', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000009', 'pressed_botanicals', 'sticker_pack', '{"en": "Pressed Botanicals", "ja": "押し花標本", "ko": "압화 보태니컬", "de": "Herbarium", "fr": "Herbier pressé", "es": "Herbario prensado", "zh": "植物标本夹"}'::jsonb, '{"en": "Silver-dollar eucalyptus, chamomile daisies, dried lavender bundles, and woodland acorns.", "ja": "ユーカリの枝、カモミール、ドライラベンダーと森のどんぐり。", "ko": "유칼립투스 잎, 카모마일 데이지, 말린 라벤더와 도토리.", "de": "Eukalyptus, Gänseblümchen, getrockneter Lavendel und Eicheln.", "fr": "Eucalyptus, marguerites, bouquet de lavande et glands.", "es": "Eucalipto, margaritas, lavanda seca y bellotas del bosque.", "zh": "圆叶尤加利、压花洋甘菊雏菊、麻绳干花薰衣草与森林橡果。"}'::jsonb, 'hot', 260, 195, false, 'published', 34) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000009', 'stk_botanical_eucalyptus', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000009', 'stk_botanical_daisy', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000009', 'stk_botanical_lavender', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000009', 'stk_botanical_acorn', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000010', 'rainy_window', 'sticker_pack', '{"en": "Rainy Window", "ja": "雨音と窓辺", "ko": "빗소리 창가", "de": "Regenfenster", "fr": "Fenêtre de pluie", "es": "Ventana de lluvia", "zh": "听雨窗台"}'::jsonb, '{"en": "Leaf-umbrella penguin, butter rain boots, dewy hydrangeas, and handmade weather dolls.", "ja": "葉っぱ傘のペンギン、黄色い長靴、紫陽花とてるてる坊主。", "ko": "연잎 우산 펭귄, 노란 장화, 수국과 테루테루보즈.", "de": "Blattschirm-Pinguin, Gummistiefel, Hortensie und Wetterpuppe.", "fr": "Pingouin sous feuille, bottes jaunes, hortensia et poupée météo.", "es": "Pingüino con hoja, botas de lluvia, hortensia y muñeco de sol.", "zh": "撑荷叶伞的小企鹅、奶油黄小雨靴、露水绣球花与手绘晴天娃娃。"}'::jsonb, null, 220, 165, false, 'published', 36) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000010', 'stk_mood_umbrella', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000010', 'stk_rain_boots', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000010', 'stk_rain_hydrangea', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000010', 'stk_rain_teru', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000011', 'glacier_post', 'sticker_pack', '{"en": "Glacier Post", "ja": "氷河郵便局", "ko": "빙하 우체국", "de": "Gletscherpost", "fr": "Poste du glacier", "es": "Correo glaciar", "zh": "极地邮局"}'::jsonb, '{"en": "Courier penguin, wax-sealed letters, feather quills, and perforated polar postage stamps.", "ja": "郵便屋さんペンギン、封蝋レター、羽根ペンと記念切手。", "ko": "우체부 펭귄, 실링왁스 편지, 깃털 펜과 극지 우표.", "de": "Post-Pinguin, Wachssiegel-Brief, Federkiel und Briefmarke.", "fr": "Pingouin facteur, lettre cachetée, plume d''oie et timbre.", "es": "Pingüino cartero, carta lacrada, pluma y sello polar.", "zh": "背邮差包送信的小企鹅、火漆封蜡信封、羽毛蘸水笔与南极邮票。"}'::jsonb, 'new', 280, 210, false, 'published', 38) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000011', 'stk_mood_airmail', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000011', 'stk_post_wax_letter', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000011', 'stk_post_quill_ink', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000011', 'stk_post_airmail_stamp', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000012', 'ocean_friends', 'sticker_pack', '{"en": "Ocean Friends", "ja": "南極のなかま", "ko": "남극 바다 친구들", "de": "Meeresfreunde", "fr": "Amis de l''océan", "es": "Amigos del mar", "zh": "南极伙伴"}'::jsonb, '{"en": "Fluffy baby harp seals, smiling belugas, shell-hugging otters, and coral starfish.", "ja": "ふわふわアザラシ、微笑むシロイルカ、ラッコとヒトデ貝殻。", "ko": "솜털 아기 물범, 미소 짓는 벨루가, 해달과 불가사리.", "de": "Flauschige Robbe, Belugawal, Seeotter und Seestern.", "fr": "Bébé phoque, béluga souriant, loutre de mer et étoile.", "es": "Foca bebé, beluga sonriente, nutria marina y estrella.", "zh": "圆滚滚竖琴小海豹、微笑小白鲸、抱贝壳小海獭与珊瑚海星。"}'::jsonb, null, 260, 195, false, 'published', 42) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000012', 'stk_ocean_harp_seal', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000012', 'stk_ocean_beluga', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000012', 'stk_ocean_otter', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000012', 'stk_ocean_starfish', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000013', 'cozy_craft_desk', 'sticker_pack', '{"en": "Craft Desk", "ja": "文具のアトリエ", "ko": "문구 아틀리에", "de": "Schreibstube", "fr": "Bureau d''atelier", "es": "Mesa de papelería", "zh": "手作书桌"}'::jsonb, '{"en": "Members-only brass fountain pens, melting wax spoons, crane scissors, and amber inkwells.", "ja": "会員限定の万年筆、封蝋スプーン、鶴のハサミと琥珀インク瓶。", "ko": "회원 전용 만년필, 실링 스푼, 황새 가위와 호박색 잉크병.", "de": "Exklusiv: Füllfederhalter, Wachslöffel, Kranich-Schere und Tintenfass.", "fr": "Exclusif Pro : stylo-plume, cuillère à cire, ciseaux et encrier.", "es": "Exclusivo Pro: estilográfica, cuchara de lacre, tijeras y tintero.", "zh": "会员专属的金尖复古钢笔、黄铜熔蜡勺、仙鹤小剪刀与琥珀墨水瓶。"}'::jsonb, 'pro_gift', 0, 0, true, 'published', 45) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000013', 'stk_craft_fountain_pen', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000013', 'stk_craft_wax_spoon', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000013', 'stk_craft_scissors', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000013', 'stk_craft_inkwell', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000014', 'floral_washi_tapes', 'washi_tape', '{"en": "Floral Washi", "ja": "草花マステ帳", "ko": "꽃무늬 마스킹테이프", "de": "Blumen-Washi", "fr": "Washi fleuri", "es": "Cintas florales", "zh": "花草和纸胶带"}'::jsonb, '{"en": "Hand-torn sakura blossom, butter gingham, starry glacier, and botanical vine washi strips.", "ja": "桜の花びら、バターチェック、星空ブルーと草花ツル柄の手ちぎりテープ。", "ko": "벚꽃잎, 버터 체크, 별밤 블루와 보태니컬 덩굴 마스킹 테이프.", "de": "Handgerissene Washi-Streifen mit Kirschblüten, Karo, Sternen und Ranken.", "fr": "Rubans washi sakura, vichy beurre, étoiles polaires et feuillages.", "es": "Cintas washi de sakura, cuadros miel, estrellas y enredaderas.", "zh": "手撕樱粉碎花、奶油野餐格纹、冰川星月与鼠尾草藤蔓和纸胶带。"}'::jsonb, 'new', 160, 120, false, 'published', 55) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000014', 'tape_sakura_floral', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000014', 'tape_butter_plaid', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000014', 'tape_glacier_stars', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000014', 'tape_botanical_vine', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000015', 'vintage_photo_frames', 'polaroid_frame', '{"en": "Vintage Frames", "ja": "レトロ写真枠", "ko": "빈티지 포토 프레임", "de": "Vintage-Rahmen", "fr": "Cadres rétro", "es": "Marcos vintage", "zh": "复古手账相框"}'::jsonb, '{"en": "Kraft postage-stamp frames, pressed-leaf polaroids, starry borders, and lace doily frames.", "ja": "クラフト切手枠、押し花ポラロ이드、星空フレームとレース枠。", "ko": "크라프트 우표 프레임, 압화 폴라로이드, 별밤 프레임과 레이스 액자.", "de": "Briefmarken-Rahmen, Herbarium-Polaroid, Sternen- und Spitzenrahmen.", "fr": "Cadres timbre kraft, polaroid herbier, bordure étoilée et dentelle.", "es": "Marcos de sello kraft, polaroid botánico, estrellas y encaje.", "zh": "牛皮纸邮票齿孔框、鼠尾草压花拍立得、星夜相框与蕾丝花边相框。"}'::jsonb, null, 180, 135, false, 'published', 65) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000015', 'frame_kraft_stamp', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000015', 'frame_sage_botanical', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000015', 'frame_starry_polaroid', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (pack_id, item_key, is_mood_eligible, sort_order) values ('a1000000-0000-4000-8000-000000000015', 'frame_lace_doily', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;

-- 2. Upsert new Shop Items (Treats, Outfits, Decor, Bundles, Consumables & Gacha Collectibles)
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_shrimp_tempura', 'food', '{"en": "Crisp Tempura Shrimp", "ja": "黄金えび天ぷら", "ko": "바삭 새우튀김", "de": "Knusprige Tempura", "fr": "Crevette tempura", "es": "Tempura crujiente", "zh": "黄金炸虾天妇罗"}'::jsonb, '{"en": "Golden crispy shrimp on a fresh shiso leaf. +30 hunger, +20 affection.", "ja": "大葉にのった揚げたてサクサク海老天。おなか+30、なかよし+20。", "ko": "시소잎 위 바삭하게 튀긴 황금 새우튀김. 배고픔+30, 애정+20.", "de": "Goldbraun gebackene Garnele auf Shisoblatt. +30 Hunger, +20 Zuneigung.", "fr": "Crevette dorée croustillante sur feuille de shiso. +30 faim, +20 affection.", "es": "Langostino dorado crujiente sobre hoja verde. +30 hambre, +20 cariño.", "zh": "紫苏叶衬着的金黄酥脆炸大虾。饱腹+30，亲密度+20。"}'::jsonb, 'stk_food_shrimp_tempura', 25, 19, false, true, true, null, 42, '{"hunger_gain":30,"affection_gain":20,"pose":"eating","line_key":"penguin.feed.line.tempura"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_matcha_latte', 'food', '{"en": "Matcha Cream Latte", "ja": "宇治抹茶ラテ", "ko": "우지 말차 라떼", "de": "Matcha-Cremelatte", "fr": "Matcha latte doux", "es": "Matcha latte cremoso", "zh": "宇治抹茶拿铁"}'::jsonb, '{"en": "Velvety green tea latte with milk foam heart. +24 hunger, +18 affection.", "ja": "ミルクフォームのハートが浮かぶ抹茶ラテ。おなか+24、なかよし+18。", "ko": "하트 밀크폼이 올라간 부드러운 말차 라떼. 배고픔+24, 애정+18.", "de": "Samtiger Grüntee-Latte mit Milchschaumherz. +24 Hunger, +18 Zuneigung.", "fr": "Thé vert matcha velouté avec cœur de mousse. +24 faim, +18 affection.", "es": "Té verde matcha suave con espuma de leche. +24 hambre, +18 cariño.", "zh": "拉着奶泡爱心微苦回甘的热抹茶拿铁。饱腹+24，亲密度+18。"}'::jsonb, 'stk_food_matcha_latte', 22, 17, false, true, true, null, 44, '{"hunger_gain":24,"affection_gain":18,"pose":"happy","line_key":"penguin.feed.line.matcha"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_honey_pancake', 'food', '{"en": "Honey Butter Pancakes", "ja": "はちみつパンケーキ", "ko": "허니 버터 팬케이크", "de": "Honig-Pfannkuchen", "fr": "Pancakes miel-beurre", "es": "Tortitas con miel", "zh": "黄油蜂蜜松饼"}'::jsonb, '{"en": "Fluffy double stack drizzled with golden honey. +38 hunger, +25 affection.", "ja": "バターがとろける二段重ねパンケーキ。おなか+38、なかよし+25。", "ko": "버터가 사르르 녹는 폭신한 두 겹 팬케이크. 배고픔+38, 애정+25.", "de": "Fluffiger Stapel mit Butter und Goldhonig. +38 Hunger, +25 Zuneigung.", "fr": "Pile moelleuse nappée de beurre et de miel. +38 faim, +25 affection.", "es": "Tortitas esponjosas con mantequilla y miel. +38 hambre, +25 cariño.", "zh": "融化着黄油方块的松软双层蜂蜜松饼。饱腹+38，亲密度+25。"}'::jsonb, 'stk_food_honey_pancake', 32, 24, false, true, true, null, 46, '{"hunger_gain":38,"affection_gain":25,"pose":"cheer","line_key":"penguin.feed.line.pancake"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_onigiri_salmon', 'food', '{"en": "Grilled Salmon Onigiri", "ja": "焼き鮭おにぎり", "ko": "구운 연어 주먹밥", "de": "Lachs-Onigiri", "fr": "Onigiri au saumon", "es": "Onigiri de salmón", "zh": "烤三文鱼饭团"}'::jsonb, '{"en": "Plump rice ball wrapped in crisp nori seaweed. +26 hunger, +16 affection.", "ja": "パリッと海苔で包んだふっくら鮭おにぎり。おなか+26、なかよし+16。", "ko": "바삭한 김으로 감싼 통통한 연어 주먹밥. 배고픔+26, 애정+16.", "de": "Reisbällchen im knusprigen Nori-Blatt. +26 Hunger, +16 Zuneigung.", "fr": "Boulette de riz garnie de saumon grillé. +26 faim, +16 affection.", "es": "Bola de arroz envuelta en alga nori crujiente. +26 hambre, +16 cariño.", "zh": "脆海苔裹着满满烤三文鱼肉的三角饭团。饱腹+26，亲密度+16。"}'::jsonb, 'stk_food_onigiri_salmon', 18, 14, false, true, true, null, 48, '{"hunger_gain":26,"affection_gain":16,"pose":"eating","line_key":"penguin.feed.line.salmon"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_strawberry_cake', 'food', '{"en": "Snowy Strawberry Cake", "ja": "粉雪いちごケーキ", "ko": "설원 딸기 케이크", "de": "Erdbeer-Sahnetorte", "fr": "Fraisier enneigé", "es": "Pastel de fresa", "zh": "雪顶草莓蛋糕"}'::jsonb, '{"en": "Whipped cream sponge crowned with sweet berries. +34 hunger, +26 affection.", "ja": "真っ白な生クリームと完熟いちごのご褒美。おなか+34、なかよし+26。", "ko": "새하얀 생크림과 잘 익은 딸기 케이크. 배고픔+34, 애정+26.", "de": "Biskuit mit Schlagsahne und reifen Erdbeeren. +34 Hunger, +26 Zuneigung.", "fr": "Génoise légère à la crème fouettée et fraises. +34 faim, +26 affection.", "es": "Bizcocho con nata montada y fresas dulces. +34 hambre, +26 cariño.", "zh": "绵密鲜奶油顶着三颗红润草莓的圆蛋糕。饱腹+34，亲密度+26。"}'::jsonb, 'stk_food_strawberry_cake', 35, 26, false, true, true, null, 50, '{"hunger_gain":34,"affection_gain":26,"pose":"cheer","line_key":"penguin.feed.line.berry_tart"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_clam_chowder', 'food', '{"en": "Bread Bowl Chowder", "ja": "パン器のチャウダー", "ko": "브레드볼 클램차우더", "de": "Suppe im Brotlaib", "fr": "Soupe en pain rond", "es": "Sopa en pan redondo", "zh": "面包盅蛤蜊浓汤"}'::jsonb, '{"en": "Rich creamy seafood chowder in toasted sourdough. +42 hunger, +28 affection.", "ja": "香ばしい丸パンに入った濃厚クラムチャウダー。おなか+42、なかよし+28。", "ko": "노릇한 사워도우 빵 속 진한 조개 크림수프. 배고픔+42, 애정+28.", "de": "Cremige Muschelsuppe im gerösteten Sauerteiglaib. +42 Hunger, +28 Zuneigung.", "fr": "Velouté marin crémeux dans une miche dorée. +42 faim, +28 affection.", "es": "Crema marinera caliente en pan artesanal. +42 hambre, +28 cariño.", "zh": "烤得酥香的圆面包盛满奶白海鲜浓汤。饱腹+42，亲密度+28。"}'::jsonb, 'stk_food_clam_chowder', 38, 29, false, true, true, null, 52, '{"hunger_gain":42,"affection_gain":28,"pose":"happy","line_key":"penguin.feed.line.chowder"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_taiyaki', 'food', '{"en": "Red Bean Taiyaki", "ja": "焼きたてたい焼き", "ko": "갓 구운 붕어빵", "de": "Süßes Taiyaki", "fr": "Taiyaki doré", "es": "Taiyaki dorado", "zh": "红豆鲷鱼烧"}'::jsonb, '{"en": "Warm fish-shaped waffle filled with sweet azuki. +22 hunger, +17 affection.", "ja": "しっぽまであんこが詰まった温かいたい焼き。おなか+22、なかよし+17。", "ko": "꼬리까지 팥앙금이 가득 찬 따끈한 붕어빵. 배고픔+22, 애정+17.", "de": "Warme Fischwaffel mit süßer Bohnenfüllung. +22 Hunger, +17 Zuneigung.", "fr": "Gaufre poisson fourrée aux haricots sucrés. +22 faim, +17 affection.", "es": "Gofre en forma de pez relleno de dulce. +22 hambre, +17 cariño.", "zh": "刚出炉热乎乎、连鱼尾都塞满红豆馅的鲷鱼烧。饱腹+22，亲密度+17。"}'::jsonb, 'stk_food_taiyaki', 16, 12, false, true, true, null, 54, '{"hunger_gain":22,"affection_gain":17,"pose":"happy","line_key":"penguin.feed.line.dried_fish"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_caramel_pudding', 'food', '{"en": "Caramel Custard Pudding", "ja": "喫茶店のプリン", "ko": "카라멜 커스터드 푸딩", "de": "Karamellpudding", "fr": "Flan au caramel", "es": "Flan de caramelo", "zh": "昭和焦糖布丁"}'::jsonb, '{"en": "Jiggly retro pudding topped with cream & cherry. +24 hunger, +19 affection.", "ja": "さくらんぼとクリームが乗った固めプリン。おなか+24、なかよし+19。", "ko": "체리와 생크림을 올린 탱글한 레트로 푸딩. 배고픔+24, 애정+19.", "de": "Klassischer Pudding mit Sahne und Kirsche. +24 Hunger, +19 Zuneigung.", "fr": "Crème renversée rétro avec chantilly et cerise. +24 faim, +19 affection.", "es": "Flan clásico con nata montada y cereza. +24 hambre, +19 cariño.", "zh": "银碟上晃动着奶油花与红樱桃的焦糖布丁。饱腹+24，亲密度+19。"}'::jsonb, 'stk_food_caramel_pudding', 20, 15, false, true, true, null, 56, '{"hunger_gain":24,"affection_gain":19,"pose":"cheer","line_key":"penguin.feed.line.pancake"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('food_sardine_toast', 'food', '{"en": "Sea-Salt Sardine Toast", "ja": "海塩サーディントースト", "ko": "바다소금 정어리 토스트", "de": "Sardinen-Röstbrot", "fr": "Tartine aux sardines", "es": "Tosta de sardinas", "zh": "海盐沙丁鱼吐司"}'::jsonb, '{"en": "Buttered artisan toast with lemon & silver sardines. +32 hunger, +22 affection.", "ja": "レモンを添えた香ばしいオイルサーディンパン。おなか+32、なかよし+22。", "ko": "레몬을 곁들인 고소한 버터 정어리 오픈토스트. 배고픔+32, 애정+22.", "de": "Knusperbrot mit Butter, Zitrone und Sardinen. +32 Hunger, +22 Zuneigung.", "fr": "Pain grillé beurré aux sardines et citron. +32 faim, +22 affection.", "es": "Pan tostado con mantequilla, limón y sardinas. +32 hambre, +22 cariño.", "zh": "抹满黄油、铺着银亮沙丁鱼与柠檬片的烤吐司。饱腹+32，亲密度+22。"}'::jsonb, 'stk_food_sardine_toast', 28, 21, false, true, true, null, 58, '{"hunger_gain":32,"affection_gain":22,"pose":"eating","line_key":"penguin.feed.line.salmon"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_head_beret', 'outfit', '{"en": "Caramel Artist Beret", "ja": "キャラメル画家ベレー", "ko": "카라멜 화가 베레모", "de": "Künstler-Baskenmütze", "fr": "Béret d''artiste", "es": "Boina de artista", "zh": "焦糖画家贝雷帽"}'::jsonb, '{"en": "Head slot · Soft wool beret for sketching snowy afternoons.", "ja": "あたま枠・スケッチ日和のやわらかウールベレー帽。", "ko": "머리 슬롯 · 그림 그리기 좋은 포근한 울 베레모.", "de": "Kopf-Slot · Weiche Woll-Baskenmütze zum Zeichnen.", "fr": "Tête · Béret en laine douce pour dessiner.", "es": "Cabeza · Boina de lana suave para dibujar.", "zh": "头饰 · 适合雪后写生的软糯焦糖色羊毛贝雷帽。"}'::jsonb, 'stk_outfit_head_beret', 130, 98, false, true, false, 1, 122, '{"slot":"head"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_head_earmuffs', 'outfit', '{"en": "Fluffy Cream Earmuffs", "ja": "もこもこ耳あて", "ko": "폭신 크림 귀마개", "de": "Flausch-Ohrenschützer", "fr": "Cache-oreilles doux", "es": "Orejeras esponjosas", "zh": "奶油羊羔绒耳罩"}'::jsonb, '{"en": "Head slot · Cloud-soft shearling puffs against polar breezes.", "ja": "あたま枠・冷たい風から守る雲みたいにふわふわの耳あて。", "ko": "머리 슬롯 · 찬 바람을 막아주는 구름처럼 폭신한 귀마개.", "de": "Kopf-Slot · Wolkenweiche Lammfell-Ohrenschützer.", "fr": "Tête · Cache-oreilles moelleux contre la brise.", "es": "Cabeza · Orejeras suaves contra la brisa polar.", "zh": "头饰 · 像云朵一样把小脑袋捂得暖呼呼的绒球耳罩。"}'::jsonb, 'stk_outfit_head_earmuffs', 120, 90, false, true, false, 1, 123, '{"slot":"head"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_head_flower_crown', 'outfit', '{"en": "Woodland Daisy Crown", "ja": "野花のデイジー冠", "ko": "들꽃 데이지 화관", "de": "Gänseblümchenkranz", "fr": "Couronne de pâquerettes", "es": "Corona de margaritas", "zh": "森林雏菊小花冠"}'::jsonb, '{"en": "Head slot · Hand-braided white chamomile daisies and sage leaves.", "ja": "あたま枠・白いデイジーとセージの葉を編んだ花かんむり。", "ko": "머리 슬롯 · 하얀 데이지와 세이지 잎으로 엮은 화관.", "de": "Kopf-Slot · Handgeflochtener Kranz aus Kamille und Salbei.", "fr": "Tête · Couronne tressée de marguerites et sauge.", "es": "Cabeza · Corona trenzada de margaritas blancas.", "zh": "头饰 · 用白色小雏菊与鼠尾草嫩叶手工编织的花环。"}'::jsonb, 'stk_outfit_head_flower_crown', 150, 113, false, true, false, 1, 124, '{"slot":"head"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_neck_bowtie', 'outfit', '{"en": "Tartan Plaid Bowtie", "ja": "タータン蝶ネクタイ", "ko": "타탄체크 보타이", "de": "Tartan-Fliege", "fr": "Nœud papillon tartan", "es": "Pajarita escocesa", "zh": "英伦格纹小领结"}'::jsonb, '{"en": "Neck slot · Dapper vintage red-and-pine plaid bow tie.", "ja": "くび枠・おめかし気分のクラシックなチェック蝶ネクタイ。", "ko": "목 슬롯 · 단정하고 귀여운 클래식 체크 나비넥타이.", "de": "Hals-Slot · Schicke karierte Vintage-Fliege.", "fr": "Cou · Élégant nœud papillon écossais rétro.", "es": "Cuello · Elegante pajarita clásica de cuadros.", "zh": "颈饰 · 绅士感十足的复古红绿格纹蝴蝶领结。"}'::jsonb, 'stk_outfit_neck_bowtie', 95, 71, false, true, false, 1, 142, '{"slot":"neck"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_neck_camera', 'outfit', '{"en": "Mini Vintage Camera", "ja": "ミニフィルムカメラ", "ko": "미니 필름 카메라", "de": "Mini-Retro-Kamera", "fr": "Mini appareil photo", "es": "Mini cámara retro", "zh": "复古胶片小相机"}'::jsonb, '{"en": "Neck slot · Ready to snap snowy memories on leather strap.", "ja": "くび枠・革ストラップで首から下げる小さなレトロカメラ。", "ko": "목 슬롯 · 가죽 스트랩으로 목에 거는 아담한 필름 카메라.", "de": "Hals-Slot · Kleine Retro-Kamera am Lederband.", "fr": "Cou · Petit appareil rétro en bandoulière cuir.", "es": "Cuello · Pequeña cámara clásica con correa.", "zh": "颈饰 · 挂在胸前随时咔嚓记录雪景的皮套胶片相机。"}'::jsonb, 'stk_outfit_neck_camera', 160, 120, false, true, false, 1, 144, '{"slot":"neck"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_body_cardigan', 'outfit', '{"en": "Toggle Knit Cardigan", "ja": "木ボタンのカーディガン", "ko": "떡볶이 단추 가디건", "de": "Strickjacke mit Knebeln", "fr": "Cardigan à brandebourgs", "es": "Cárdigan tejido", "zh": "牛角扣粗针开衫"}'::jsonb, '{"en": "Body slot · Cream cable-knit cardigan with wooden toggles.", "ja": "からだ枠・木のトグルボタンがついたクリーム色の編みカーディガン。", "ko": "몸통 슬롯 · 나무 토글 단추가 달린 포근한 크림색 가디건.", "de": "Körper-Slot · Cremefarbene Zopfstrickjacke mit Holzknöpfen.", "fr": "Corps · Cardigan torsadé crème à boutons bois.", "es": "Cuerpo · Cárdigan crema con botones de madera.", "zh": "服饰 · 缀着温润木质牛角扣的奶油色粗针麻花开衫。"}'::jsonb, 'stk_outfit_body_cardigan', 200, 150, false, true, false, 1, 162, '{"slot":"body"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_body_overalls', 'outfit', '{"en": "Corduroy Overalls", "ja": "どんぐりサロペット", "ko": "도토리 코듀로이 멜빵바지", "de": "Cord-Latzhose", "fr": "Salopette en velours", "es": "Peto de pana", "zh": "橡果灯芯绒背带裤"}'::jsonb, '{"en": "Body slot · Acorn-brown corduroy overalls with brass buttons.", "ja": "からだ枠・真鍮ボタンと前ポケットが可愛いコーデュロイつなぎ。", "ko": "몸통 슬롯 · 황동 단추와 앞주머니가 귀여운 코듀로이 멜빵.", "de": "Körper-Slot · Gemütliche Cord-Latzhose mit Messingknöpfen.", "fr": "Corps · Salopette côtelée marron à boutons laiton.", "es": "Cuerpo · Peto de pana marrón con bolsillo frontal.", "zh": "服饰 · 带黄铜纽扣与小肚兜口袋的橡果棕灯芯绒背带裤。"}'::jsonb, 'stk_outfit_body_overalls', 210, 158, false, true, false, 1, 164, '{"slot":"body"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_hand_teacup', 'outfit', '{"en": "Chamomile Teacup", "ja": "カモミールティーカップ", "ko": "카모마일 찻잔", "de": "Kamillentee-Tasse", "fr": "Tasse à la camomille", "es": "Taza de manzanilla", "zh": "洋甘菊热茶杯"}'::jsonb, '{"en": "Hand slot · Porcelain cup steaming with golden chamomile.", "ja": "もちもの枠・白い小花が浮かぶ温かいハーブティーカップ。", "ko": "손 슬롯 · 은은한 꽃향기가 피어오르는 따뜻한 허브 찻잔.", "de": "Hand-Slot · Porzellantasse mit duftendem Kamillentee.", "fr": "Main · Tasse en porcelaine de tisane chaude.", "es": "Mano · Taza de porcelana con manzanilla tibia.", "zh": "手持 · 飘着一朵小白花与袅袅热气的白瓷洋甘菊茶杯。"}'::jsonb, 'stk_outfit_hand_teacup', 125, 94, false, true, false, 1, 182, '{"slot":"hand"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('outfit_aura_petals', 'outfit', '{"en": "Blossom Petal Aura", "ja": "桜舞うオーラ", "ko": "흩날리는 벚꽃 아우라", "de": "Blütenblatt-Aura", "fr": "Aura pétales de fleurs", "es": "Aura de pétalos", "zh": "春风樱瓣光环"}'::jsonb, '{"en": "Aura slot · Soft sakura petals and spring leaves drifting around.", "ja": "オーラ枠・やさしい桜の花びらと若葉がふんわり舞うオーラ。", "ko": "아우라 슬롯 · 분홍빛 꽃잎과 새순이 살랑이며 감싸는 아우라.", "de": "Aura-Slot · Sanft schwebende Kirschblütenblätter.", "fr": "Aura · Pétales rosés tourbillonnant en douceur.", "es": "Aura · Suaves pétalos rosados flotando alrededor.", "zh": "光环 · 轻柔粉樱花瓣与嫩叶在身畔翩翩环绕。"}'::jsonb, 'stk_outfit_aura_petals', 230, 173, false, true, false, 1, 205, '{"slot":"aura"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_igloo_teapot', 'decor', '{"en": "Igloo Ceramic Teapot", "ja": "イグルー急須", "ko": "이글루 도자기 티포트", "de": "Iglu-Teekanne", "fr": "Théière igloo", "es": "Tetera iglú", "zh": "冰屋陶瓷茶壶"}'::jsonb, '{"en": "Keepsake · Gacha dome-igloo teapot for your cottage & journal.", "ja": "記念品・氷の家のかたちをしたガチャ限定ティーポット。", "ko": "기념품 · 얼음집 모양의 귀여운 가챠 한정 도자기 티포트.", "de": "Andenken · Niedliche Iglu-Keramikteekanne fürs Regal.", "fr": "Souvenir · Théière en céramique forme igloo.", "es": "Recuerdo · Tetera cerámica con forma de iglú.", "zh": "纪念摆件 · 圆顶冰屋造型的扭蛋限定白瓷小茶壶。"}'::jsonb, 'stk_item_gacha_teapot', 0, 0, false, false, false, 1, 909, '{"slot":"keepsake","theme_tag":"aurora"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_aurora_muffin', 'food', '{"en": "Aurora Blueberry Muffin", "ja": "オーロラマフィン", "ko": "오로라 블루베리 머핀", "de": "Polarlicht-Muffin", "fr": "Muffin aurore", "es": "Muffin aurora", "zh": "极光蓝莓麦芬"}'::jsonb, '{"en": "Sparkling berry muffin treat (+28 hunger) & journal sticker.", "ja": "きらめくブルーベリーマフィン。おなか+28＆シール対応。", "ko": "반짝이는 블루베리 머핀 간식(+28) 겸 다이어리 스티커.", "de": "Funkelnder Blaubeermuffin (+28 Hunger) & Sticker.", "fr": "Muffin aux myrtilles scintillant (+28 faim) & sticker.", "es": "Muffin de arándanos brillante (+28 hambre) y sticker.", "zh": "缀满糖晶的极光蓝莓麦芬，可投喂企鹅也可贴入手账。"}'::jsonb, 'stk_item_gacha_muffin', 0, 0, false, false, true, null, 910, '{"hunger_gain":28,"affection_gain":22,"pose":"cheer","line_key":"penguin.feed.line.berry_tart"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_wooden_sled', 'decor', '{"en": "Mini Pine Toboggan", "ja": "ミニ木製そり", "ko": "미니 소나무 썰매", "de": "Mini-Holzschlitten", "fr": "Luge en pin", "es": "Trineo de pino", "zh": "迷你松木雪橇"}'::jsonb, '{"en": "Keepsake · Vintage pine snow sled miniature for cottage & pages.", "ja": "記念品・縞模様クッションつきの小さな木製そり。", "ko": "기념품 · 줄무늬 방석이 놓인 아담한 소나무 눈썰매.", "de": "Andenken · Kleiner Kiefernholz-Schlitten mit Kissen.", "fr": "Souvenir · Petite luge en pin avec coussin rayé.", "es": "Recuerdo · Pequeño trineo de madera con cojín.", "zh": "纪念摆件 · 配有条纹小坐垫的复古松木微缩雪橇。"}'::jsonb, 'stk_item_gacha_sled', 0, 0, false, false, false, 1, 911, '{"slot":"keepsake","theme_tag":"hygge"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_message_bottle', 'decor', '{"en": "Starlight Drift Bottle", "ja": "星砂のボトルメール", "ko": "별모래 유리병 편지", "de": "Sternen-Flaschenpost", "fr": "Bouteille étoilée", "es": "Botella estelar", "zh": "星砂漂流许愿瓶"}'::jsonb, '{"en": "Keepsake · Rare corked glass bottle glowing with star-sand.", "ja": "記念品・光る星砂と小さな手紙が入ったガラスの小瓶。", "ko": "기념품 · 반짝이는 별모래와 편지가 담긴 코르크 유리병.", "de": "Andenken · Glasflasche mit leuchtendem Sternensand.", "fr": "Souvenir · Flacon en verre rempli de sable étoilé.", "es": "Recuerdo · Botella de cristal con arena estelar.", "zh": "纪念摆件 · 装满微光星砂与小信卷的软木塞许愿瓶。"}'::jsonb, 'stk_item_gacha_bottle', 0, 0, false, false, false, 1, 912, '{"slot":"keepsake","theme_tag":"aurora"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_sailor_collar', 'outfit', '{"en": "Polar Sailor Collar", "ja": "南極セーラー襟", "ko": "남극 세일러 카라", "de": "Polar-Matrosenkragen", "fr": "Col marin polaire", "es": "Cuello marinero", "zh": "南极水手领巾"}'::jsonb, '{"en": "Neck slot · Rare gacha striped navy sailor neckerchief.", "ja": "くび枠・ガチャ限定の赤いリボン付きマリンセーラー襟。", "ko": "목 슬롯 · 가챠 한정 빨간 리본 마린 세일러 카라.", "de": "Hals-Slot · Seltener gestreifter Gacha-Matrosenkragen.", "fr": "Cou · Col marin rayé rare à ruban rouge.", "es": "Cuello · Cuello marinero a rayas raro de Gacha.", "zh": "颈饰 · 扭蛋限定的海魂条纹红领结水手领巾。"}'::jsonb, 'stk_outfit_neck_sailor', 0, 0, false, false, false, 1, 913, '{"slot":"neck"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_music_carousel', 'decor', '{"en": "Penguin Carousel Box", "ja": "ペンギン回転木馬", "ko": "펭귄 회전목마", "de": "Pinguin-Karussell", "fr": "Carrousel pingouin", "es": "Carrusel pingüino", "zh": "企鹅旋转木马"}'::jsonb, '{"en": "Keepsake · Rare pastel wooden carousel music-box keepsake.", "ja": "記念品・パステル色の木馬がまわるオルゴール飾り。", "ko": "기념품 · 파스텔 목마가 돌아가는 오르골 장식.", "de": "Andenken · Pastellfarbenes Holzkarussell fürs Zimmer.", "fr": "Souvenir · Manège musical pastel en bois peint.", "es": "Recuerdo · Carrusel musical de madera pastel.", "zh": "纪念摆件 · 梦幻马卡龙配色的木雕旋转木马摆件。"}'::jsonb, 'stk_item_gacha_carousel', 0, 0, false, false, false, 1, 914, '{"slot":"keepsake","theme_tag":"hygge"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_celestial_orrery', 'decor', '{"en": "Brass Celestial Globe", "ja": "真鍮の天球儀", "ko": "황동 천구의", "de": "Messing-Himmelsglobus", "fr": "Sphère céleste", "es": "Esfera celeste", "zh": "黄铜星象仪"}'::jsonb, '{"en": "Keepsake · Epic antique brass armillary sphere on walnut stand.", "ja": "記念品・南極の星座を刻んだエピック真鍮天球儀。", "ko": "기념품 · 남극 별자리를 새긴 에픽 황동 천구의.", "de": "Andenken · Epische antike Messing-Armillarsphäre.", "fr": "Souvenir · Sphère armillaire épique en laiton.", "es": "Recuerdo · Esfera armilar épica de latón antiguo.", "zh": "纪念摆件 · 镌刻南极星轨的史诗级古董黄铜星象仪。"}'::jsonb, 'stk_item_gacha_orrery', 0, 0, false, false, false, 1, 915, '{"slot":"keepsake","theme_tag":"aurora"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('gacha_aurora_wings', 'outfit', '{"en": "Aurora Ribbon Aura", "ja": "オーロラリボンオーラ", "ko": "오로라 리본 아우라", "de": "Polarlicht-Aura", "fr": "Aura ruban aurore", "es": "Aura cinta aurora", "zh": "极光流彩光环"}'::jsonb, '{"en": "Aura slot · Epic shimmering mint-and-lilac aurora light halo.", "ja": "オーラ枠・ミントと藤色の極光が揺らめくエピックオーラ。", "ko": "아우라 슬롯 · 민트와 연보라 오로라 빛이 일렁이는 에픽 아우라.", "de": "Aura-Slot · Epischer schimmernder Polarlicht-Kranz.", "fr": "Aura · Halo épique de rubans d''aurore boréale.", "es": "Aura · Halo épico de cintas de aurora polar.", "zh": "光环 · 薄荷绿与丁香紫极光丝带交织闪耀的史诗光环。"}'::jsonb, 'stk_outfit_aura_aurora', 0, 0, false, false, false, 1, 916, '{"slot":"aura"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_wallpaper_sage', 'decor', '{"en": "Sage Botanical Wall", "ja": "ボタニカル草花壁紙", "ko": "세이지 보태니컬 벽지", "de": "Salbei-Blumentapete", "fr": "Papier peint botanique", "es": "Papel tapiz botánico", "zh": "鼠尾草花草壁纸"}'::jsonb, '{"en": "Cream cottage wallpaper printed with eucalyptus and wild daisies.", "ja": "ユーカリと白い小花が描かれた爽やかなナチュラル壁紙。", "ko": "유칼립투스와 들꽃이 그려진 싱그러운 크림 벽지.", "de": "Cremetapete mit Eukalyptus- und Kamillenmotiven.", "fr": "Papier peint crème à motifs d''eucalyptus et fleurs.", "es": "Papel crema estampado con eucalipto y margaritas.", "zh": "印着清雅尤加利叶与白雏菊的田园木护墙壁纸。"}'::jsonb, 'stk_decor_wallpaper_sage', 220, 165, false, true, false, 1, 312, '{"slot":"wallpaper","theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_floor_terracotta', 'decor', '{"en": "Warm Terracotta Floor", "ja": "テラコッタ素焼き床", "ko": "따스한 테라코타 바닥", "de": "Terrakotta-Fliesen", "fr": "Sol en terre cuite", "es": "Suelo de terracota", "zh": "暖陶方砖地板"}'::jsonb, '{"en": "Handmade apricot-clay floor tiles baking the room in warmth.", "ja": "素朴であたたかみのある手作りの素焼きタイル床。", "ko": "햇살을 머금은 듯 포근한 수제 테라코타 타일 바닥.", "de": "Handgefertigte warme Terrakotta-Bodenfliesen.", "fr": "Carreaux artisanaux en terre cuite chaleureuse.", "es": "Baldosas artesanales de arcilla cálida.", "zh": "如同午后阳光烘烤般温润的手工赤陶方砖地面。"}'::jsonb, 'stk_decor_floor_terracotta', 170, 128, false, true, false, 1, 313, '{"slot":"floor","theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_window_stained', 'decor', '{"en": "Stained Glass Window", "ja": "星月ステンドグラス窓", "ko": "별달 스테인드글라스 창", "de": "Buntglas-Bogenfenster", "fr": "Vitrail étoilé", "es": "Vitral estelar", "zh": "星月彩绘玻璃窗"}'::jsonb, '{"en": "Arched timber window crowned with pastel stained-glass panes.", "ja": "上部にパステル色のステンドグラスが輝くアーチ木窓。", "ko": "파스텔 스테인드글라스 아치가 빛나는 원목 창문.", "de": "Holzbogenfenster mit pastellfarbenem Buntglas.", "fr": "Fenêtre cintrée ornée de vitraux pastel.", "es": "Ventana en arco con vitrales pastel luminosos.", "zh": "拱顶镶嵌着梦幻几何彩绘玻璃的观景木窗。"}'::jsonb, 'stk_decor_window_stained', 250, 188, false, true, false, 1, 314, '{"slot":"window","theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_rug_starry', 'decor', '{"en": "Starry Woven Rug", "ja": "星夜の織りラグ", "ko": "별밤 직조 러그", "de": "Sternennacht-Teppich", "fr": "Tapis tissé étoilé", "es": "Alfombra noche estelar", "zh": "星月夜色编织毯"}'::jsonb, '{"en": "Twilight indigo oval rug embroidered with moons and stardust.", "ja": "三日月と星くずを織り込んだ宵色のオーバルラグ。", "ko": "초승달과 별빛을 수놓은 밤하늘빛 타원형 러그.", "de": "Abendblauer Teppich mit eingewebten Monden und Sternen.", "fr": "Tapis ovale indigo brodé de lunes et d''étoiles.", "es": "Alfombra ovalada índigo tejida con lunas y estrellas.", "zh": "织入弦月与点点星尘的暮夜靛蓝椭圆编织地毯。"}'::jsonb, 'stk_decor_rug_starry', 130, 98, false, true, false, 1, 315, '{"slot":"rug","theme_tag":"starlight"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_desk_walnut', 'decor', '{"en": "Vintage Walnut Desk", "ja": "胡桃のアンティーク机", "ko": "월넛 앤티크 책상", "de": "Walnuss-Schreibtisch", "fr": "Bureau en noyer ancien", "es": "Escritorio de nogal", "zh": "胡桃木古董书桌"}'::jsonb, '{"en": "Rich walnut writing table with brass pulls and leather journal.", "ja": "真鍮の取っ手と革手帳が似合う深みのあるウォールナット机。", "ko": "황동 손잡이와 가죽 노트가 놓인 클래식 월넛 책상.", "de": "Edler Walnusstisch mit Messinggriffen und Lederbuch.", "fr": "Table d''écriture en noyer avec poignées en laiton.", "es": "Mesa clásica de nogal con tiradores de latón.", "zh": "配有黄铜抽屉拉手与皮质手账本的沉稳胡桃木书桌。"}'::jsonb, 'stk_decor_desk_walnut', 230, 173, false, true, false, 1, 316, '{"slot":"desk","theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_lamp_lantern', 'decor', '{"en": "Brass Oil Lantern", "ja": "真鍮オイルランプ", "ko": "황동 오일 램프", "de": "Messing-Öllaterne", "fr": "Lampe à huile laiton", "es": "Farol de latón", "zh": "黄铜极光煤油灯"}'::jsonb, '{"en": "Antique glass-chimney brass lamp glowing like hearth fire.", "ja": "暖炉の火のようにやさしく揺れる真鍮ガラスランプ。", "ko": "벽난로 불빛처럼 아늑하게 타오르는 황동 유리 램프.", "de": "Antike Messinglampe mit sanftem Bernsteinglanz.", "fr": "Lampe ancienne en laiton à douce lueur ambrée.", "es": "Lámpara antigua de latón con brillo ámbar.", "zh": "玻璃灯罩内跃动着琥珀暖光的复古黄铜煤油台灯。"}'::jsonb, 'stk_decor_lamp_lantern', 150, 113, false, true, false, 1, 317, '{"slot":"lamp","theme_tag":"starlight"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_plant_lavender', 'decor', '{"en": "Potted Lavender", "ja": "ラベンダーの素焼き鉢", "ko": "라벤더 토분 화분", "de": "Lavendel im Tontopf", "fr": "Lavande en pot d''argile", "es": "Lavanda en maceta", "zh": "陶罐薰衣草盆栽"}'::jsonb, '{"en": "Fragrant purple lavender blooms in a weathered clay pot.", "ja": "やさしい香りが漂うテラコッタ鉢のラベンダー。", "ko": "은은한 향기가 퍼지는 토분 속 보랏빛 라벤더.", "de": "Duftender Lavendel im rustikalen Terrakottatopf.", "fr": "Brins de lavande parfumée en pot de terre cuite.", "es": "Lavanda aromática en maceta rústica de barro.", "zh": "栽在粗陶花盆里静静散发安神清香的紫薰衣草。"}'::jsonb, 'stk_decor_plant_lavender', 100, 75, false, true, false, 1, 318, '{"slot":"plant","theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_shelf_books', 'decor', '{"en": "Storybook Wood Shelf", "ja": "絵本の木製ウォール棚", "ko": "동화책 원목 벽선반", "de": "Bilderbuch-Wandregal", "fr": "Étagère à livres", "es": "Estante de cuentos", "zh": "绘本藏书木壁架"}'::jsonb, '{"en": "Lined with pastel storybooks and a tiny ceramic teacup.", "ja": "パステル色の背表紙の絵本と小カップが並ぶ壁掛け棚。", "ko": "파스텔 표지의 동화책과 작은 찻잔이 놓인 벽선반.", "de": "Wandregal voller Pastell-Bücher und kleiner Teetasse.", "fr": "Étagère murale garnie de carnets pastel et tasse.", "es": "Estante de madera con libros pastel y tacita.", "zh": "整齐码放着马卡龙色绘本与小瓷杯的木质壁挂书架。"}'::jsonb, 'stk_decor_shelf_books', 280, 210, false, true, false, 1, 319, '{"slot":"shelf","theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('decor_keepsake_gramophone', 'decor', '{"en": "Mini Brass Gramophone", "ja": "ミニ蓄音機", "ko": "미니 황동 축음기", "de": "Mini-Grammophon", "fr": "Mini gramophone laiton", "es": "Mini gramófono", "zh": "黄铜小留声机"}'::jsonb, '{"en": "Keepsake · Morning-glory horn phonograph humming vinyl warmth.", "ja": "記念品・朝顔型の真鍮ホーンがレトロな小さな蓄音機。", "ko": "기념품 · 나팔꽃 모양 황동 혼이 멋스러운 미니 축음기.", "de": "Andenken · Kleines Holz-Grammophon mit Messingtrichter.", "fr": "Souvenir · Petit phonographe à pavillon en laiton.", "es": "Recuerdo · Pequeño gramófono con bocina de latón.", "zh": "纪念摆件 · 喇叭花黄铜号角流淌着黑胶暖音的小留声机。"}'::jsonb, 'stk_decor_keepsake_gramophone', 210, 158, false, true, false, 1, 319, '{"slot":"keepsake","theme_tag":"starlight"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('bundle_sage_conservatory', 'bundle', '{"en": "Botanical Study Set", "ja": "草花書斎フルセット", "ko": "보태니컬 서재 세트", "de": "Botanik-Studierzimmer", "fr": "Pack Atelier Botanique", "es": "Set Estudio Botánico", "zh": "花草阳光房套装"}'::jsonb, '{"en": "Complete set: Sage Wall, Terracotta Floor, Stained Glass, Walnut Desk, Lavender & Book Shelf.", "ja": "草花壁紙・素焼き床・ステンド窓・胡桃机・ラベンダー・絵本棚の6点セット。", "ko": "보태니컬 벽지·테라코타 바닥·스테인드 창·월넛 책상·라벤더·책선반 풀세트.", "de": "6-teiliges Set: Tapete, Terrakotta, Buntglas, Tisch, Lavendel & Regal.", "fr": "Ensemble 6 pièces : mur botanique, terre cuite, vitrail, bureau, lavande, étagère.", "es": "Set completo de 6 piezas botánicas para la cabaña.", "zh": "整套含鼠尾草壁纸、暖陶地板、彩绘玻璃窗、胡桃木桌、薰衣草与绘本架。"}'::jsonb, 'stk_bundle_sage_conservatory', 860, 645, false, true, false, 1, 325, '{"item_ids":["decor_wallpaper_sage","decor_floor_terracotta","decor_window_stained","decor_desk_walnut","decor_plant_lavender","decor_shelf_books"],"theme_tag":"botanical"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('bundle_starlight_nook', 'bundle', '{"en": "Starlight Nook Set", "ja": "星夜レコード隅セット", "ko": "별밤 음악 코너 세트", "de": "Sternennacht-Ecke", "fr": "Pack Coin Étoilé", "es": "Set Rincón Estelar", "zh": "星夜留声角落套装"}'::jsonb, '{"en": "Cozy trio: Starry Woven Rug, Brass Oil Lantern & Mini Brass Gramophone.", "ja": "星夜ラグ・真鍮オイルランプ・ミニ蓄音機のくつろぎ3点セット。", "ko": "별밤 직조 러그·황동 오일 램프·미니 축음기 감성 3종 세트.", "de": "Gemütliches Trio: Sternenteppich, Öllaterne & Mini-Grammophon.", "fr": "Trio cosy : tapis étoilé, lampe à huile et mini gramophone.", "es": "Trío acogedor: alfombra estelar, farol de latón y gramófono.", "zh": "整套含星月夜色编织毯、黄铜极光煤油灯与黄铜小留声机。"}'::jsonb, 'stk_bundle_starlight_nook', 420, 285, false, true, false, 1, 328, '{"item_ids":["decor_rug_starry","decor_lamp_lantern","decor_keepsake_gramophone"],"theme_tag":"starlight"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('item_adventure_compass', 'consumable', '{"en": "Tailwind Pocket Compass", "ja": "追い風の懐中コンパス", "ko": "순풍의 회중 나침반", "de": "Rückenwind-Kompass", "fr": "Boussole vent arrière", "es": "Brújula viento a favor", "zh": "极地顺风怀表"}'::jsonb, '{"en": "Use while your penguin is exploring Antarctica to bring them home immediately with their postcard!", "ja": "南極探検中に使うと、すぐに絵葉書を持って小屋へ帰ってきます。", "ko": "남극 탐험 중 사용하면 엽서를 들고 즉시 오두막으로 돌아옵니다.", "de": "Bringt deinen Pinguin sofort mit Postkarte vom Abenteuer zurück.", "fr": "Fait revenir immédiatement ton pingouin d''aventure avec sa carte.", "es": "Trae de vuelta al instante a tu pingüino de su aventura polar.", "zh": "企鹅外出探险时使用，可借顺风立即带回明信片与奖励归家。"}'::jsonb, 'stk_item_adventure_compass', 45, 19, false, true, true, 5, 12, '{}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('item_energy_bento', 'consumable', '{"en": "Energizing Bento Box", "ja": "元気満タン二段弁当", "ko": "활력 만땅 2단 도시락", "de": "Energie-Bentobox", "fr": "Bento d''énergie", "es": "Bento revitalizante", "zh": "企鹅元气便当盒"}'::jsonb, '{"en": "Two-tier wooden feast! Instantly restores fullness to 100 (Energized buff) and grants +35 Bond XP.", "ja": "豪華な二段木箱弁当！すぐにおなか100（元気ボーナス）＆なかよし+35。", "ko": "푸짐한 2단 목제 도시락! 즉시 포만감 100(활력 버프) 회복 및 애정 +35.", "de": "Füllt Sättigung sofort auf 100 (Energie-Bonus) und gibt +35 XP.", "fr": "Restaure la satiété à 100 (bonus actif) et offre +35 XP d''affection.", "es": "Llena la saciedad a 100 al instante y otorga +35 XP de cariño.", "zh": "丰盛双层木盒便当！使用后饱腹直满 100（开启元气加成）并 +35 亲密经验。"}'::jsonb, 'stk_item_energy_bento', 55, 41, false, true, true, 5, 14, '{}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('item_gacha_voucher', 'consumable', '{"en": "Golden Gacha Token", "ja": "黄金ガチャコイン", "ko": "황금 가챠 코인", "de": "Goldene Gacha-Münze", "fr": "Jeton Gacha doré", "es": "Ficha Gacha dorada", "zh": "黄金扭蛋纪念币"}'::jsonb, '{"en": "Discounted brass capsule token good for 1 free spin at the Mystery Capsule machine.", "ja": "ひみつのカプセルマシンをお得に1回まわせる記念コイン。", "ko": "신비한 캡슐 머신을 할인된 가격으로 1회 무료로 돌리는 기념 코인.", "de": "Vergünstigte Münze für 1 Gratis-Dreh am Gacha-Automaten.", "fr": "Jeton doré offrant 1 tirage gratuit sur la machine Gacha.", "es": "Ficha dorada válida por 1 tirada gratis en la máquina Gacha.", "zh": "比直抽更划算的黄铜企鹅纪念币，可在扭蛋机免费抽取 1 次盲盒。"}'::jsonb, 'stk_item_gacha_voucher', 48, 36, false, true, true, 5, 16, '{}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('item_affection_musicbox', 'consumable', '{"en": "Starlight Music Box", "ja": "星あかりのオルゴール", "ko": "별빛 태엽 오르골", "de": "Sternen-Spieluhr", "fr": "Boîte à musique étoilée", "es": "Caja musical estelar", "zh": "星光八音盒"}'::jsonb, '{"en": "Wind up a gentle lullaby chime for your penguin to instantly earn +45 Bond XP.", "ja": "やさしい子守唄を奏でて、ペンギンとのなかよしXPをすぐに+45。", "ko": "다정한 자장가 멜로디를 들려주고 즉시 친밀도 XP를 +45 높입니다.", "de": "Spielt eine sanfte Melodie und schenkt sofort +45 Vertrauens-XP.", "fr": "Joue une douce mélodie pour gagner instantanément +45 XP.", "es": "Toca una dulce melodía para ganar +45 XP de cariño al instante.", "zh": "拧动发条为小企鹅奏响温柔星夜曲，立即增加 +45 亲密经验。"}'::jsonb, 'stk_item_affection_musicbox', 65, 49, false, true, true, 3, 18, '{}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('bundle_artist_pip', 'bundle', '{"en": "Little Artist Outfit Set", "ja": "ちいさな画家コーデ箱", "ko": "꼬마 화가 코디 세트", "de": "Kleiner-Künstler-Set", "fr": "Coffret Petit Artiste", "es": "Set Pequeño Artista", "zh": "小画家装扮礼盒"}'::jsonb, '{"en": "3-piece wardrobe bundle: Caramel Artist Beret, Toggle Knit Cardigan & Tiny Sketch Pencil.", "ja": "画家ベレー帽・木ボタンカーディガン・ミニ色鉛筆のきせかえ3点箱。", "ko": "화가 베레모·떡볶이 단추 가디건·미니 색연필 의상 3종 선물상자.", "de": "3-teiliges Outfit: Baskenmütze, Knebel-Strickjacke & Zeichenstift.", "fr": "3 tenues : béret caramel, cardigan torsadé et petit crayon.", "es": "Conjunto de 3 prendas: boina, cárdigan tejido y lápiz.", "zh": "一次集齐焦糖画家贝雷帽、牛角扣粗针开衫与迷你小铅笔 3 件套。"}'::jsonb, 'stk_bundle_artist_pip', 360, 259, false, true, false, 1, 330, '{"item_ids":["outfit_head_beret","outfit_body_cardigan","outfit_hand_pencil"],"theme_tag":"artist"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('bundle_explorer_pip', 'bundle', '{"en": "Polar Photographer Set", "ja": "極地カメラマン袋", "ko": "극지 사진가 세트", "de": "Polar-Fotografen-Set", "fr": "Pack Photographe Polaire", "es": "Set Fotógrafo Polar", "zh": "极地摄影师礼盒"}'::jsonb, '{"en": "3-piece wardrobe bundle: Fluffy Cream Earmuffs, Mini Vintage Camera & Corduroy Overalls.", "ja": "もこもこ耳あて・ミニフィルムカメラ・コーデュロイつなぎの3点セット。", "ko": "폭신 귀마개·미니 필름 카메라·코듀로이 멜빵바지 의상 3종 세트.", "de": "3-teiliges Outfit: Ohrenschützer, Retro-Kamera & Cord-Latzhose.", "fr": "3 tenues : cache-oreilles, mini appareil photo et salopette.", "es": "Conjunto de 3 prendas: orejeras, cámara retro y peto.", "zh": "一次集齐奶油羊羔绒耳罩、复古胶片小相机与橡果灯芯绒背带裤。"}'::jsonb, 'stk_bundle_explorer_pip', 390, 285, false, true, false, 1, 332, '{"item_ids":["outfit_head_earmuffs","outfit_neck_camera","outfit_body_overalls"],"theme_tag":"explorer"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;
insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json) values ('bundle_afternoon_tea', 'bundle', '{"en": "Cozy Tea Picnic Basket", "ja": "午後のお茶ピクニック籠", "ko": "오후의 티타임 바구니", "de": "Teepicknick-Korb", "fr": "Panier Goûter Cosy", "es": "Cesta de Merienda", "zh": "冬日下午茶礼篮"}'::jsonb, '{"en": "Treats basket: Matcha Latte, Snowy Strawberry Cake, Honey Pancakes & Caramel Pudding!", "ja": "抹茶ラテ・粉雪いちごケーキ・パンケーキ・プリンの贅沢おやつ4点籠。", "ko": "말차 라떼·딸기 케이크·허니 팬케이크·카라멜 푸딩 간식 4종 바구니!", "de": "Leckerli-Korb mit Matcha, Erdbeerkuchen, Pfannkuchen & Pudding!", "fr": "Panier gourmand : matcha, fraisier, pancakes au miel et flan !", "es": "Cesta con matcha latte, pastel de fresa, tortitas y flan.", "zh": "装满宇治抹茶拿铁、雪顶草莓蛋糕、蜂蜜松饼与昭和布丁 4 款点心！"}'::jsonb, 'stk_bundle_afternoon_tea', 85, 64, false, true, true, 10, 335, '{"item_ids":["food_matcha_latte","food_strawberry_cake","food_honey_pancake","food_caramel_pudding"],"theme_tag":"tea"}') on conflict (id) do update set kind = excluded.kind, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, asset_key = excluded.asset_key, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, is_available = excluded.is_available, stackable = excluded.stackable, max_owned = excluded.max_owned, sort_order = excluded.sort_order, metadata_json = excluded.metadata_json;

-- ============================================================
-- MIGRATION: 0013_security_and_economy_hardening.sql
-- ============================================================
-- PeelPage 0013: Security & Economy Hardening
-- Covers:
-- 1. Restore canonical 5-quest pool, harden pro_monthly_gift_item, restore anon RLS on announcements/seasonal_events.
-- 2. Refuse unverified client Pro / lifetime self-elevation in sync_client_pro_status.
-- 3. Block internal reward reasons + strict ref validation/dedup + UTC date_trunc in claim_reward.
-- 4. Expand pull_gacha to 16 items (weight 272 matching PenguinCore) + voucher consumption + gacha_pull_log.
-- 5. Server-side seasonal event point progression in claim_journal_reward + reconciliation & stackable cap fix in claim_event_tier.
-- 6. Stackable bundle unpacking + 0-fish idempotency log (item_purchase_log) in purchase_item.
-- 7. Timed sale pricing + idempotency + 0-fish log in purchase_sticker_pack & gift_sticker_pack.
-- 8. Current UTC month window + idempotency in claim_pro_monthly_perks.
-- 9. Row-locking FOR UPDATE + strict calendar date & UTC window + idempotency in apply_streak_freeze.
-- 10. Allow 'android' + created_at clamping + 4096-byte properties cap in analytics_events / record_analytics_events.
-- 11. Dual-side block flags in friend_block/friend_remove, safe int parse in public_penguin_subset, UTC date_trunc in friend_greet.
-- 12. Enrich service_analytics_overview() (owned_users, total_quantity, total_item_fish_spent, total_gacha_prizes_issued).
-- 13. RevenueCat webhook dedup (revenuecat_webhook_events), out-of-order guard (last_rc_event_ms), aliases & full event lifecycle in service_apply_revenuecat.

-- ============================================================
-- 1. Restore 5-Quest Pool, Harden pro_monthly_gift_item & Anon RLS
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
(
    'quest_definitions',
    '[
      {
        "id": "write_journal",
        "title_i18n": {"en": "Write a journal entry today", "ja": "きょう1ページ書く", "ko": "오늘 일기 1편 쓰기", "de": "Heute einen Eintrag schreiben", "fr": "Écrire une page aujourd''hui", "es": "Escribir una entrada hoy", "zh": "今天写 1 篇日记"},
        "description_i18n": {"en": "Save any journal entry or quick mood check-in today.", "ja": "きょうの日記または10秒気分チェックを保存しよう。", "ko": "오늘 일기나 빠른 기분 기록을 저장하세요.", "de": "Speichere heute einen Eintrag oder Stimmungs-Check-in.", "fr": "Enregistre une page ou une humeur rapide aujourd''hui.", "es": "Guarda una entrada o estado rápido hoy.", "zh": "今天保存任意一篇手账或 10 秒快速打卡。"},
        "trigger_type": "write_journal",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "place_sticker",
        "title_i18n": {"en": "Decorate a page with a sticker", "ja": "ページにステッカーを貼る", "ko": "페이지에 스티커 붙이기", "de": "Seite mit Sticker verzieren", "fr": "Ajouter un sticker sur une page", "es": "Decorar con una pegatina", "zh": "在手账页贴 1 张贴纸"},
        "description_i18n": {"en": "Peel and place at least one sticker on today''s page.", "ja": "きょうのページにステッカーを1枚以上貼ろう。", "ko": "오늘 페이지에 스티커를 1장 이상 붙여보세요.", "de": "Klebe mindestens einen Sticker auf die heutige Seite.", "fr": "Ajoute au moins un sticker sur la page du jour.", "es": "Coloca al menos una pegatina en la página de hoy.", "zh": "在今天的手账页上贴至少 1 张贴纸。"},
        "trigger_type": "place_sticker",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "care_penguin",
        "title_i18n": {"en": "Feed or pet your penguin", "ja": "ペンギンにごはん・なでなで", "ko": "펭귄 돌봐주기", "de": "Pinguin füttern oder streicheln", "fr": "Nourrir ou caresser le pingouin", "es": "Alimentar o acariciar al pingüino", "zh": "喂食或摸摸小企鹅"},
        "description_i18n": {"en": "Visit the cottage to pet or feed your penguin today.", "ja": "小屋でペンギンをなでるかおやつをあげよう。", "ko": "오두막에서 펭귄을 쓰다듬거나 간식을 주세요.", "de": "Streichle oder füttere deinen Pinguin heute im Iglu.", "fr": "Caresse ou nourris ton pingouin au chalet aujourd''hui.", "es": "Acaricia o alimenta a tu pingüino hoy en la cabaña.", "zh": "今天去小屋摸摸或投喂一次小企鹅。"},
        "trigger_type": "care_penguin",
        "target_count": 1,
        "reward_fish": 15,
        "is_active": true
      },
      {
        "id": "mood_checkin",
        "title_i18n": {"en": "Log today''s mood", "ja": "きょうの気分を記録する", "ko": "오늘의 기분 기록하기", "de": "Heutige Stimmung festhalten", "fr": "Noter ton humeur du jour", "es": "Registrar tu estado de ánimo", "zh": "记录今天的心情"},
        "description_i18n": {"en": "Drop a mood sticker into your jar for today.", "ja": "きょうの気分ステッカーを瓶に入れよう。", "ko": "오늘의 기분 스티커를 유리병에 담아보세요.", "de": "Lege heute einen Stimmungssticker ins Glas.", "fr": "Glisse une humeur du jour dans ton bocal.", "es": "Guarda tu estado de ánimo de hoy en el frasco.", "zh": "记录今天的心情贴纸并投进心情罐。"},
        "trigger_type": "mood_checkin",
        "target_count": 1,
        "reward_fish": 10,
        "is_active": true
      },
      {
        "id": "extra_journal",
        "title_i18n": {"en": "Write a second note today", "ja": "きょう2つ目のメモを書く", "ko": "오늘 두 번째 기록 남기기", "de": "Zweite Notiz heute schreiben", "fr": "Écrire une deuxième note", "es": "Escribir una segunda nota", "zh": "今天再写 1 篇记录"},
        "description_i18n": {"en": "Save 2 journal entries on the same day.", "ja": "同じ日に2つの日記を保存しよう。", "ko": "오늘 하루 동안 기록 2개를 저장하세요.", "de": "Speichere heute 2 Einträge.", "fr": "Enregistre 2 notes aujourd''hui.", "es": "Guarda 2 entradas hoy.", "zh": "同一天内保存 2 篇手账记录。"},
        "trigger_type": "extra_journal",
        "target_count": 2,
        "reward_fish": 15,
        "is_active": true
      }
    ]'::jsonb,
    'Daily quest definitions'
)
on conflict (config_key) do update set
    config_value = excluded.config_value,
    description = excluded.description,
    updated_at = now();

-- Prevent bypassing claim_pro_monthly_perks via direct purchase_item('pro_monthly_gift_item', ...)
-- while keeping item metadata readable by anon and authenticated clients.
update public.shop_items
set is_available = false
where id = 'pro_monthly_gift_item';

grant select on public.shop_items, public.announcements, public.seasonal_events to anon, authenticated;

drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
    for select to anon, authenticated
    using (is_available = true or left(id, 6) = 'gacha_' or id = 'pro_monthly_gift_item');

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
    for select to anon, authenticated
    using (
        is_active = true
        and starts_at <= now()
        and (ends_at is null or ends_at > now())
    );

drop policy if exists seasonal_events_read_active on public.seasonal_events;
create policy seasonal_events_read_active on public.seasonal_events
    for select to anon, authenticated
    using (
        is_active = true
        and available_from <= now()
        and available_until >= now()
    );

-- ============================================================
-- 2. Harden sync_client_pro_status (Zero Unverified Client Elevation)
-- ============================================================
create or replace function public.sync_client_pro_status(
    p_is_pro boolean,
    p_is_lifetime boolean default false,
    p_expires_at timestamptz default null,
    p_product_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_is_pro_active boolean;
    v_requested_lifetime boolean;
    v_requested_elevation boolean;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_lifetime_now := v_profile.is_pro = true
        and coalesce(v_profile.pro_source, '') <> 'admin_grant'
        and (coalesce(v_profile.pro_source, '') = 'lifetime' or v_profile.pro_expires_at is null);

    if v_is_lifetime_now then
        if v_profile.pro_source is distinct from 'lifetime' or v_profile.pro_expires_at is not null then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = v_user_id
            returning * into v_profile;
        end if;
        return jsonb_build_object(
            'status', 'protected_lifetime',
            'is_pro', true,
            'pro_source', 'lifetime',
            'pro_expires_at', null
        );
    end if;

    -- Clean up already-expired subscriptions without trusting client elevation requests.
    if v_profile.is_pro = true
       and coalesce(v_profile.pro_source, '') = 'subscription'
       and v_profile.pro_expires_at is not null
       and v_profile.pro_expires_at <= now() then
        update public.user_profiles
        set is_pro = false,
            pro_source = 'none'
        where id = v_user_id
        returning * into v_profile;
    end if;

    v_is_pro_active := v_profile.is_pro = true
        and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    v_requested_lifetime := coalesce(p_is_lifetime, false) = true
        or coalesce(p_product_id, '') = 'peelpage.pro.lifetime';

    v_requested_elevation := v_requested_lifetime
        or (
            coalesce(p_is_pro, false) = true
            and (
                not v_is_pro_active
                or (
                    p_expires_at is not null
                    and v_profile.pro_expires_at is not null
                    and p_expires_at > v_profile.pro_expires_at
                )
            )
        );

    -- Authenticated clients can never self-grant lifetime or elevate Pro without verified
    -- server-side webhooks (service_apply_revenuecat) or admin grants (service_grant_pro).
    return jsonb_build_object(
        'status', case when v_requested_elevation then 'server_verification_required' else 'server_authoritative' end,
        'is_pro', v_is_pro_active,
        'pro_source', v_profile.pro_source,
        'pro_expires_at', v_profile.pro_expires_at
    );
end;
$$;

revoke all on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) from public, anon, authenticated;
grant execute on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) to authenticated;

-- ============================================================
-- 2B. Harden apply_fish_delta (User-Scoped Idempotency Conflict Guard)
-- ============================================================
create or replace function public.apply_fish_delta(
    p_user_id uuid,
    p_delta integer,
    p_reason text,
    p_idempotency_key text,
    p_ref_id text,
    p_note text default null
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    v_balance integer;
    v_existing_user uuid;
    v_existing_balance integer;
begin
    select user_id, balance_after
      into v_existing_user, v_existing_balance
    from public.fish_ledger
    where idempotency_key = p_idempotency_key;
    if found then
        if v_existing_user <> p_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return v_existing_balance;
    end if;

    if p_delta = 0 then
        select fish_balance into v_balance from public.user_profiles where id = p_user_id;
        return coalesce(v_balance, 0);
    end if;

    begin
        update public.user_profiles
        set fish_balance = fish_balance + p_delta
        where id = p_user_id
          and fish_balance + p_delta >= 0
        returning fish_balance into v_balance;

        if not found then
            raise exception 'INSUFFICIENT_FISH';
        end if;

        insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, note)
        values (p_user_id, p_delta, v_balance, p_reason, p_ref_id, p_idempotency_key, p_note);
    exception when unique_violation then
        select user_id, balance_after
          into v_existing_user, v_existing_balance
        from public.fish_ledger
        where idempotency_key = p_idempotency_key;
        if found and v_existing_user = p_user_id then
            return v_existing_balance;
        end if;
        raise exception 'IDEMPOTENCY_CONFLICT';
    end;

    return v_balance;
end;
$$;

revoke all on function public.apply_fish_delta(uuid, integer, text, text, text, text) from public, anon, authenticated;

-- ============================================================
-- 3. Harden claim_reward (Allowlist, Internal Blocking, Ref Validation & Dedup, UTC)
-- ============================================================
create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_reason text := lower(btrim(coalesce(p_reason, ''), E' \t\n\r\f\v'));
    v_canonical_reason text;
    v_ref_id text := nullif(btrim(coalesce(p_ref_id, ''), E' \t\n\r\f\v'), '');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_user_id uuid;
    v_rules jsonb;
    v_rule jsonb;
    v_defs jsonb;
    v_today_utc date;
    v_today_utc_text text;
    v_quest_day text;
    v_quest_date date;
    v_quest_id text;
    v_canonical_quest_ref text;
    v_custom_fish integer;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_reason) < 2
       or length(v_idem_key) < 4
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    -- Block direct client invocation of server-internal reward reasons (case-insensitive).
    if v_reason in (
        'gacha_refund',
        'seasonal_event',
        'friend_greeting',
        'penguin_level_gift',
        'penguin_level_gift_double',
        'welcome_gift',
        'journal_reward',
        'streak_bonus',
        'announcement_gift',
        'admin_adjust'
    ) then
        raise exception 'INTERNAL_REWARD_REASON';
    end if;

    if coalesce(p_reason, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    -- Explicit allowlist of client-callable reward reasons.
    if v_reason not in (
        'quest',
        'achievement',
        'adventure_return',
        'adventure_reward',
        'mood_jar',
        'return_gift',
        'penguin_energized_bonus',
        'ad_fish_topup'
    ) then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_canonical_reason := case
        when v_reason = 'adventure_reward' then 'adventure_return'
        else v_reason
    end;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- User-scoped idempotency replay check.
    select user_id into v_existing_user_id
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    -- Reason-specific reference validation & deduplication.
    if v_canonical_reason = 'adventure_return' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type in ('adventure_return', 'adventure_reward')
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    elsif v_canonical_reason = 'mood_jar' then
        if v_ref_id is null
           or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]'
           or v_ref_id !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' then
            raise exception 'BAD_MONTH';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'mood_jar'
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    elsif v_canonical_reason = 'achievement' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'INVALID_ACHIEVEMENT';
        end if;
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'achievement_definitions';

        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_ref_id
          and coalesce((elem->>'is_active')::boolean, true) = true
        limit 1;

        if v_custom_fish is null or v_custom_fish <= 0 then
            raise exception 'INVALID_ACHIEVEMENT';
        end if;

        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'achievement'
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    elsif v_canonical_reason = 'quest' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'INVALID_QUEST';
        end if;

        v_today_utc := (now() at time zone 'UTC')::date;
        v_today_utc_text := to_char(v_today_utc, 'YYYY-MM-DD');

        if v_ref_id ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}:[a-z0-9_]+$' then
            v_quest_day := left(v_ref_id, 10);
            begin
                v_quest_date := v_quest_day::date;
            exception when others then
                raise exception 'INVALID_QUEST';
            end;
            if to_char(v_quest_date, 'YYYY-MM-DD') <> v_quest_day then
                raise exception 'INVALID_QUEST';
            end if;
            if v_quest_date < v_today_utc - 14 or v_quest_date > v_today_utc + 1 then
                raise exception 'INVALID_QUEST';
            end if;
            v_quest_id := substring(v_ref_id from 12);
        elsif v_ref_id ~ '^[a-z0-9_]+$' then
            v_quest_day := v_today_utc_text;
            v_quest_id := v_ref_id;
        else
            raise exception 'INVALID_QUEST';
        end if;

        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'quest_definitions';

        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_quest_id
          and coalesce((elem->>'is_active')::boolean, true) = true
        limit 1;

        if v_custom_fish is null or v_custom_fish <= 0 then
            raise exception 'INVALID_QUEST';
        end if;

        v_canonical_quest_ref := v_quest_day || ':' || v_quest_id;

        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'quest'
              and (
                  ref_id = v_canonical_quest_ref
                  or (
                      v_quest_day = v_today_utc_text
                      and created_at >= date_trunc('day', now(), 'UTC')
                      and ref_id = v_quest_id
                  )
              )
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;

        -- Canonicalize stored ref_id so bare and date-prefixed claims deduplicate in both orders.
        v_ref_id := v_canonical_quest_ref;
    else
        if coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->v_canonical_reason;
    if v_rule is null then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_amount := coalesce((v_rule->>'amount')::integer, 0);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);

    if v_canonical_reason in ('quest', 'achievement') and v_custom_fish is not null and v_custom_fish > 0 then
        v_amount := v_custom_fish;
    end if;

    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    -- Explicit UTC day boundary independent of session TimeZone.
    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and (
          reason_type = v_canonical_reason
          or (v_canonical_reason = 'adventure_return' and reason_type = 'adventure_reward')
      )
      and delta > 0
      and created_at >= date_trunc('day', now(), 'UTC');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, v_canonical_reason, v_idem_key, v_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;

-- ============================================================
-- 4. Gacha Pull Log + 16-Item pull_gacha with Voucher Support
-- ============================================================
create table if not exists public.gacha_pull_log (
    idempotency_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    used_voucher boolean not null default false,
    item_id text not null,
    rarity text not null,
    is_duplicate boolean not null default false,
    refund_fish integer not null default 0 check (refund_fish >= 0),
    created_at timestamptz not null default now()
);

create index if not exists idx_gacha_pull_log_user
    on public.gacha_pull_log(user_id, created_at desc);

alter table public.gacha_pull_log enable row level security;

drop policy if exists gacha_pull_log_select_own on public.gacha_pull_log;
create policy gacha_pull_log_select_own on public.gacha_pull_log
    for select to authenticated using (user_id = auth.uid());

grant select on public.gacha_pull_log to authenticated;

-- Drop old 1-arg signature so 1-arg RPC callers resolve cleanly to the 2-arg default function.
drop function if exists public.pull_gacha(text);

create or replace function public.pull_gacha(
    p_idempotency_key text,
    p_use_voucher boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_use_voucher boolean := coalesce(p_use_voucher, false);
    v_profile public.user_profiles%rowtype;
    v_existing_log public.gacha_pull_log%rowtype;
    v_existing_ledger_user uuid;
    v_existing_consume_user uuid;
    v_cost integer := 60;
    v_balance integer;
    v_voucher_remaining integer;
    v_roll integer;
    v_item_id text;
    v_rarity text;
    v_refund integer := 0;
    v_refund_key text;
    v_owned integer := 0;
    v_is_dup boolean := false;
    v_bonus_items text[] := array[]::text[];
    v_bonus_id text;
    v_bonus_stackable boolean;
    v_bonus_max_owned integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- User-scoped replay check in gacha_pull_log (covers both fish and 0-fish voucher pulls).
    select * into v_existing_log
    from public.gacha_pull_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_log.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object(
            'status', 'replay',
            'item_id', v_existing_log.item_id,
            'rarity', v_existing_log.rarity,
            'is_duplicate', v_existing_log.is_duplicate,
            'refund_fish', v_existing_log.refund_fish,
            'used_voucher', v_existing_log.used_voucher,
            'fish_balance', v_profile.fish_balance
        );
    end if;

    -- Legacy fish_ledger replay check for pulls recorded prior to migration 0013.
    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if v_use_voucher then
        select user_id into v_existing_consume_user
        from public.item_consumption_log
        where idempotency_key = 'gacha_voucher:' || v_idem_key;

        if found then
            if v_existing_consume_user <> v_user_id then
                raise exception 'IDEMPOTENCY_CONFLICT';
            end if;
            return jsonb_build_object('status', 'replay', 'used_voucher', true, 'fish_balance', v_profile.fish_balance);
        end if;

        update public.user_items
        set quantity = quantity - 1
        where user_id = v_user_id
          and item_id = 'item_gacha_voucher'
          and quantity >= 1
        returning quantity into v_voucher_remaining;

        if not found then
            raise exception 'INSUFFICIENT_ITEMS';
        end if;

        insert into public.item_consumption_log (
            idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id
        ) values (
            'gacha_voucher:' || v_idem_key, v_user_id, 'item_gacha_voucher', 1, v_voucher_remaining, 'gacha_antarctic_box'
        )
        on conflict (idempotency_key) do nothing;
        if not found then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;

        v_balance := v_profile.fish_balance;
    else
        v_balance := public.apply_fish_delta(
            v_user_id, -v_cost, 'gacha_pull', v_idem_key, 'gacha_antarctic_box', 'gacha'
        );
    end if;

    -- Weighted roll across all 16 prizes, total weight = 272 (matching PenguinCore.GachaEngine.defaultPool):
    -- Original 8 (145): 30+30+30 + 15+15+15 + 5+5
    -- 0012 8    (127): 25+25+25 + 14+14+14 + 5+5
    v_roll := floor(random() * 272)::integer;
    if v_roll < 30 then
        v_item_id := 'gacha_aurora_seal'; v_rarity := 'common';
        v_bonus_items := array['decor_shelf_jar'];
    elsif v_roll < 60 then
        v_item_id := 'gacha_ice_tea'; v_rarity := 'common';
        v_bonus_items := array['food_cocoa'];
    elsif v_roll < 90 then
        v_item_id := 'gacha_snow_globe'; v_rarity := 'common';
        v_bonus_items := array['item_aurora_snow_charm'];
    elsif v_roll < 105 then
        v_item_id := 'gacha_polaroid_aurora'; v_rarity := 'rare';
        v_bonus_items := array['decor_wallpaper_aurora'];
    elsif v_roll < 120 then
        v_item_id := 'gacha_knit_hat'; v_rarity := 'rare';
        v_bonus_items := array['outfit_head_beanie'];
    elsif v_roll < 135 then
        v_item_id := 'gacha_star_lantern'; v_rarity := 'rare';
        v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
    elsif v_roll < 140 then
        v_item_id := 'gacha_crown_penguin'; v_rarity := 'epic';
        v_bonus_items := array['outfit_aura_star'];
    elsif v_roll < 145 then
        v_item_id := 'gacha_crystal_igloo'; v_rarity := 'epic';
        v_bonus_items := array['decor_window_arch'];
    elsif v_roll < 170 then
        v_item_id := 'gacha_igloo_teapot'; v_rarity := 'common';
        v_bonus_items := array['decor_shelf_books'];
    elsif v_roll < 195 then
        v_item_id := 'gacha_aurora_muffin'; v_rarity := 'common';
        v_bonus_items := array['food_berry_tart'];
    elsif v_roll < 220 then
        v_item_id := 'gacha_wooden_sled'; v_rarity := 'common';
        v_bonus_items := array['decor_rug_cream'];
    elsif v_roll < 234 then
        v_item_id := 'gacha_message_bottle'; v_rarity := 'rare';
        v_bonus_items := array['decor_keepsake_gramophone'];
    elsif v_roll < 248 then
        v_item_id := 'gacha_sailor_collar'; v_rarity := 'rare';
        v_bonus_items := array['outfit_neck_bowtie'];
    elsif v_roll < 262 then
        v_item_id := 'gacha_music_carousel'; v_rarity := 'rare';
        v_bonus_items := array['decor_lamp_lantern'];
    elsif v_roll < 267 then
        v_item_id := 'gacha_celestial_orrery'; v_rarity := 'epic';
        v_bonus_items := array['decor_desk_walnut'];
    else
        v_item_id := 'gacha_aurora_wings'; v_rarity := 'epic';
        v_bonus_items := array['outfit_aura_petals'];
    end if;

    select coalesce(quantity, 0) into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id;

    if coalesce(v_owned, 0) > 0 then
        v_is_dup := true;
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_refund_key := 'gacha_refund:' || v_user_id::text || ':' || v_idem_key;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', v_refund_key, v_item_id, 'duplicate'
        );
    else
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(1, public.user_items.quantity);

        foreach v_bonus_id in array v_bonus_items loop
            select stackable, max_owned into v_bonus_stackable, v_bonus_max_owned
            from public.shop_items
            where id = v_bonus_id;

            if found then
                insert into public.user_items (user_id, item_id, quantity)
                values (v_user_id, v_bonus_id, 1)
                on conflict (user_id, item_id) do update
                    set quantity = case
                        when v_bonus_stackable then
                            case
                                when v_bonus_max_owned is not null
                                then greatest(public.user_items.quantity, least(v_bonus_max_owned, public.user_items.quantity + 1))
                                else public.user_items.quantity + 1
                            end
                        else greatest(1, public.user_items.quantity)
                    end;
            end if;
        end loop;

        if v_item_id = 'gacha_polaroid_aurora' and exists (
            select 1 from public.sticker_packs where id = 'a1000000-0000-4000-8000-000000000006'::uuid
        ) then
            insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
            values (v_user_id, 'a1000000-0000-4000-8000-000000000006'::uuid, 'gacha', 0)
            on conflict (user_id, pack_id) do nothing;
        end if;
    end if;

    insert into public.gacha_pull_log (
        idempotency_key, user_id, used_voucher, item_id, rarity, is_duplicate, refund_fish
    ) values (
        v_idem_key, v_user_id, v_use_voucher, v_item_id, v_rarity, v_is_dup, v_refund
    )
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    return jsonb_build_object(
        'status', 'pulled',
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'used_voucher', v_use_voucher,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.pull_gacha(text, boolean) from public, anon, authenticated;
grant execute on function public.pull_gacha(text, boolean) to authenticated;

-- ============================================================
-- 5. Event Point Progression (claim_journal_reward + claim_event_tier)
-- ============================================================
create or replace function public.claim_journal_reward(
    p_date_key text,
    p_entry_id text,
    p_streak_days integer default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_date_key text := btrim(coalesce(p_date_key, ''), E' \t\n\r\f\v');
    v_entry_id text := btrim(coalesce(p_entry_id, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_date date;
    v_today_utc date;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_count integer;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_existing_journal_user uuid;
    v_legacy_streak_key text;
    v_streak_key text;
    v_computed_streak integer := 0;
    v_cursor date;
    v_steps integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_date_key is null
       or p_date_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_date_key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       or p_entry_id is null
       or p_entry_id ~ E'[\\x00-\\x1f\\x7f]'
       or length(v_entry_id) < 4 then
        raise exception 'BAD_DATE';
    end if;

    begin
        v_date := v_date_key::date;
    exception when others then
        raise exception 'BAD_DATE';
    end;
    if to_char(v_date, 'YYYY-MM-DD') <> v_date_key then
        raise exception 'BAD_DATE';
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    if v_date > v_today_utc + 1 then
        raise exception 'BAD_DATE';
    end if;
    if v_date < v_today_utc - 14 then
        raise exception 'REWARD_EXPIRED';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_rules := public.economy_rules();
    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.25) else 1 end;

    v_journal_key := 'journal:' || v_date_key || ':' || v_entry_id;
    select user_id into v_existing_journal_user
    from public.fish_ledger
    where idempotency_key = v_journal_key;

    if found and v_existing_journal_user <> v_user_id then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    if not found then
        select count(*), coalesce(sum(delta), 0)
          into v_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || v_date_key;

        v_base := case when v_count = 0
            then coalesce((v_rules->>'daily_first_journal_fish')::int, 30)
            else coalesce((v_rules->>'extra_journal_fish')::int, 10) end;
        v_scaled := round(v_base * v_multiplier);
        v_room := greatest(0, coalesce((v_rules->>'daily_journal_fish_cap')::int, 60) - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || v_date_key, null
            );
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));

            -- Server-authoritative seasonal event progression: +20 points per newly rewarded journal entry.
            insert into public.user_event_progress (user_id, event_id, points)
            select v_user_id, e.id, 20
            from public.seasonal_events e
            where e.is_active = true
              and now() between e.available_from and e.available_until
            on conflict (user_id, event_id) do update
                set points = public.user_event_progress.points + 20;
        end if;
    else
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    end if;

    -- Compute streak directly from server ledger (day: refs) + streak_freezes.
    v_cursor := v_date;
    while v_steps < 3650 loop
        exit when not exists (
            select 1
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward'
              and ref_id = 'day:' || to_char(v_cursor, 'YYYY-MM-DD')
            union all
            select 1
            from public.streak_freezes
            where user_id = v_user_id
              and day_key = to_char(v_cursor, 'YYYY-MM-DD')
        );
        v_computed_streak := v_computed_streak + 1;
        v_cursor := v_cursor - 1;
        v_steps := v_steps + 1;
    end loop;

    if v_computed_streak > 0 and v_computed_streak % 7 = 0 then
        v_legacy_streak_key := 'streak7:' || v_date_key || ':' || v_computed_streak::text;
        v_streak_key := 'streak7:' || v_user_id::text || ':' || v_date_key || ':' || v_computed_streak::text;
        if not exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and idempotency_key in (v_streak_key, v_legacy_streak_key)
        ) then
            v_fish := coalesce((v_rules->>'streak_7_bonus_fish')::int, 100);
            if v_fish > 0 then
                v_balance := public.apply_fish_delta(
                    v_user_id, v_fish, 'streak_bonus', v_streak_key, 'streak:' || v_computed_streak::text, null
                );
                v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                    'delta', v_fish, 'reason_type', 'streak_bonus', 'idempotency_key', v_streak_key, 'balance', v_balance
                ));
            end if;
        end if;
    end if;

    select fish_balance into v_balance from public.user_profiles where id = v_user_id;
    return jsonb_build_object(
        'grants', v_grants,
        'fish_balance', v_balance,
        'computed_streak', v_computed_streak
    );
end;
$$;

revoke all on function public.claim_journal_reward(text, text, integer) from public, anon, authenticated;
grant execute on function public.claim_journal_reward(text, text, integer) to authenticated;

create or replace function public.claim_event_tier(
    p_event_id text,
    p_tier integer,
    p_track text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_event_id text := btrim(coalesce(p_event_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_ledger_user uuid;
    v_event public.seasonal_events%rowtype;
    v_progress public.user_event_progress%rowtype;
    v_ledger_points integer := 0;
    v_tier_obj jsonb;
    v_points_req integer;
    v_fish integer := 0;
    v_item_id text;
    v_item_stackable boolean;
    v_item_max_owned integer;
    v_is_pro boolean;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_event_id is null
       or p_event_id ~ E'[\\x00-\\x1f\\x7f]'
       or v_event_id = ''
       or p_tier is null
       or p_track is null
       or p_track not in ('free', 'pro')
       or length(v_idem_key) < 4
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_event
    from public.seasonal_events
    where id = v_event_id
      and is_active = true
      and now() between available_from and available_until;

    if not found then
        raise exception 'EVENT_NOT_ACTIVE';
    end if;

    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if p_track = 'pro' and not v_is_pro then
        raise exception 'PRO_REQUIRED';
    end if;

    select elem into v_tier_obj
    from jsonb_array_elements(v_event.tiers) as elem
    where (elem->>'tier')::integer = p_tier
    limit 1;

    if v_tier_obj is null then
        raise exception 'TIER_NOT_FOUND';
    end if;

    -- Reconcile/floor points from authoritative journal_reward rows inside the event window (20 pts each).
    select (count(*) * 20)::integer into v_ledger_points
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = 'journal_reward'
      and created_at >= v_event.available_from
      and created_at <= v_event.available_until;

    insert into public.user_event_progress (user_id, event_id, points)
    values (v_user_id, v_event_id, coalesce(v_ledger_points, 0))
    on conflict (user_id, event_id) do update
        set points = greatest(public.user_event_progress.points, excluded.points);

    select * into v_progress
    from public.user_event_progress
    where user_id = v_user_id and event_id = v_event_id
    for update;

    v_points_req := coalesce((v_tier_obj->>'points_required')::integer, 0);
    if v_progress.points < v_points_req then
        raise exception 'INSUFFICIENT_EVENT_POINTS';
    end if;

    if p_track = 'free' then
        if p_tier = any(v_progress.claimed_free_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'free_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'free_reward_item_id';
        update public.user_event_progress
        set claimed_free_tiers = array_append(claimed_free_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    elsif p_track = 'pro' then
        if p_tier = any(v_progress.claimed_pro_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'pro_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'pro_reward_item_id';
        update public.user_event_progress
        set claimed_pro_tiers = array_append(claimed_pro_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    else
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, 'seasonal_event', v_idem_key, v_event_id || ':' || p_track || ':' || p_tier, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_item_id is not null and v_item_id <> '' then
        select stackable, max_owned into v_item_stackable, v_item_max_owned
        from public.shop_items
        where id = v_item_id;

        if found then
            insert into public.user_items (user_id, item_id, quantity)
            values (v_user_id, v_item_id, 1)
            on conflict (user_id, item_id) do update
                set quantity = case
                    when v_item_stackable then
                        case
                            when v_item_max_owned is not null
                            then greatest(public.user_items.quantity, least(v_item_max_owned, public.user_items.quantity + 1))
                            else public.user_items.quantity + 1
                        end
                    else greatest(1, public.user_items.quantity)
                end;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'delta', v_fish,
        'item_id', v_item_id,
        'points', v_progress.points,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_event_tier(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.claim_event_tier(text, integer, text, text) to authenticated;

-- ============================================================
-- 6. purchase_item (Stackable Bundle Unpacking + 0-Fish Idempotency Log)
-- ============================================================
create table if not exists public.item_purchase_log (
    idempotency_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    item_id text not null,
    quantity integer not null check (quantity >= 1),
    paid_fish integer not null default 0 check (paid_fish >= 0),
    acquired_via text not null default '',
    created_at timestamptz not null default now()
);

create index if not exists idx_item_purchase_log_user
    on public.item_purchase_log(user_id, created_at desc);

alter table public.item_purchase_log enable row level security;

drop policy if exists item_purchase_log_select_own on public.item_purchase_log;
create policy item_purchase_log_select_own on public.item_purchase_log
    for select to authenticated using (user_id = auth.uid());

grant select on public.item_purchase_log to authenticated;

create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item_id text := btrim(coalesce(p_item_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_log public.item_purchase_log%rowtype;
    v_existing_ledger_user uuid;
    v_item public.shop_items%rowtype;
    v_child_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
    v_meta jsonb;
    v_child_id text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 or p_quantity > 999 then
        raise exception 'INVALID_QUANTITY';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    if v_item_id = '' or coalesce(p_item_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- User-scoped replay check in item_purchase_log (covers both 0-fish and paid purchases).
    select * into v_existing_log
    from public.item_purchase_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_log.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    -- Legacy fish_ledger replay check.
    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item
    from public.shop_items
    where id = v_item_id and is_available = true;

    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        if v_item.kind = 'bundle' then
            begin
                v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
            exception when others then
                v_meta := '{}'::jsonb;
            end;
            if jsonb_typeof(v_meta->'item_ids') = 'array' then
                for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                    select * into v_child_item from public.shop_items where id = v_child_id;
                    if found and not v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end loop;
            end if;
        end if;
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', v_idem_key, v_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.item_purchase_log (
        idempotency_key, user_id, item_id, quantity, paid_fish, acquired_via
    ) values (
        v_idem_key, v_user_id, v_item_id, p_quantity, v_total_price, v_acquired_via
    )
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, v_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    if v_item.kind = 'bundle' then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select * into v_child_item from public.shop_items where id = v_child_id;
                if found then
                    if v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (
                            v_user_id,
                            v_child_id,
                            case
                                when v_child_item.max_owned is not null
                                then least(v_child_item.max_owned, p_quantity)
                                else p_quantity
                            end
                        )
                        on conflict (user_id, item_id) do update
                            set quantity = case
                                when v_child_item.max_owned is not null
                                then greatest(public.user_items.quantity, least(v_child_item.max_owned, public.user_items.quantity + p_quantity))
                                else public.user_items.quantity + p_quantity
                            end;
                    else
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end if;
            end loop;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
grant execute on function public.purchase_item(text, integer, text) to authenticated;

-- ============================================================
-- 7. Sticker Pack Purchase & Gift (Timed Sales + Idempotency + 0-Fish Log)
-- ============================================================
create table if not exists public.sticker_pack_purchase_log (
    idempotency_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    pack_id uuid not null references public.sticker_packs(id) on delete restrict,
    paid_fish integer not null default 0 check (paid_fish >= 0),
    acquired_via text not null default '',
    created_at timestamptz not null default now()
);

create index if not exists idx_sticker_pack_purchase_log_user
    on public.sticker_pack_purchase_log(user_id, created_at desc);

alter table public.sticker_pack_purchase_log enable row level security;

drop policy if exists sticker_pack_purchase_log_select_own on public.sticker_pack_purchase_log;
create policy sticker_pack_purchase_log_select_own on public.sticker_pack_purchase_log
    for select to authenticated using (user_id = auth.uid());

grant select on public.sticker_pack_purchase_log to authenticated;

create or replace function public.purchase_sticker_pack(
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_log public.sticker_pack_purchase_log%rowtype;
    v_existing_ledger_user uuid;
    v_pack public.sticker_packs%rowtype;
    v_is_pro_active boolean;
    v_base_price integer;
    v_final_price integer;
    v_acquired_via text;
    v_new_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_existing_log
    from public.sticker_pack_purchase_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_log.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (select 1 from public.user_inventory where user_id = v_user_id and pack_id = p_pack_id) then
        return jsonb_build_object('status', 'already_owned', 'fish_balance', v_profile.fish_balance);
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_price := greatest(0, case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end);

    if v_pack.sale_price_fish is not null
       and (v_pack.sale_until is null or v_pack.sale_until > now())
       and v_pack.sale_price_fish < v_base_price then
        v_final_price := v_pack.sale_price_fish;
        v_acquired_via := case
            when v_final_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_final_price := v_base_price;
        if v_is_pro_active then
            v_acquired_via := case when v_final_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_final_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_final_price, 'shop_purchase', v_idem_key, p_pack_id::text, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.sticker_pack_purchase_log (
        idempotency_key, user_id, pack_id, paid_fish, acquired_via
    ) values (
        v_idem_key, v_user_id, p_pack_id, v_final_price, v_acquired_via
    )
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_user_id, p_pack_id, v_acquired_via, v_final_price);

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_final_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance
    );
end;
$$;

revoke all on function public.purchase_sticker_pack(uuid, text) from public, anon, authenticated;
grant execute on function public.purchase_sticker_pack(uuid, text) to authenticated;

create or replace function public.gift_sticker_pack(
    p_friend_display_code text,
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(btrim(coalesce(p_friend_display_code, ''), E' \t\n\r\f\v'));
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_recipient_id uuid;
    v_profile public.user_profiles%rowtype;
    v_recipient public.user_profiles%rowtype;
    v_existing_gift_sender uuid;
    v_existing_ledger_user uuid;
    v_pack public.sticker_packs%rowtype;
    v_low uuid;
    v_high uuid;
    v_is_pro_active boolean;
    v_base_price integer;
    v_final_price integer;
    v_new_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if v_code = '' or coalesce(p_friend_display_code, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select id into v_recipient_id
    from public.user_profiles
    where upper(display_code) = v_code;

    if v_recipient_id is null then
        raise exception 'FRIEND_NOT_FOUND';
    end if;
    if v_recipient_id = v_me then
        raise exception 'CANNOT_GIFT_SELF';
    end if;

    v_low := least(v_me, v_recipient_id);
    v_high := greatest(v_me, v_recipient_id);

    -- Lock sender and recipient rows in deterministic UUID order.
    perform 1 from public.user_profiles where id in (v_low, v_high) order by id for update;

    select * into v_profile from public.user_profiles where id = v_me;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_recipient from public.user_profiles where id = v_recipient_id;
    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    -- User-scoped replay checks across sticker_pack_gifts (handles 0-fish) and fish_ledger.
    select sender_id into v_existing_gift_sender
    from public.sticker_pack_gifts
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_gift_sender <> v_me then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_me then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (
        select 1 from public.user_inventory
        where user_id = v_recipient.id and pack_id = p_pack_id
    ) then
        raise exception 'RECIPIENT_ALREADY_OWNS';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_price := greatest(0, case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end);

    if v_pack.sale_price_fish is not null
       and (v_pack.sale_until is null or v_pack.sale_until > now())
       and v_pack.sale_price_fish < v_base_price then
        v_final_price := v_pack.sale_price_fish;
    else
        v_final_price := v_base_price;
    end if;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_recipient.id, p_pack_id, 'friend_gift', v_final_price);

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_me, -v_final_price, 'gift_sticker_pack', v_idem_key, p_pack_id::text, 'gift:' || v_recipient.display_code
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.sticker_pack_gifts (sender_id, recipient_id, pack_id, paid_fish, idempotency_key)
    values (v_me, v_recipient.id, p_pack_id, v_final_price, v_idem_key)
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    return jsonb_build_object(
        'status', 'gifted',
        'paid_fish', v_final_price,
        'fish_balance', v_new_balance,
        'recipient_display_code', v_recipient.display_code
    );
end;
$$;

revoke all on function public.gift_sticker_pack(text, uuid, text) from public, anon, authenticated;
grant execute on function public.gift_sticker_pack(text, uuid, text) to authenticated;

-- ============================================================
-- 8. Harden claim_pro_monthly_perks (UTC Month Window + Idempotency)
-- ============================================================
alter table public.pro_monthly_claims
    add column if not exists idempotency_key text;

create unique index if not exists idx_pro_monthly_claims_idempotency_key
    on public.pro_monthly_claims(idempotency_key)
    where idempotency_key is not null;

create or replace function public.claim_pro_monthly_perks(
    p_month_key text,
    p_idempotency_key text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_month_key text := btrim(coalesce(p_month_key, ''), E' \t\n\r\f\v');
    v_idem_key text;
    v_current_month text := to_char(now() at time zone 'UTC', 'YYYY-MM');
    v_profile public.user_profiles%rowtype;
    v_existing_claim public.pro_monthly_claims%rowtype;
    v_is_pro_active boolean;
    v_freeze_qty integer := 0;
    v_granted_freeze boolean := false;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_month_key is null
       or p_month_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_month_key !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
       or v_month_key <> v_current_month then
        raise exception 'BAD_MONTH';
    end if;

    if p_idempotency_key is not null then
        v_idem_key := btrim(p_idempotency_key, E' \t\n\r\f\v');
        if length(v_idem_key) < 4 or p_idempotency_key ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_IDEMPOTENCY_KEY';
        end if;
    else
        v_idem_key := null;
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    -- User-scoped idempotency replay protection.
    if v_idem_key is not null then
        select * into v_existing_claim
        from public.pro_monthly_claims
        where idempotency_key = v_idem_key;

        if found then
            if v_existing_claim.user_id <> v_user_id then
                raise exception 'IDEMPOTENCY_CONFLICT';
            end if;
            return jsonb_build_object(
                'status', 'replay',
                'month_key', v_existing_claim.month_key,
                'gift_item_id', 'pro_monthly_gift_item',
                'granted_freeze', false
            );
        end if;
    end if;

    if exists (
        select 1 from public.pro_monthly_claims
        where user_id = v_user_id and month_key = v_month_key
    ) then
        return jsonb_build_object('status', 'already_claimed', 'month_key', v_month_key);
    end if;

    insert into public.pro_monthly_claims (user_id, month_key, idempotency_key)
    values (v_user_id, v_month_key, v_idem_key)
    on conflict (idempotency_key) where idempotency_key is not null do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, 'pro_monthly_gift_item', 1)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + 1;

    select coalesce(quantity, 0) into v_freeze_qty
    from public.user_items
    where user_id = v_user_id and item_id = 'item_streak_freeze';

    if coalesce(v_freeze_qty, 0) < 2 then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, 'item_streak_freeze', 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(public.user_items.quantity, least(2, public.user_items.quantity + 1));
        v_granted_freeze := true;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'month_key', v_month_key,
        'gift_item_id', 'pro_monthly_gift_item',
        'granted_freeze', v_granted_freeze
    );
end;
$$;

revoke all on function public.claim_pro_monthly_perks(text, text) from public, anon, authenticated;
grant execute on function public.claim_pro_monthly_perks(text, text) to authenticated;

-- ============================================================
-- 9. Harden apply_streak_freeze (FOR UPDATE Lock, Calendar & UTC Window, Idempotency)
-- ============================================================
alter table public.streak_freezes
    add column if not exists idempotency_key text;

create unique index if not exists idx_streak_freezes_idempotency_key
    on public.streak_freezes(idempotency_key)
    where idempotency_key is not null;

create or replace function public.apply_streak_freeze(
    p_day_key text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_day_key text := btrim(coalesce(p_day_key, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_day date;
    v_today_utc date;
    v_existing_freeze public.streak_freezes%rowtype;
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;
    if p_day_key is null
       or p_day_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_day_key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
        raise exception 'BAD_DATE';
    end if;

    begin
        v_day := v_day_key::date;
    exception when others then
        raise exception 'BAD_DATE';
    end;
    if to_char(v_day, 'YYYY-MM-DD') <> v_day_key then
        raise exception 'BAD_DATE';
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    if v_day > v_today_utc + 1 or v_day < v_today_utc - 14 then
        raise exception 'BAD_DATE';
    end if;

    -- Lock user profile row first to serialize concurrent freeze requests for this user.
    perform 1 from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_existing_freeze
    from public.streak_freezes
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_freeze.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = 'item_streak_freeze';
        return jsonb_build_object(
            'status', 'replay',
            'day_key', v_existing_freeze.day_key,
            'remaining', coalesce(v_remaining, 0)
        );
    end if;

    if exists (
        select 1 from public.streak_freezes
        where user_id = v_user_id and day_key = v_day_key
    ) then
        select coalesce(quantity, 0) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = 'item_streak_freeze';
        return jsonb_build_object(
            'status', 'already_frozen',
            'day_key', v_day_key,
            'remaining', coalesce(v_remaining, 0)
        );
    end if;

    update public.user_items
    set quantity = quantity - 1
    where user_id = v_user_id
      and item_id = 'item_streak_freeze'
      and quantity >= 1
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.streak_freezes (user_id, day_key, idempotency_key)
    values (v_user_id, v_day_key, v_idem_key)
    on conflict (idempotency_key) where idempotency_key is not null do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    return jsonb_build_object(
        'status', 'frozen',
        'day_key', v_day_key,
        'remaining', v_remaining
    );
end;
$$;

revoke all on function public.apply_streak_freeze(text, text) from public, anon, authenticated;
grant execute on function public.apply_streak_freeze(text, text) to authenticated;

-- ============================================================
-- 10. analytics_events & record_analytics_events (Android, Timestamp Clamping, Properties Cap)
-- ============================================================
do $$
declare
    v_con text;
begin
    for v_con in
        select c.conname
        from pg_constraint c
        where c.conrelid = 'public.analytics_events'::regclass
          and c.contype = 'c'
          and (
              pg_get_constraintdef(c.oid) ilike '%platform%'
              or c.conname = 'analytics_events_properties_size_check'
          )
    loop
        execute format('alter table public.analytics_events drop constraint if exists %I', v_con);
    end loop;
end $$;

alter table public.analytics_events
    add constraint analytics_events_platform_check
    check (platform in ('ios', 'android', 'admin', 'web'));

alter table public.analytics_events
    add constraint analytics_events_properties_size_check
    check (octet_length(properties::text) <= 4096) not valid;

-- Force all client analytics through record_analytics_events() so created_at clamping,
-- PII key stripping, and properties byte bounds cannot be bypassed by direct INSERT.
revoke insert on public.analytics_events from public, anon, authenticated;
drop policy if exists analytics_insert_own on public.analytics_events;

create or replace function public.record_analytics_events(
    p_events jsonb
) returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item jsonb;
    v_name text;
    v_props jsonb;
    v_platform text;
    v_now timestamptz := now();
    v_created_at timestamptz;
    v_inserted integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_events is null or jsonb_typeof(p_events) <> 'array' then
        raise exception 'INVALID_PAYLOAD';
    end if;

    if jsonb_array_length(p_events) > 50 then
        raise exception 'BATCH_TOO_LARGE';
    end if;

    for v_item in select * from jsonb_array_elements(p_events)
    loop
        if v_item is null or jsonb_typeof(v_item) <> 'object' then
            continue;
        end if;

        v_name := btrim(coalesce(v_item->>'event_name', ''), E' \t\n\r\f\v');
        if char_length(v_name) between 1 and 80 and v_name !~ E'[\\x00-\\x1f\\x7f]' then
            v_props := coalesce(v_item->'properties', '{}'::jsonb);
            if jsonb_typeof(v_props) <> 'object' then
                v_props := '{}'::jsonb;
            end if;
            -- Defense-in-depth: strip any keys that could ever hold diary text or media.
            v_props := v_props - array['text', 'body', 'content', 'title', 'diary', 'journal', 'photo', 'note', 'entry', 'mood_text'];

            if octet_length(v_props::text) > 4096 then
                v_props := jsonb_build_object('_truncated', true);
            end if;

            v_platform := case
                when (v_item->>'platform') in ('ios', 'android', 'admin', 'web') then (v_item->>'platform')
                else 'ios'
            end;

            v_created_at := v_now;
            if nullif(btrim(coalesce(v_item->>'created_at', ''), E' \t\n\r\f\v'), '') is not null then
                begin
                    v_created_at := (v_item->>'created_at')::timestamptz;
                exception when others then
                    v_created_at := v_now;
                end;
            end if;
            if v_created_at < v_now - interval '30 days' then
                v_created_at := v_now - interval '30 days';
            elsif v_created_at > v_now + interval '5 minutes' then
                v_created_at := v_now + interval '5 minutes';
            end if;

            insert into public.analytics_events (user_id, event_name, properties, app_version, platform, created_at)
            values (
                v_user_id,
                v_name,
                v_props,
                left(coalesce(v_item->>'app_version', ''), 32),
                v_platform,
                v_created_at
            );
            v_inserted := v_inserted + 1;
        end if;
    end loop;

    return v_inserted;
end;
$$;

revoke all on function public.record_analytics_events(jsonb) from public, anon, authenticated;
grant execute on function public.record_analytics_events(jsonb) to authenticated;

-- ============================================================
-- 11. Social Hardening (friend_block/friend_remove, public_penguin_subset, friend_greet UTC)
-- ============================================================
alter table public.friendships
    add column if not exists blocked_by_low boolean not null default false,
    add column if not exists blocked_by_high boolean not null default false;

update public.friendships
set blocked_by_low = (blocked_by = user_low),
    blocked_by_high = (blocked_by = user_high)
where status = 'blocked'
  and blocked_by_low = false
  and blocked_by_high = false
  and blocked_by is not null;

create or replace function public.public_penguin_subset(p_state jsonb)
returns jsonb
language sql
immutable
as $$
    select jsonb_build_object(
        'name', coalesce(nullif(p_state->>'name', ''), 'Pip'),
        'outfit', coalesce(case when jsonb_typeof(p_state->'outfit') = 'object' then p_state->'outfit' else '{}'::jsonb end, '{}'::jsonb),
        'mood', coalesce(nullif(p_state->>'mood', ''), 'calm'),
        'affectionXP', case
            when p_state is not null
             and jsonb_typeof(p_state) = 'object'
             and (p_state->>'affectionXP') ~ '^[0-9]{1,9}$'
            then (p_state->>'affectionXP')::int
            else 0
        end,
        'room', coalesce(case when jsonb_typeof(p_state->'room') = 'object' then p_state->'room' else '{}'::jsonb end, '{}'::jsonb)
    );
$$;

revoke all on function public.public_penguin_subset(jsonb) from public, anon, authenticated;

create or replace function public.friend_block(
    p_friend_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_low uuid;
    v_high uuid;
    v_is_low boolean;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);
    v_is_low := (v_me = v_low);

    insert into public.friendships (
        user_low, user_high, requester_id, status, blocked_by, blocked_by_low, blocked_by_high
    )
    values (
        v_low, v_high, v_me, 'blocked', v_me, v_is_low, not v_is_low
    )
    on conflict (user_low, user_high) do update
    set status = 'blocked',
        blocked_by = coalesce(public.friendships.blocked_by, v_me),
        blocked_by_low = public.friendships.blocked_by_low or v_is_low,
        blocked_by_high = public.friendships.blocked_by_high or (not v_is_low);

    return jsonb_build_object('status', 'blocked', 'friend_id', p_friend_id);
end;
$$;

revoke all on function public.friend_block(uuid) from public, anon, authenticated;
grant execute on function public.friend_block(uuid) to authenticated;

create or replace function public.friend_remove(
    p_friend_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_low uuid;
    v_high uuid;
    v_existing public.friendships%rowtype;
    v_new_low boolean;
    v_new_high boolean;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    select * into v_existing
    from public.friendships
    where user_low = v_low and user_high = v_high
    for update;

    if not found then
        return jsonb_build_object('status', 'removed', 'friend_id', p_friend_id);
    end if;

    if v_existing.status in ('pending', 'accepted') then
        delete from public.friendships where id = v_existing.id;
        return jsonb_build_object('status', 'removed', 'friend_id', p_friend_id);
    end if;

    -- For blocked rows, callers may only clear their own block flag.
    -- Row is deleted only when neither side maintains a block.
    v_new_low := case when v_me = v_low then false else v_existing.blocked_by_low end;
    v_new_high := case when v_me = v_high then false else v_existing.blocked_by_high end;

    if not v_new_low and not v_new_high then
        if v_existing.blocked_by is null or v_existing.blocked_by = v_me then
            delete from public.friendships where id = v_existing.id;
        end if;
    else
        update public.friendships
        set blocked_by_low = v_new_low,
            blocked_by_high = v_new_high,
            blocked_by = case
                when v_new_low and not v_new_high then user_low
                when v_new_high and not v_new_low then user_high
                else blocked_by
            end
        where id = v_existing.id;
    end if;

    return jsonb_build_object('status', 'removed', 'friend_id', p_friend_id);
end;
$$;

revoke all on function public.friend_remove(uuid) from public, anon, authenticated;
grant execute on function public.friend_remove(uuid) to authenticated;

create or replace function public.friend_greet(
    p_friend_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_ledger_user uuid;
    v_low uuid;
    v_high uuid;
    v_day text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD');
    v_rules jsonb;
    v_amount integer := 5;
    v_cap integer := 15;
    v_earned integer := 0;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_me
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_me then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    if exists (
        select 1 from public.daily_greetings
        where sender_id = v_me and recipient_id = p_friend_id and day_key = v_day
    ) then
        return jsonb_build_object('status', 'already_greeted', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    if v_rules ? 'friend_greeting' then
        v_amount := greatest(0, coalesce((v_rules->'friend_greeting'->>'amount')::int, 5));
        v_cap := greatest(0, coalesce((v_rules->'friend_greeting'->>'daily_cap')::int, 15));
    end if;

    -- Explicit UTC day boundary independent of session TimeZone.
    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_me
      and reason_type = 'friend_greeting'
      and delta > 0
      and created_at >= date_trunc('day', now(), 'UTC');

    insert into public.daily_greetings (sender_id, recipient_id, day_key)
    values (v_me, p_friend_id, v_day);

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_me, v_fish, 'friend_greeting', v_idem_key, p_friend_id::text || ':' || v_day, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object(
        'status', 'greeted',
        'delta', v_fish,
        'fish_balance', v_balance,
        'day_key', v_day
    );
end;
$$;

revoke all on function public.friend_greet(uuid, text) from public, anon, authenticated;
grant execute on function public.friend_greet(uuid, text) to authenticated;

-- ============================================================
-- 12. Enriched service_analytics_overview() (Admin M3 Contract)
-- ============================================================
create or replace function public.service_analytics_overview()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_total_users bigint := 0;
    v_pro_users bigint := 0;
    v_total_fish bigint := 0;
    v_total_pack_purchases bigint := 0;
    v_total_item_purchases bigint := 0;
    v_total_item_fish_spent bigint := 0;
    v_total_gacha_pulls bigint := 0;
    v_total_gacha_prizes_issued bigint := 0;
    v_total_events_7d bigint := 0;
    v_event_counts jsonb := '[]'::jsonb;
    v_ledger_by_reason jsonb := '[]'::jsonb;
    v_pack_sales jsonb := '[]'::jsonb;
    v_item_sales jsonb := '[]'::jsonb;
begin
    perform public.assert_service_role();

    select
        count(*),
        count(*) filter (where is_pro = true and (pro_expires_at is null or pro_expires_at > now())),
        coalesce(sum(fish_balance), 0)
    into v_total_users, v_pro_users, v_total_fish
    from public.user_profiles;

    select count(*)
    into v_total_pack_purchases
    from public.user_inventory;

    select
        count(*)::bigint,
        coalesce(sum(abs(delta)), 0)::bigint
    into v_total_item_purchases, v_total_item_fish_spent
    from public.fish_ledger
    where reason_type = 'item_purchase';

    select
        (select count(*)::bigint from public.fish_ledger where reason_type = 'gacha_pull')
      + (select count(*)::bigint from public.gacha_pull_log where used_voucher = true)
    into v_total_gacha_pulls;

    select coalesce(sum(ui.quantity), 0)::bigint
    into v_total_gacha_prizes_issued
    from public.user_items ui
    left join public.shop_items si on si.id = ui.item_id
    where ui.quantity > 0
      and left(ui.item_id, 6) = 'gacha_'
      and coalesce(si.kind, 'gacha') <> 'gacha';

    select count(*)
    into v_total_events_7d
    from public.analytics_events
    where created_at >= now() - interval '7 days';

    select coalesce(jsonb_agg(jsonb_build_object(
        'event_name', t.event_name,
        'count', t.cnt
    ) order by t.cnt desc), '[]'::jsonb)
    into v_event_counts
    from (
        select event_name, count(*)::bigint as cnt
        from public.analytics_events
        where created_at >= now() - interval '7 days'
        group by event_name
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'reason_type', t.reason_type,
        'total_delta', t.total_delta,
        'tx_count', t.tx_count
    ) order by abs(t.total_delta) desc), '[]'::jsonb)
    into v_ledger_by_reason
    from (
        select
            reason_type,
            coalesce(sum(delta), 0)::bigint as total_delta,
            count(*)::bigint as tx_count
        from public.fish_ledger
        group by reason_type
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'pack_id', t.pack_id::text,
        'count', t.cnt,
        'total_fish', t.total_fish
    ) order by t.cnt desc), '[]'::jsonb)
    into v_pack_sales
    from (
        select
            pack_id,
            count(*)::bigint as cnt,
            coalesce(sum(paid_fish), 0)::bigint as total_fish
        from public.user_inventory
        group by pack_id
    ) t;

    select coalesce(jsonb_agg(jsonb_build_object(
        'item_id', t.item_id,
        'count', t.cnt,
        'total_fish', t.total_fish,
        'owned_users', t.owned_users,
        'total_quantity', t.total_quantity
    ) order by t.total_fish desc, t.cnt desc, t.total_quantity desc, t.item_id asc), '[]'::jsonb)
    into v_item_sales
    from (
        select
            coalesce(p.item_id, o.item_id) as item_id,
            coalesce(p.cnt, 0)::bigint as cnt,
            coalesce(p.total_fish, 0)::bigint as total_fish,
            coalesce(o.owned_users, 0)::bigint as owned_users,
            coalesce(o.total_quantity, 0)::bigint as total_quantity
        from (
            select
                coalesce(ref_id, 'unknown') as item_id,
                count(*)::bigint as cnt,
                coalesce(sum(abs(delta)), 0)::bigint as total_fish
            from public.fish_ledger
            where reason_type = 'item_purchase'
            group by coalesce(ref_id, 'unknown')
        ) p
        full outer join (
            select
                item_id,
                count(*)::bigint as owned_users,
                coalesce(sum(quantity), 0)::bigint as total_quantity
            from public.user_items
            where quantity > 0
            group by item_id
        ) o on o.item_id = p.item_id
    ) t;

    return jsonb_build_object(
        'total_users', v_total_users,
        'pro_users', v_pro_users,
        'total_fish_circulation', v_total_fish,
        'total_pack_purchases', v_total_pack_purchases,
        'total_item_purchases', v_total_item_purchases,
        'total_item_fish_spent', v_total_item_fish_spent,
        'total_gacha_pulls', v_total_gacha_pulls,
        'total_gacha_prizes_issued', v_total_gacha_prizes_issued,
        'total_events_7d', v_total_events_7d,
        'event_counts', v_event_counts,
        'ledger_by_reason', v_ledger_by_reason,
        'pack_sales', v_pack_sales,
        'item_sales', v_item_sales
    );
end;
$$;

revoke all on function public.service_analytics_overview() from public, anon, authenticated;
grant execute on function public.service_analytics_overview() to service_role;

-- ============================================================
-- 13. RevenueCat Webhook Dedup, Ordering Guard & Full Event Lifecycle
-- ============================================================
alter table public.user_profiles
    add column if not exists last_rc_event_ms bigint not null default 0;

create table if not exists public.revenuecat_webhook_events (
    event_id text primary key,
    event_type text not null,
    app_user_id text,
    event_timestamp_ms bigint,
    applied_user_ids uuid[] not null default '{}',
    status text not null default 'applied',
    processed_at timestamptz not null default now()
);

create index if not exists idx_rc_webhook_events_processed_at
    on public.revenuecat_webhook_events(processed_at desc);

alter table public.revenuecat_webhook_events enable row level security;

-- Drop old 4-arg overload so 4-arg callers resolve cleanly to the 9-arg default function.
drop function if exists public.service_apply_revenuecat(text, text, timestamptz, text);

create or replace function public.service_apply_revenuecat(
    p_app_user_id text,
    p_event_type text,
    p_expires_at timestamptz,
    p_product_id text,
    p_event_id text default null,
    p_event_timestamp_ms bigint default null,
    p_aliases text[] default null,
    p_transferred_from text[] default null,
    p_transferred_to text[] default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_event_id text := nullif(btrim(coalesce(p_event_id, ''), E' \t\n\r\f\v'), '');
    v_event_type text := upper(btrim(coalesce(p_event_type, ''), E' \t\n\r\f\v'));
    v_app_user_id text := nullif(btrim(coalesce(p_app_user_id, ''), E' \t\n\r\f\v'), '');
    v_product_id text := btrim(coalesce(p_product_id, ''), E' \t\n\r\f\v');
    v_event_ms bigint := case
        when p_event_timestamp_ms is not null and p_event_timestamp_ms > 0 then p_event_timestamp_ms
        else 0
    end;
    v_candidates text[];
    v_from_ids text[];
    v_to_ids text[];
    v_profile public.user_profiles%rowtype;
    v_row public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_has_active_admin_grant boolean;
    v_incoming_lifetime boolean;
    v_revoked_rc_source boolean := false;
    v_stale_source_skipped boolean := false;
    v_protected_admin_grant_skipped boolean := false;
    v_protected_lifetime_skipped boolean := false;
    v_source_expires_at timestamptz := null;
    v_target_expires_at timestamptz := null;
    v_applied_ids uuid[] := array[]::uuid[];
    v_status text := 'applied';
begin
    perform public.assert_service_role();

    -- Atomic event ID deduplication.
    if v_event_id is not null then
        insert into public.revenuecat_webhook_events (
            event_id, event_type, app_user_id, event_timestamp_ms, status
        ) values (
            v_event_id, v_event_type, v_app_user_id, case when v_event_ms > 0 then v_event_ms else null end, 'processing'
        )
        on conflict (event_id) do nothing;

        if not found then
            return jsonb_build_object('status', 'duplicate', 'event_id', v_event_id);
        end if;
    end if;

    -- Build deduplicated non-empty candidate identifier list (app_user_id + aliases/original_app_user_id).
    select coalesce(array_agg(distinct val), array[]::text[])
    into v_candidates
    from (
        select v_app_user_id as val where v_app_user_id is not null
        union all
        select nullif(btrim(x, E' \t\n\r\f\v'), '') as val from unnest(coalesce(p_aliases, array[]::text[])) as x
    ) s
    where val is not null;

    -- Handle TRANSFER across transferred_from -> transferred_to accounts.
    if v_event_type = 'TRANSFER' then
        select coalesce(array_agg(distinct val), array[]::text[])
        into v_from_ids
        from (
            select nullif(btrim(x, E' \t\n\r\f\v'), '') as val from unnest(coalesce(p_transferred_from, array[]::text[])) as x
        ) s
        where val is not null;

        -- Only fall back v_to_ids to v_candidates when BOTH p_transferred_to AND p_transferred_from are empty,
        -- and never place any source ID from v_from_ids into v_to_ids via fallback.
        select coalesce(array_agg(distinct val), array[]::text[])
        into v_to_ids
        from (
            select nullif(btrim(x, E' \t\n\r\f\v'), '') as val from unnest(coalesce(p_transferred_to, array[]::text[])) as x
            union all
            select x as val from unnest(v_candidates) as x
            where coalesce(array_length(p_transferred_to, 1), 0) = 0
              and coalesce(array_length(p_transferred_from, 1), 0) = 0
              and coalesce(array_length(v_from_ids, 1), 0) = 0
              and not (x = any(v_from_ids))
        ) s
        where val is not null;

        -- Lock all participating rows in deterministic UUID order.
        perform 1
        from public.user_profiles
        where revenuecat_app_user_id = any(v_from_ids || v_to_ids)
           or id::text = any(v_from_ids || v_to_ids)
        order by id
        for update;

        -- Revoke transferred_from accounts (check stale guard, admin_grant, and lifetime BEFORE touching source expiry).
        for v_row in
            select *
            from public.user_profiles
            where (revenuecat_app_user_id = any(v_from_ids) or id::text = any(v_from_ids))
              and not (revenuecat_app_user_id = any(v_to_ids) or id::text = any(v_to_ids))
            order by id
        loop
            if v_event_ms > 0 and coalesce(v_row.last_rc_event_ms, 0) > v_event_ms then
                v_stale_source_skipped := true;
                continue;
            end if;

            v_has_active_admin_grant := coalesce(v_row.pro_source, '') = 'admin_grant'
                and v_row.is_pro = true
                and (v_row.pro_expires_at is null or v_row.pro_expires_at > now());

            if v_has_active_admin_grant then
                v_protected_admin_grant_skipped := true;
                if v_event_ms > coalesce(v_row.last_rc_event_ms, 0) then
                    update public.user_profiles set last_rc_event_ms = v_event_ms where id = v_row.id;
                end if;
                continue;
            end if;

            v_is_lifetime_now := v_row.is_pro = true
                and coalesce(v_row.pro_source, '') <> 'admin_grant'
                and (coalesce(v_row.pro_source, '') = 'lifetime' or v_row.pro_expires_at is null);

            if v_is_lifetime_now then
                v_protected_lifetime_skipped := true;
                if v_event_ms > coalesce(v_row.last_rc_event_ms, 0) then
                    update public.user_profiles set last_rc_event_ms = v_event_ms where id = v_row.id;
                end if;
                continue;
            end if;

            -- Only active RevenueCat subscription rows contribute transferable expiry.
            if v_row.is_pro = true
               and coalesce(v_row.pro_source, '') = 'subscription'
               and v_row.pro_expires_at is not null
               and v_row.pro_expires_at > now() then
                if v_source_expires_at is null or v_row.pro_expires_at > v_source_expires_at then
                    v_source_expires_at := v_row.pro_expires_at;
                end if;
                v_revoked_rc_source := true;
            end if;

            update public.user_profiles
            set is_pro = false,
                pro_source = 'none',
                pro_expires_at = coalesce(p_expires_at, now()),
                last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_row.id;

            v_applied_ids := array_append(v_applied_ids, v_row.id);
        end loop;

        -- Grant transferred_to accounts.
        for v_row in
            select *
            from public.user_profiles
            where revenuecat_app_user_id = any(v_to_ids) or id::text = any(v_to_ids)
            order by id
        loop
            if v_event_ms > 0 and coalesce(v_row.last_rc_event_ms, 0) > v_event_ms then
                continue;
            end if;

            v_is_lifetime_now := v_row.is_pro = true
                and coalesce(v_row.pro_source, '') <> 'admin_grant'
                and (coalesce(v_row.pro_source, '') = 'lifetime' or v_row.pro_expires_at is null);
            if v_is_lifetime_now then
                if v_event_ms > coalesce(v_row.last_rc_event_ms, 0) then
                    update public.user_profiles set last_rc_event_ms = v_event_ms where id = v_row.id;
                end if;
                continue;
            end if;

            v_has_active_admin_grant := coalesce(v_row.pro_source, '') = 'admin_grant'
                and v_row.is_pro = true
                and (v_row.pro_expires_at is null or v_row.pro_expires_at > now());

            if v_product_id = 'peelpage.pro.lifetime' then
                if v_protected_lifetime_skipped
                   or ((v_stale_source_skipped or v_protected_admin_grant_skipped) and not v_revoked_rc_source) then
                    continue;
                end if;
                update public.user_profiles
                set is_pro = true,
                    pro_source = 'lifetime',
                    pro_expires_at = null,
                    last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_row.id;
                v_applied_ids := array_append(v_applied_ids, v_row.id);
            elsif (p_expires_at is not null
                   and not ((v_stale_source_skipped or v_protected_lifetime_skipped or v_protected_admin_grant_skipped) and not v_revoked_rc_source))
               or (v_revoked_rc_source and v_source_expires_at is not null) then
                v_target_expires_at := coalesce(p_expires_at, v_source_expires_at);
                if v_has_active_admin_grant
                   and (v_row.pro_expires_at is null or v_row.pro_expires_at > v_target_expires_at) then
                    update public.user_profiles
                    set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                    where id = v_row.id;
                else
                    update public.user_profiles
                    set is_pro = (v_target_expires_at > now() or v_has_active_admin_grant),
                        pro_source = case
                            when v_target_expires_at > now() then 'subscription'
                            when v_has_active_admin_grant then 'admin_grant'
                            else 'none'
                        end,
                        pro_expires_at = case
                            when v_has_active_admin_grant and v_row.pro_expires_at is not null
                                then greatest(v_row.pro_expires_at, v_target_expires_at)
                            else v_target_expires_at
                        end,
                        last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                    where id = v_row.id;
                end if;
                v_applied_ids := array_append(v_applied_ids, v_row.id);
            end if;
        end loop;

        if coalesce(array_length(v_applied_ids, 1), 0) = 0 then
            v_status := 'no_change';
        end if;

        if v_event_id is not null then
            update public.revenuecat_webhook_events
            set status = v_status,
                applied_user_ids = v_applied_ids
            where event_id = v_event_id;
        end if;

        return jsonb_build_object('status', v_status, 'applied_user_ids', v_applied_ids);
    end if;

    -- Non-TRANSFER events: resolve single user via app_user_id or aliases / original_app_user_id.
    select * into v_profile
    from public.user_profiles
    where revenuecat_app_user_id = any(v_candidates)
       or id::text = any(v_candidates)
    order by case
        when revenuecat_app_user_id = v_app_user_id then 0
        when id::text = v_app_user_id then 1
        else 2
    end, created_at asc
    limit 1
    for update;

    if not found then
        if v_event_id is not null then
            update public.revenuecat_webhook_events
            set status = 'user_not_found'
            where event_id = v_event_id;
        end if;
        return jsonb_build_object('status', 'user_not_found');
    end if;

    -- Out-of-order timestamp guard: drop events strictly older than last applied event timestamp.
    if v_event_ms > 0 and coalesce(v_profile.last_rc_event_ms, 0) > v_event_ms then
        if v_event_id is not null then
            update public.revenuecat_webhook_events
            set status = 'stale',
                applied_user_ids = array[v_profile.id]
            where event_id = v_event_id;
        end if;
        return jsonb_build_object('status', 'stale', 'user_id', v_profile.id);
    end if;

    v_is_lifetime_now := v_profile.is_pro = true
        and coalesce(v_profile.pro_source, '') <> 'admin_grant'
        and (coalesce(v_profile.pro_source, '') = 'lifetime' or v_profile.pro_expires_at is null);
    if v_is_lifetime_now then
        if v_event_ms > coalesce(v_profile.last_rc_event_ms, 0) then
            update public.user_profiles set last_rc_event_ms = v_event_ms where id = v_profile.id;
        end if;
        if v_event_id is not null then
            update public.revenuecat_webhook_events
            set status = 'protected_lifetime',
                applied_user_ids = array[v_profile.id]
            where event_id = v_event_id;
        end if;
        return jsonb_build_object('status', 'protected_lifetime', 'user_id', v_profile.id);
    end if;

    v_has_active_admin_grant := coalesce(v_profile.pro_source, '') = 'admin_grant'
        and v_profile.is_pro = true
        and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    v_incoming_lifetime := v_product_id = 'peelpage.pro.lifetime'
        or (v_event_type = 'NON_RENEWING_PURCHASE' and p_expires_at is null);

    if v_event_type in ('INITIAL_PURCHASE', 'RENEWAL', 'UNCANCELLATION', 'NON_RENEWING_PURCHASE', 'PRODUCT_CHANGE') then
        if v_incoming_lifetime then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null,
                last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
        elsif p_expires_at is null then
            -- Recurring subscription event without expiry timestamp: never promote to lifetime.
            update public.user_profiles
            set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
            v_status := 'no_expiry_preserved';
        elsif v_has_active_admin_grant
          and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > p_expires_at) then
            -- Preserve active indefinite or longer admin_grant so subsequent EXPIRATION cannot wipe it.
            update public.user_profiles
            set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
        else
            update public.user_profiles
            set is_pro = true,
                pro_source = 'subscription',
                pro_expires_at = p_expires_at,
                last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
        end if;
        v_applied_ids := array[v_profile.id];
    elsif v_event_type in ('CANCELLATION', 'SUBSCRIPTION_PAUSED') then
        if p_expires_at is not null and p_expires_at > now() then
            -- Auto-renew cancelled or paused at period end: retain access until period expires.
            if v_has_active_admin_grant and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > p_expires_at) then
                update public.user_profiles
                set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
            else
                update public.user_profiles
                set is_pro = true,
                    pro_source = 'subscription',
                    pro_expires_at = p_expires_at,
                    last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
            end if;
        else
            -- Immediate revocation / refund / already expired.
            if v_has_active_admin_grant then
                update public.user_profiles
                set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
                v_status := 'protected_admin_grant';
            else
                update public.user_profiles
                set is_pro = false,
                    pro_source = 'none',
                    pro_expires_at = coalesce(p_expires_at, now()),
                    last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
            end if;
        end if;
        v_applied_ids := array[v_profile.id];
    elsif v_event_type = 'BILLING_ISSUE' then
        if p_expires_at is not null and p_expires_at > now() then
            -- Preserve grace period access through p_expires_at without shortening active admin grant.
            if v_has_active_admin_grant and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > p_expires_at) then
                update public.user_profiles
                set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
            else
                update public.user_profiles
                set is_pro = true,
                    pro_source = 'subscription',
                    pro_expires_at = p_expires_at,
                    last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
            end if;
        elsif p_expires_at is not null and p_expires_at <= now() then
            if v_has_active_admin_grant then
                update public.user_profiles
                set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
                v_status := 'protected_admin_grant';
            else
                update public.user_profiles
                set is_pro = false,
                    pro_source = 'none',
                    pro_expires_at = p_expires_at,
                    last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
                where id = v_profile.id;
            end if;
        else
            -- Grace period without explicit expiry timestamp: advance event clock and await EXPIRATION.
            update public.user_profiles
            set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
        end if;
        v_applied_ids := array[v_profile.id];
    elsif v_event_type = 'EXPIRATION' then
        if v_has_active_admin_grant then
            update public.user_profiles
            set last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
            v_status := 'protected_admin_grant';
        else
            update public.user_profiles
            set is_pro = false,
                pro_source = 'none',
                pro_expires_at = coalesce(p_expires_at, pro_expires_at),
                last_rc_event_ms = greatest(last_rc_event_ms, v_event_ms)
            where id = v_profile.id;
        end if;
        v_applied_ids := array[v_profile.id];
    else
        v_status := 'ignored';
    end if;

    if v_event_id is not null then
        update public.revenuecat_webhook_events
        set status = v_status,
            applied_user_ids = v_applied_ids
        where event_id = v_event_id;
    end if;

    return jsonb_build_object('status', v_status, 'user_id', v_profile.id);
end;
$$;

revoke all on function public.service_apply_revenuecat(text, text, timestamptz, text, text, bigint, text[], text[], text[]) from public, anon, authenticated;
grant execute on function public.service_apply_revenuecat(text, text, timestamptz, text, text, bigint, text[], text[], text[]) to service_role;

-- ============================================================
-- MIGRATION: 0014_economy_ftue_integration.sql
-- ============================================================
-- 0014: shared daily rewards, verified entitlements, collection pity and calibrated prices.
-- ============================================================
-- 1. P0-4 Security: Revoke direct client Pro status escalation
-- ============================================================
create or replace function public.service_sync_pro_status(
    p_user_id uuid,
    p_is_pro boolean,
    p_is_lifetime boolean default false,
    p_expires_at timestamptz default null,
    p_product_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_profile public.user_profiles%rowtype;
    v_is_lifetime_now boolean;
    v_has_active_admin_grant boolean;
    v_next_expires timestamptz;
begin
    perform public.assert_service_role();
    if p_user_id is null then
        raise exception 'USER_REQUIRED';
    end if;

    select * into v_profile from public.user_profiles where id = p_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_lifetime_now := coalesce(v_profile.pro_source, '') = 'lifetime'
        or (v_profile.is_pro = true and v_profile.pro_expires_at is null);
    v_has_active_admin_grant := coalesce(v_profile.pro_source, '') = 'admin_grant'
        and v_profile.is_pro = true
        and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_is_lifetime_now then
        if v_profile.pro_source is distinct from 'lifetime' or v_profile.is_pro = false then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = p_user_id
            returning * into v_profile;
        end if;
        return jsonb_build_object(
            'status', 'protected_lifetime',
            'is_pro', true,
            'pro_source', 'lifetime',
            'pro_expires_at', null
        );
    end if;

    if coalesce(p_is_pro, false) = true then
        if coalesce(p_is_lifetime, false) = true or coalesce(p_product_id, '') = 'peelpage.pro.lifetime' then
            update public.user_profiles
            set is_pro = true,
                pro_source = 'lifetime',
                pro_expires_at = null
            where id = p_user_id
            returning * into v_profile;
        else
            if v_has_active_admin_grant and v_profile.pro_expires_at is not null and p_expires_at is not null then
                v_next_expires := greatest(v_profile.pro_expires_at, p_expires_at);
            else
                v_next_expires := coalesce(p_expires_at, v_profile.pro_expires_at, now() + interval '31 days');
            end if;
            update public.user_profiles
            set is_pro = true,
                pro_source = 'subscription',
                pro_expires_at = v_next_expires
            where id = p_user_id
            returning * into v_profile;
        end if;
    else
        if not v_has_active_admin_grant then
            update public.user_profiles
            set is_pro = false,
                pro_source = 'none'
            where id = p_user_id
            returning * into v_profile;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'synced',
        'is_pro', v_profile.is_pro,
        'pro_source', v_profile.pro_source,
        'pro_expires_at', v_profile.pro_expires_at
    );
end;
$$;

revoke all on function public.service_sync_pro_status(uuid, boolean, boolean, timestamptz, text) from public, anon, authenticated;
grant execute on function public.service_sync_pro_status(uuid, boolean, boolean, timestamptz, text) to service_role;

-- ============================================================
-- 2. Remote Config: Calibrated Economy, Reward Rules & Quests
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
(
    'economy_rules',
    '{
      "welcome_bonus_fish": 50,
      "daily_first_journal_fish": 30,
      "extra_journal_fish": 10,
      "daily_journal_fish_cap": 60,
      "pro_daily_journal_fish_cap": 75,
      "quick_checkin_fish": 10,
      "streak_7_bonus_fish": 100,
      "pro_fish_multiplier": 1.25
    }'::jsonb,
    'Core journal economy rules (Pro cap 90, quick check-in 10)'
)
on conflict (config_key) do update set
    config_value = coalesce(public.app_remote_config.config_value, '{}'::jsonb) || excluded.config_value,
    description = excluded.description,
    updated_at = now();

insert into public.app_remote_config (config_key, config_value, description) values
(
    'reward_rules',
    '{
      "quest": {"amount": 15, "daily_cap": 35},
      "achievement": {"amount": 50, "daily_cap": 500},
      "friend_greeting": {"amount": 5, "daily_cap": 15},
      "adventure_return": {"amount": 30, "daily_cap": 90},
      "adventure_reward": {"amount": 30, "daily_cap": 90},
      "seasonal_event": {"amount": 80, "daily_cap": 200},
      "gacha_refund": {"amount": 20, "daily_cap": 120},
      "mood_jar": {"amount": 50, "daily_cap": 50},
      "return_gift": {"amount": 30, "daily_cap": 30},
      "penguin_energized_bonus": {"amount": 10, "daily_cap": 10},
      "ad_fish_topup": {"amount": 15, "daily_cap": 15},
      "penguin_level_gift": {"amount": 15, "daily_cap": 300},
      "penguin_level_gift_double": {"amount": 30, "daily_cap": 300}
    }'::jsonb,
    'Calibrated reward amounts and daily caps by reason'
)
on conflict (config_key) do update set
    config_value = coalesce(public.app_remote_config.config_value, '{}'::jsonb) || excluded.config_value,
    description = excluded.description,
    updated_at = now();

-- ============================================================
-- 3. P0-6: Seasonal Event Daily Points + Shared Quota Journal Claim
-- ============================================================
create table if not exists public.user_event_daily_points (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    event_id text not null references public.seasonal_events(id) on delete cascade,
    day_key text not null,
    points_awarded integer not null default 20,
    created_at timestamptz not null default now(),
    primary key (user_id, event_id, day_key)
);

alter table public.user_event_daily_points enable row level security;

drop policy if exists user_event_daily_points_select_own on public.user_event_daily_points;
create policy user_event_daily_points_select_own on public.user_event_daily_points
    for select to authenticated using (user_id = auth.uid());

grant select on public.user_event_daily_points to authenticated;

drop function if exists public.claim_journal_reward(text, text, integer);
create or replace function public.claim_journal_reward(
    p_date_key text,
    p_entry_id text,
    p_streak_days integer default null,
    p_entry_kind text default 'full_journal'
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_date_key text := btrim(coalesce(p_date_key, ''), E' \t\n\r\f\v');
    v_entry_id text := btrim(coalesce(p_entry_id, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_date date;
    v_today_utc date;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_total_count integer;
    v_full_count integer;
    v_daily_cap integer;
    v_entry_kind text := case when p_entry_kind = 'quick_checkin' then 'quick_checkin' else 'full_journal' end;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_existing_journal_user uuid;
    v_legacy_streak_key text;
    v_streak_key text;
    v_computed_streak integer := 0;
    v_cursor date;
    v_steps integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_date_key is null
       or p_date_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_date_key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       or p_entry_id is null
       or p_entry_id ~ E'[\\x00-\\x1f\\x7f]'
       or length(v_entry_id) < 4 then
        raise exception 'BAD_DATE';
    end if;

    begin
        v_date := v_date_key::date;
    exception when others then
        raise exception 'BAD_DATE';
    end;
    if to_char(v_date, 'YYYY-MM-DD') <> v_date_key then
        raise exception 'BAD_DATE';
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    if v_date > v_today_utc + 1 then
        raise exception 'BAD_DATE';
    end if;
    if v_date < v_today_utc - 14 then
        raise exception 'REWARD_EXPIRED';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_rules := public.economy_rules();
    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.25) else 1 end;

    v_journal_key := (case when v_entry_kind = 'quick_checkin' then 'checkin:' else 'journal:' end) || v_date_key || ':' || v_entry_id;
    select user_id into v_existing_journal_user
    from public.fish_ledger
    where idempotency_key = v_journal_key;

    if found and v_existing_journal_user <> v_user_id then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    if not found then
        select
            count(*),
            count(*) filter (where idempotency_key like 'journal:%'),
            coalesce(sum(delta), 0)
          into v_total_count, v_full_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || v_date_key;

        if v_entry_kind = 'quick_checkin' then
            v_base := case when v_total_count = 0
                then coalesce((v_rules->>'quick_checkin_fish')::int, 10)
                else 0 end;
        else
            if v_total_count = 0 then
                v_base := coalesce((v_rules->>'daily_first_journal_fish')::int, 30);
            elsif v_full_count = 0 then
                v_base := greatest(
                    0,
                    coalesce((v_rules->>'daily_first_journal_fish')::int, 30)
                        - coalesce((v_rules->>'quick_checkin_fish')::int, 10)
                );
            else
                v_base := coalesce((v_rules->>'extra_journal_fish')::int, 10);
            end if;
        end if;

        v_scaled := round(v_base * v_multiplier);
        v_daily_cap := case when v_is_pro
            then greatest(
                coalesce((v_rules->>'daily_journal_fish_cap')::int, 60),
                coalesce((v_rules->>'pro_daily_journal_fish_cap')::int, 75)
            )
            else coalesce((v_rules->>'daily_journal_fish_cap')::int, 60)
        end;
        v_room := greatest(0, v_daily_cap - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || v_date_key, v_entry_kind
            );
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));

            -- One event grant per recorded day across both kinds of journal.
            with awarded as (
                insert into public.user_event_daily_points (user_id, event_id, day_key, points_awarded)
                select v_user_id, e.id, v_date_key, 20
                from public.seasonal_events e
                where e.is_active and now() between e.available_from and e.available_until
                on conflict do nothing returning event_id
            )
            insert into public.user_event_progress (user_id, event_id, points)
            select v_user_id, event_id, 20 from awarded
            on conflict (user_id, event_id) do update set points = public.user_event_progress.points + 20;
        end if;
    else
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    end if;

    -- Compute streak directly from server ledger (day: refs) + streak_freezes.
    v_cursor := v_date;
    while v_steps < 3650 loop
        exit when not exists (
            select 1
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward'
              and ref_id = 'day:' || to_char(v_cursor, 'YYYY-MM-DD')
            union all
            select 1
            from public.streak_freezes
            where user_id = v_user_id
              and day_key = to_char(v_cursor, 'YYYY-MM-DD')
        );
        v_computed_streak := v_computed_streak + 1;
        v_cursor := v_cursor - 1;
        v_steps := v_steps + 1;
    end loop;

    if v_computed_streak > 0 and v_computed_streak % 7 = 0 then
        v_legacy_streak_key := 'streak7:' || v_date_key || ':' || v_computed_streak::text;
        v_streak_key := 'streak7:' || v_user_id::text || ':' || v_date_key || ':' || v_computed_streak::text;
        if not exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and idempotency_key in (v_streak_key, v_legacy_streak_key)
        ) then
            v_fish := coalesce((v_rules->>'streak_7_bonus_fish')::int, 100);
            if v_fish > 0 then
                v_balance := public.apply_fish_delta(
                    v_user_id, v_fish, 'streak_bonus', v_streak_key, 'streak:' || v_computed_streak::text, null
                );
                v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                    'delta', v_fish, 'reason_type', 'streak_bonus', 'idempotency_key', v_streak_key, 'balance', v_balance
                ));
            end if;
        end if;
    end if;

    select fish_balance into v_balance from public.user_profiles where id = v_user_id;
    return jsonb_build_object(
        'grants', v_grants,
        'fish_balance', v_balance,
        'computed_streak', v_computed_streak
    );
end;
$$;

revoke all on function public.claim_journal_reward(text, text, integer, text) from public, anon, authenticated;
grant execute on function public.claim_journal_reward(text, text, integer, text) to authenticated;

create or replace function public.claim_event_tier(
    p_event_id text,
    p_tier integer,
    p_track text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_event_id text := btrim(coalesce(p_event_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_ledger_user uuid;
    v_event public.seasonal_events%rowtype;
    v_progress public.user_event_progress%rowtype;
    v_ledger_points integer := 0;
    v_tier_obj jsonb;
    v_points_req integer;
    v_fish integer := 0;
    v_item_id text;
    v_item_stackable boolean;
    v_item_max_owned integer;
    v_is_pro boolean;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_event_id is null
       or p_event_id ~ E'[\\x00-\\x1f\\x7f]'
       or v_event_id = ''
       or p_tier is null
       or p_track is null
       or p_track not in ('free', 'pro')
       or length(v_idem_key) < 4
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_event
    from public.seasonal_events
    where id = v_event_id
      and is_active = true
      and now() between available_from and available_until;

    if not found then
        raise exception 'EVENT_NOT_ACTIVE';
    end if;

    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if p_track = 'pro' and not v_is_pro then
        raise exception 'PRO_REQUIRED';
    end if;

    select elem into v_tier_obj
    from jsonb_array_elements(v_event.tiers) as elem
    where (elem->>'tier')::integer = p_tier
    limit 1;

    if v_tier_obj is null then
        raise exception 'TIER_NOT_FOUND';
    end if;

    -- Reconcile/floor points from authoritative journal_reward days inside the event window (20 pts per day).
    select (count(distinct ref_id) * 20)::integer into v_ledger_points
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = 'journal_reward'
      and created_at >= v_event.available_from
      and created_at <= v_event.available_until;

    insert into public.user_event_progress (user_id, event_id, points)
    values (v_user_id, v_event_id, coalesce(v_ledger_points, 0))
    on conflict (user_id, event_id) do update
        set points = greatest(public.user_event_progress.points, excluded.points);

    select * into v_progress
    from public.user_event_progress
    where user_id = v_user_id and event_id = v_event_id
    for update;

    v_points_req := coalesce((v_tier_obj->>'points_required')::integer, 0);
    if v_progress.points < v_points_req then
        raise exception 'INSUFFICIENT_EVENT_POINTS';
    end if;

    if p_track = 'free' then
        if p_tier = any(v_progress.claimed_free_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'free_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'free_reward_item_id';
        update public.user_event_progress
        set claimed_free_tiers = array_append(claimed_free_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    elsif p_track = 'pro' then
        if p_tier = any(v_progress.claimed_pro_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'pro_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'pro_reward_item_id';
        update public.user_event_progress
        set claimed_pro_tiers = array_append(claimed_pro_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    else
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, 'seasonal_event', v_idem_key, v_event_id || ':' || p_track || ':' || p_tier, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_item_id is not null and v_item_id <> '' then
        select stackable, max_owned into v_item_stackable, v_item_max_owned
        from public.shop_items
        where id = v_item_id;

        if found then
            insert into public.user_items (user_id, item_id, quantity)
            values (v_user_id, v_item_id, 1)
            on conflict (user_id, item_id) do update
                set quantity = case
                    when v_item_stackable then
                        case
                            when v_item_max_owned is not null
                            then greatest(public.user_items.quantity, least(v_item_max_owned, public.user_items.quantity + 1))
                            else public.user_items.quantity + 1
                        end
                    else greatest(1, public.user_items.quantity)
                end;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'delta', v_fish,
        'item_id', v_item_id,
        'points', v_progress.points,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_event_tier(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.claim_event_tier(text, integer, text, text) to authenticated;

-- Ensure default seasonal event is active if no seasonal event is currently active.
do $$
begin
    if not exists (
        select 1 from public.seasonal_events
        where is_active = true and now() between available_from and available_until
    ) then
        insert into public.seasonal_events (
            id, slug, title_i18n, description_i18n, badge_asset_key,
            available_from, available_until, is_active, tiers
        ) values (
            'evt_aurora_lantern_s1',
            'aurora-lantern',
            '{"en":"Aurora Lantern Festival","ja":"オーロラランタン祭","ko":"오로라 등불 축제","de":"Polarlicht-Laternenfest","fr":"Festival des Lanternes Aurores","es":"Festival de Linternas Aurora","zh":"极光灯笼节"}'::jsonb,
            '{"en":"Journal daily during the festival to earn lantern points and cozy cottage rewards.","ja":"フェスティバル中に日記を書いて報酬を集めよう。","ko":"축제 동안 매일 일기를 쓰고 보상을 모아보세요.","de":"Schreibe täglich Tagebuch, um Punkte und Deko zu sammeln.","fr":"Écrivez chaque jour pour débloquer des récompenses d''aurore.","es":"Escribe cada día para desbloquear recompensas de aurora.","zh":"活动期间每日写手账攒积分，解锁免费与 Pro 专属小屋好礼。"}'::jsonb,
            'stk_ui_event_lantern',
            date_trunc('month', now()),
            date_trunc('month', now()) + interval '1 month',
            true,
            '[
              {"tier":1,"points_required":20,"free_reward_fish":15,"pro_reward_fish":25},
              {"tier":2,"points_required":50,"free_reward_fish":20,"free_reward_item_id":"decor_lamp_warm","pro_reward_fish":30},
              {"tier":3,"points_required":90,"free_reward_fish":25,"pro_reward_fish":35,"pro_reward_item_id":"decor_window_arch"},
              {"tier":4,"points_required":140,"free_reward_fish":30,"free_reward_item_id":"decor_plant_fern","pro_reward_fish":45},
              {"tier":5,"points_required":200,"free_reward_fish":40,"pro_reward_fish":60,"pro_reward_item_id":"decor_wallpaper_aurora"},
              {"tier":6,"points_required":280,"free_reward_fish":50,"pro_reward_fish":80}
            ]'::jsonb
        )
        on conflict (id) do update set
            available_from = excluded.available_from,
            available_until = excluded.available_until,
            is_active = true,
            tiers = excluded.tiers;
    end if;
end $$;

-- ============================================================
-- 4. P0-5: Gacha 16-Pool, Pro 45 Pricing, 10-Pull Unowned Pity & Atomic Voucher Support
-- ============================================================
create table if not exists public.user_gacha_collection (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    item_id text not null,
    unlocked_at timestamptz not null default now(),
    primary key (user_id, item_id)
);

alter table public.user_gacha_collection enable row level security;

drop policy if exists user_gacha_collection_select_own on public.user_gacha_collection;
create policy user_gacha_collection_select_own on public.user_gacha_collection
    for select to authenticated using (user_id = auth.uid());

grant select on public.user_gacha_collection to authenticated;

create table if not exists public.user_gacha_pity (
    user_id uuid primary key references public.user_profiles(id) on delete cascade,
    consecutive_duplicates integer not null default 0 check (consecutive_duplicates >= 0),
    updated_at timestamptz not null default now()
);

alter table public.user_gacha_pity enable row level security;

drop policy if exists user_gacha_pity_select_own on public.user_gacha_pity;
create policy user_gacha_pity_select_own on public.user_gacha_pity
    for select to authenticated using (user_id = auth.uid());

grant select on public.user_gacha_pity to authenticated;

-- Backfill permanent gacha collection from existing user_items so consumables stay permanently marked unlocked.
insert into public.user_gacha_collection (user_id, item_id)
select user_id,
       case when item_id = 'gacha_aurora_tea' then 'gacha_ice_tea' else item_id end
from public.user_items
where item_id like 'gacha_%' and item_id <> 'gacha_antarctic_box'
on conflict (user_id, item_id) do nothing;

create or replace function public.pull_gacha(
    p_idempotency_key text,
    p_use_voucher boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_use_voucher boolean := coalesce(p_use_voucher, false);
    v_profile public.user_profiles%rowtype;
    v_existing_log public.gacha_pull_log%rowtype;
    v_existing_ledger_user uuid;
    v_existing_consume_user uuid;
    v_cost integer := 60;
    v_balance integer;
    v_voucher_remaining integer;
    v_roll integer;
    v_consecutive_dups integer;
    v_pity_triggered boolean := false;
    v_random double precision := random();
    v_item_id text;
    v_rarity text;
    v_refund integer := 0;
    v_refund_key text;
    v_is_dup boolean := false;
    v_bonus_items text[] := array[]::text[];
    v_bonus_id text;
    v_bonus_stackable boolean;
    v_bonus_max_owned integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- User-scoped replay check in gacha_pull_log (covers both fish and 0-fish voucher pulls).
    select * into v_existing_log
    from public.gacha_pull_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_log.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object(
            'status', 'replay',
            'item_id', v_existing_log.item_id,
            'rarity', v_existing_log.rarity,
            'is_duplicate', v_existing_log.is_duplicate,
            'refund_fish', v_existing_log.refund_fish,
            'used_voucher', v_existing_log.used_voucher,
            'fish_balance', v_profile.fish_balance
        );
    end if;

    -- Legacy fish_ledger replay check for pulls recorded prior to migration 0013.
    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now()) then
        v_cost := 45;
    end if;
    if v_use_voucher then
        select user_id into v_existing_consume_user
        from public.item_consumption_log
        where idempotency_key = 'gacha_voucher:' || v_idem_key;

        if found then
            if v_existing_consume_user <> v_user_id then
                raise exception 'IDEMPOTENCY_CONFLICT';
            end if;
            return jsonb_build_object('status', 'replay', 'used_voucher', true, 'fish_balance', v_profile.fish_balance);
        end if;

        update public.user_items
        set quantity = quantity - 1
        where user_id = v_user_id
          and item_id = 'item_gacha_voucher'
          and quantity >= 1
        returning quantity into v_voucher_remaining;

        if not found then
            raise exception 'INSUFFICIENT_ITEMS';
        end if;

        insert into public.item_consumption_log (
            idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id
        ) values (
            'gacha_voucher:' || v_idem_key, v_user_id, 'item_gacha_voucher', 1, v_voucher_remaining, 'gacha_antarctic_box'
        )
        on conflict (idempotency_key) do nothing;
        if not found then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;

        v_balance := v_profile.fish_balance;
    else
        v_balance := public.apply_fish_delta(
            v_user_id, -v_cost, 'gacha_pull', v_idem_key, 'gacha_antarctic_box', 'gacha'
        );
    end if;

    insert into public.user_gacha_pity (user_id, consecutive_duplicates)
    values (v_user_id, 0)
    on conflict (user_id) do nothing;

    select consecutive_duplicates into v_consecutive_dups
    from public.user_gacha_pity
    where user_id = v_user_id
    for update;

    if v_consecutive_dups >= 9 then
        with pool(item_id, rarity, weight, ord) as (
            values
                ('gacha_aurora_seal', 'common', 30, 1),
                ('gacha_ice_tea', 'common', 30, 2),
                ('gacha_snow_globe', 'common', 30, 3),
                ('gacha_polaroid_aurora', 'rare', 15, 4),
                ('gacha_knit_hat', 'rare', 15, 5),
                ('gacha_star_lantern', 'rare', 15, 6),
                ('gacha_crown_penguin', 'epic', 5, 7),
                ('gacha_crystal_igloo', 'epic', 5, 8),
                ('gacha_igloo_teapot', 'common', 25, 9),
                ('gacha_aurora_muffin', 'common', 25, 10),
                ('gacha_wooden_sled', 'common', 25, 11),
                ('gacha_message_bottle', 'rare', 14, 12),
                ('gacha_sailor_collar', 'rare', 14, 13),
                ('gacha_music_carousel', 'rare', 14, 14),
                ('gacha_celestial_orrery', 'epic', 5, 15),
                ('gacha_aurora_wings', 'epic', 5, 16)
        ),
        eligible as (
            select p.item_id, p.rarity, p.weight, p.ord
            from pool p
            where v_consecutive_dups < 9
               or not exists (
                   select 1 from public.user_gacha_collection c
                   where c.user_id = v_user_id and c.item_id = p.item_id
               )
        ),
        weighted as (
            select
                item_id,
                rarity,
                sum(weight) over (order by ord) as cum_weight,
                sum(weight) over () as total_weight
            from eligible
        )
        select w.item_id, w.rarity
          into v_item_id, v_rarity
        from weighted w
        where w.cum_weight > floor(v_random * w.total_weight)::integer
        order by w.cum_weight
        limit 1;

        v_pity_triggered := found;
    end if;
    if not v_pity_triggered then
        -- Weighted roll across all 16 prizes, total weight = 272 (matching PenguinCore.GachaEngine.defaultPool):
        -- Original 8 (145): 30+30+30 + 15+15+15 + 5+5
        -- 0012 8    (127): 25+25+25 + 14+14+14 + 5+5
        v_roll := floor(random() * 272)::integer;
        if v_roll < 30 then
            v_item_id := 'gacha_aurora_seal'; v_rarity := 'common';
            v_bonus_items := array['decor_shelf_jar'];
        elsif v_roll < 60 then
            v_item_id := 'gacha_ice_tea'; v_rarity := 'common';
            v_bonus_items := array['food_cocoa'];
        elsif v_roll < 90 then
            v_item_id := 'gacha_snow_globe'; v_rarity := 'common';
            v_bonus_items := array['item_aurora_snow_charm'];
        elsif v_roll < 105 then
            v_item_id := 'gacha_polaroid_aurora'; v_rarity := 'rare';
            v_bonus_items := array['decor_wallpaper_aurora'];
        elsif v_roll < 120 then
            v_item_id := 'gacha_knit_hat'; v_rarity := 'rare';
            v_bonus_items := array['outfit_head_beanie'];
        elsif v_roll < 135 then
            v_item_id := 'gacha_star_lantern'; v_rarity := 'rare';
            v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
        elsif v_roll < 140 then
            v_item_id := 'gacha_crown_penguin'; v_rarity := 'epic';
            v_bonus_items := array['outfit_aura_star'];
        elsif v_roll < 145 then
            v_item_id := 'gacha_crystal_igloo'; v_rarity := 'epic';
            v_bonus_items := array['decor_window_arch'];
        elsif v_roll < 170 then
            v_item_id := 'gacha_igloo_teapot'; v_rarity := 'common';
            v_bonus_items := array['decor_shelf_books'];
        elsif v_roll < 195 then
            v_item_id := 'gacha_aurora_muffin'; v_rarity := 'common';
            v_bonus_items := array['food_berry_tart'];
        elsif v_roll < 220 then
            v_item_id := 'gacha_wooden_sled'; v_rarity := 'common';
            v_bonus_items := array['decor_rug_cream'];
        elsif v_roll < 234 then
            v_item_id := 'gacha_message_bottle'; v_rarity := 'rare';
            v_bonus_items := array['decor_keepsake_gramophone'];
        elsif v_roll < 248 then
            v_item_id := 'gacha_sailor_collar'; v_rarity := 'rare';
            v_bonus_items := array['outfit_neck_bowtie'];
        elsif v_roll < 262 then
            v_item_id := 'gacha_music_carousel'; v_rarity := 'rare';
            v_bonus_items := array['decor_lamp_lantern'];
        elsif v_roll < 267 then
            v_item_id := 'gacha_celestial_orrery'; v_rarity := 'epic';
            v_bonus_items := array['decor_desk_walnut'];
        else
            v_item_id := 'gacha_aurora_wings'; v_rarity := 'epic';
            v_bonus_items := array['outfit_aura_petals'];
        end if;

    else
        case v_item_id
            when 'gacha_aurora_seal' then v_bonus_items := array['decor_shelf_jar'];
            when 'gacha_ice_tea' then v_bonus_items := array['food_cocoa'];
            when 'gacha_snow_globe' then v_bonus_items := array['item_aurora_snow_charm'];
            when 'gacha_polaroid_aurora' then v_bonus_items := array['decor_wallpaper_aurora'];
            when 'gacha_knit_hat' then v_bonus_items := array['outfit_head_beanie'];
            when 'gacha_star_lantern' then v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
            when 'gacha_crown_penguin' then v_bonus_items := array['outfit_aura_star'];
            when 'gacha_crystal_igloo' then v_bonus_items := array['decor_window_arch'];
            when 'gacha_igloo_teapot' then v_bonus_items := array['decor_shelf_books'];
            when 'gacha_aurora_muffin' then v_bonus_items := array['food_berry_tart'];
            when 'gacha_wooden_sled' then v_bonus_items := array['decor_rug_cream'];
            when 'gacha_message_bottle' then v_bonus_items := array['decor_keepsake_gramophone'];
            when 'gacha_sailor_collar' then v_bonus_items := array['outfit_neck_bowtie'];
            when 'gacha_music_carousel' then v_bonus_items := array['decor_lamp_lantern'];
            when 'gacha_celestial_orrery' then v_bonus_items := array['decor_desk_walnut'];
            when 'gacha_aurora_wings' then v_bonus_items := array['outfit_aura_petals'];
        end case;
    end if;

    insert into public.user_gacha_collection(user_id, item_id) values (v_user_id, v_item_id)
    on conflict do nothing;
    v_is_dup := not found;
    update public.user_gacha_pity
    set consecutive_duplicates = case when v_is_dup then consecutive_duplicates + 1 else 0 end,
        updated_at = now()
    where user_id = v_user_id returning consecutive_duplicates into v_consecutive_dups;
    if v_is_dup then
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_refund_key := 'gacha_refund:' || v_user_id::text || ':' || v_idem_key;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', v_refund_key, v_item_id, 'duplicate'
        );
    else
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(1, public.user_items.quantity);

        foreach v_bonus_id in array v_bonus_items loop
            select stackable, max_owned into v_bonus_stackable, v_bonus_max_owned
            from public.shop_items
            where id = v_bonus_id;

            if found then
                insert into public.user_items (user_id, item_id, quantity)
                values (v_user_id, v_bonus_id, 1)
                on conflict (user_id, item_id) do update
                    set quantity = case
                        when v_bonus_stackable then
                            case
                                when v_bonus_max_owned is not null
                                then greatest(public.user_items.quantity, least(v_bonus_max_owned, public.user_items.quantity + 1))
                                else public.user_items.quantity + 1
                            end
                        else greatest(1, public.user_items.quantity)
                    end;
            end if;
        end loop;

        if v_item_id = 'gacha_polaroid_aurora' and exists (
            select 1 from public.sticker_packs where id = 'a1000000-0000-4000-8000-000000000006'::uuid
        ) then
            insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
            values (v_user_id, 'a1000000-0000-4000-8000-000000000006'::uuid, 'gacha', 0)
            on conflict (user_id, pack_id) do nothing;
        end if;
    end if;

    insert into public.gacha_pull_log (
        idempotency_key, user_id, used_voucher, item_id, rarity, is_duplicate, refund_fish
    ) values (
        v_idem_key, v_user_id, v_use_voucher, v_item_id, v_rarity, v_is_dup, v_refund
    )
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    return jsonb_build_object(
        'status', 'pulled',
        'pity_triggered', v_pity_triggered,
        'consecutive_duplicates', v_consecutive_dups,
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'used_voucher', v_use_voucher,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.pull_gacha(text, boolean) from public, anon, authenticated;
grant execute on function public.pull_gacha(text, boolean) to authenticated;

create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item_id text := btrim(coalesce(p_item_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_log public.item_purchase_log%rowtype;
    v_existing_ledger_user uuid;
    v_item public.shop_items%rowtype;
    v_child_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
    v_meta jsonb;
    v_child_id text;
    v_total_child_sum integer := 0;
    v_unowned_child_sum integer := 0;
    v_child_count integer := 0;
    v_owned_child_count integer := 0;
    v_child_price integer := 0;
    v_child_owned integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 or p_quantity > 999 then
        raise exception 'INVALID_QUANTITY';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    if v_item_id = '' or coalesce(p_item_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- User-scoped replay check in item_purchase_log (covers both 0-fish and paid purchases).
    select * into v_existing_log
    from public.item_purchase_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_log.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    -- Legacy fish_ledger replay check.
    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item
    from public.shop_items
    where id = v_item_id and is_available = true;

    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        if v_item.kind = 'bundle' then
            begin
                v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
            exception when others then
                v_meta := '{}'::jsonb;
            end;
            if jsonb_typeof(v_meta->'item_ids') = 'array' then
                for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                    select * into v_child_item from public.shop_items where id = v_child_id;
                    if found and not v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end loop;
            end if;
        end if;
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    -- Dynamic owned-item deduction for non-stackable theme/outfit bundles.
    if v_item.kind = 'bundle' and not v_item.stackable then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select greatest(0, case when v_is_pro_active then pro_price_fish else regular_price_fish end)
                  into v_child_price
                from public.shop_items where id = v_child_id;

                if found then
                    v_child_count := v_child_count + 1;
                    v_total_child_sum := v_total_child_sum + v_child_price;
                    select coalesce(quantity, 0) into v_child_owned
                    from public.user_items where user_id = v_user_id and item_id = v_child_id;
                    if coalesce(v_child_owned, 0) >= 1 then
                        v_owned_child_count := v_owned_child_count + 1;
                    else
                        v_unowned_child_sum := v_unowned_child_sum + v_child_price;
                    end if;
                end if;
            end loop;

            if v_child_count > 0 and v_owned_child_count >= v_child_count then
                return jsonb_build_object(
                    'status', 'already_owned',
                    'paid_fish', 0,
                    'acquired_via', 'already_owned',
                    'fish_balance', v_profile.fish_balance,
                    'quantity', greatest(1, v_owned)
                );
            end if;

            if v_owned_child_count > 0 and v_total_child_sum > 0 and v_base_unit > 0 then
                v_base_unit := least(
                    v_unowned_child_sum,
                    greatest(1, round((v_base_unit::numeric * v_unowned_child_sum::numeric) / v_total_child_sum::numeric)::integer)
                );
            end if;
        end if;
    end if;

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', v_idem_key, v_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.item_purchase_log (
        idempotency_key, user_id, item_id, quantity, paid_fish, acquired_via
    ) values (
        v_idem_key, v_user_id, v_item_id, p_quantity, v_total_price, v_acquired_via
    )
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, v_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    if v_item.kind = 'bundle' then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select * into v_child_item from public.shop_items where id = v_child_id;
                if found then
                    if v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (
                            v_user_id,
                            v_child_id,
                            case
                                when v_child_item.max_owned is not null
                                then least(v_child_item.max_owned, p_quantity)
                                else p_quantity
                            end
                        )
                        on conflict (user_id, item_id) do update
                            set quantity = case
                                when v_child_item.max_owned is not null
                                then greatest(public.user_items.quantity, least(v_child_item.max_owned, public.user_items.quantity + p_quantity))
                                else public.user_items.quantity + p_quantity
                            end;
                    else
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end if;
            end loop;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
grant execute on function public.purchase_item(text, integer, text) to authenticated;

-- ============================================================
-- 6. Catalog & Shop Item Price / Metadata Calibration
-- ============================================================
update public.sticker_packs set regular_price_fish = 300, pro_price_fish = 225 where slug = 'cozy_winter';
update public.sticker_packs set regular_price_fish = 300, pro_price_fish = 225 where slug = 'daily_life';
update public.sticker_packs set regular_price_fish = 240, pro_price_fish = 180 where slug = 'starry_camp';
update public.sticker_packs set regular_price_fish = 260, pro_price_fish = 195 where slug = 'pressed_botanicals';
update public.sticker_packs set regular_price_fish = 220, pro_price_fish = 165 where slug = 'rainy_window';
update public.sticker_packs set regular_price_fish = 280, pro_price_fish = 210 where slug = 'glacier_post';
update public.sticker_packs set regular_price_fish = 260, pro_price_fish = 195 where slug = 'ocean_friends';
update public.sticker_packs set regular_price_fish = 120, pro_price_fish = 90  where slug = 'sage_washi';
update public.sticker_packs set regular_price_fish = 160, pro_price_fish = 120  where slug = 'floral_washi_tapes';
update public.sticker_packs set regular_price_fish = 50,  pro_price_fish = 38  where slug = 'cream_frames';
update public.sticker_packs set regular_price_fish = 180, pro_price_fish = 135  where slug = 'vintage_photo_frames';

-- Starter outfit, decor outlier, consumables, gacha & bundles
update public.shop_items set regular_price_fish = 50,  pro_price_fish = 38  where id = 'outfit_head_bow';
update public.shop_items set regular_price_fish = 25,  pro_price_fish = 19  where id = 'item_adventure_compass';
update public.shop_items set is_available = false                           where id = 'item_gacha_voucher';
update public.shop_items set regular_price_fish = 60,  pro_price_fish = 45  where id = 'gacha_antarctic_box';
update public.shop_items set metadata_json = '{"slot":"keepsake","theme_tag":"starlight"}' where id = 'pro_monthly_gift_item';
update public.shop_items set metadata_json = '{"slot":"keepsake","theme_tag":"aurora"}'    where id = 'item_aurora_snow_charm';
update public.shop_items set regular_price_fish = 280, pro_price_fish = 210 where id = 'decor_shelf_jar';
update public.shop_items set regular_price_fish = 780, pro_price_fish = 585 where id = 'bundle_aurora_cottage';
update public.shop_items set regular_price_fish = 755, pro_price_fish = 566 where id = 'bundle_woodland_hygge';
update public.shop_items set regular_price_fish = 380, pro_price_fish = 285 where id = 'bundle_starlight_nook';
update public.shop_items set regular_price_fish = 345, pro_price_fish = 259 where id = 'bundle_artist_pip';
update public.shop_items set regular_price_fish = 380, pro_price_fish = 285 where id = 'bundle_explorer_pip';

-- Milestone outfit unlock_level previews
update public.shop_items set metadata_json = '{"slot":"neck","unlock_level":3}'  where id = 'outfit_neck_scarf';
update public.shop_items set metadata_json = '{"slot":"head","unlock_level":6}'  where id = 'outfit_head_beanie';
update public.shop_items set metadata_json = '{"slot":"body","unlock_level":10}' where id = 'outfit_body_sweater';
update public.shop_items set metadata_json = '{"slot":"hand","unlock_level":13}' where id = 'outfit_hand_lantern';
update public.shop_items set metadata_json = '{"slot":"aura","unlock_level":20}' where id = 'outfit_aura_star';

-- Food monotonic XP/fish metadata calibration
update public.shop_items set metadata_json = '{"hunger_gain":20,"affection_gain":8,"pose":"eating","line_key":"penguin.feed.line.dried_fish"}'   where id = 'food_dried_fish';
update public.shop_items set metadata_json = '{"hunger_gain":22,"affection_gain":15,"pose":"happy","line_key":"penguin.feed.line.dried_fish"}'   where id = 'food_taiyaki';
update public.shop_items set metadata_json = '{"hunger_gain":26,"affection_gain":17,"pose":"eating","line_key":"penguin.feed.line.salmon"}'      where id = 'food_onigiri_salmon';
update public.shop_items set metadata_json = '{"hunger_gain":26,"affection_gain":20,"pose":"happy","line_key":"penguin.feed.line.cocoa"}'        where id = 'food_cocoa';
update public.shop_items set metadata_json = '{"hunger_gain":24,"affection_gain":21,"pose":"cheer","line_key":"penguin.feed.line.pancake"}'      where id = 'food_caramel_pudding';
update public.shop_items set metadata_json = '{"hunger_gain":25,"affection_gain":23,"pose":"happy","line_key":"penguin.feed.line.matcha"}'       where id = 'food_matcha_latte';
update public.shop_items set metadata_json = '{"hunger_gain":30,"affection_gain":27,"pose":"eating","line_key":"penguin.feed.line.tempura"}'     where id = 'food_shrimp_tempura';
update public.shop_items set metadata_json = '{"hunger_gain":32,"affection_gain":31,"pose":"eating","line_key":"penguin.feed.line.salmon"}'      where id = 'food_sardine_toast';
update public.shop_items set metadata_json = '{"hunger_gain":35,"affection_gain":34,"pose":"cheer","line_key":"penguin.feed.line.berry_tart"}'   where id = 'food_berry_tart';
update public.shop_items set metadata_json = '{"hunger_gain":38,"affection_gain":37,"pose":"cheer","line_key":"penguin.feed.line.pancake"}'      where id = 'food_honey_pancake';
update public.shop_items set metadata_json = '{"hunger_gain":36,"affection_gain":42,"pose":"cheer","line_key":"penguin.feed.line.berry_tart"}'   where id = 'food_strawberry_cake';
update public.shop_items set metadata_json = '{"hunger_gain":44,"affection_gain":46,"pose":"happy","line_key":"penguin.feed.line.chowder"}'      where id = 'food_clam_chowder';
update public.shop_items set metadata_json = '{"hunger_gain":50,"affection_gain":50,"pose":"happy","line_key":"penguin.feed.line.salmon"}'       where id = 'food_salmon';

-- Align localized descriptions with the calibrated item effects.
update public.shop_items set description_i18n = '{"en": "A crisp bite-sized snack. +20 hunger, +8 affection.", "ja": "カリッと軽いおやつ。おなか+20、なかよし+8。", "ko": "바삭한 한입 간식. 배고픔+20, 애정+8.", "de": "Ein knuspriger Snack. +20 Hunger, +8 Zuneigung.", "fr": "Une petite bouchée croquante. +20 faim, +8 affection.", "es": "Un bocadito crujiente. +20 hambre, +8 cariño.", "zh": "酥脆一口小零食。饱腹+20，亲密度+8。"}'::jsonb where id = 'food_dried_fish';
update public.shop_items set description_i18n = '{"en": "Steaming mug with a tiny marshmallow. +26 hunger, +20 affection.", "ja": "マシュマロ浮かぶ温かいココア。おなか+26、なかよし+20。", "ko": "마시멜로가 동동 뜬 코코아. 배고픔+26, 애정+20.", "de": "Dampfende Tasse mit Marshmallow. +26 Hunger, +20 Zuneigung.", "fr": "Tasse fumante avec guimauve. +26 faim, +20 affection.", "es": "Taza humeante con nube dulce. +26 hambre, +20 cariño.", "zh": "飘着棉花糖的热可可。饱腹+26，亲密度+20。"}'::jsonb where id = 'food_cocoa';
update public.shop_items set description_i18n = '{"en": "Sweet baked tartlet. +35 hunger, +34 affection.", "ja": "甘酸っぱい焼きタルト。おなか+35、なかよし+34。", "ko": "달콤한 베리 타르트. 배고픔+35, 애정+34.", "de": "Süßes Beerentörtchen. +35 Hunger, +34 Zuneigung.", "fr": "Douce tartelette dorée. +35 faim, +34 affection.", "es": "Dulce tartaleta horneada. +35 hambre, +34 cariño.", "zh": "香甜浆果小挞。饱腹+35，亲密度+34。"}'::jsonb where id = 'food_berry_tart';
update public.shop_items set description_i18n = '{"en": "A penguin''s favorite feast! +50 hunger, +50 affection.", "ja": "ペンギンの大好物！おなか+50、なかよし+50。", "ko": "펭귄이 가장 좋아하는 특식! 배고픔+50, 애정+50.", "de": "Das Lieblingsfestmahl! +50 Hunger, +50 Zuneigung.", "fr": "Son festin préféré ! +50 faim, +50 affection.", "es": "¡Su festín favorito! +50 hambre, +50 cariño.", "zh": "小企鹅最爱的盛宴！饱腹+50，亲密度+50。"}'::jsonb where id = 'food_salmon';
update public.shop_items set description_i18n = '{"en": "Golden crispy shrimp on a fresh shiso leaf. +30 hunger, +27 affection.", "ja": "大葉にのった揚げたてサクサク海老天。おなか+30、なかよし+27。", "ko": "시소잎 위 바삭하게 튀긴 황금 새우튀김. 배고픔+30, 애정+27.", "de": "Goldbraun gebackene Garnele auf Shisoblatt. +30 Hunger, +27 Zuneigung.", "fr": "Crevette dorée croustillante sur feuille de shiso. +30 faim, +27 affection.", "es": "Langostino dorado crujiente sobre hoja verde. +30 hambre, +27 cariño.", "zh": "紫苏叶衬着的金黄酥脆炸大虾。饱腹+30，亲密度+27。"}'::jsonb where id = 'food_shrimp_tempura';
update public.shop_items set description_i18n = '{"en": "Velvety green tea latte with milk foam heart. +25 hunger, +23 affection.", "ja": "ミルクフォームのハートが浮かぶ抹茶ラテ。おなか+25、なかよし+23。", "ko": "하트 밀크폼이 올라간 부드러운 말차 라떼. 배고픔+25, 애정+23.", "de": "Samtiger Grüntee-Latte mit Milchschaumherz. +25 Hunger, +23 Zuneigung.", "fr": "Thé vert matcha velouté avec cœur de mousse. +25 faim, +23 affection.", "es": "Té verde matcha suave con espuma de leche. +25 hambre, +23 cariño.", "zh": "拉着奶泡爱心微苦回甘的热抹茶拿铁。饱腹+25，亲密度+23。"}'::jsonb where id = 'food_matcha_latte';
update public.shop_items set description_i18n = '{"en": "Fluffy double stack drizzled with golden honey. +38 hunger, +37 affection.", "ja": "バターがとろける二段重ねパンケーキ。おなか+38、なかよし+37。", "ko": "버터가 사르르 녹는 폭신한 두 겹 팬케이크. 배고픔+38, 애정+37.", "de": "Fluffiger Stapel mit Butter und Goldhonig. +38 Hunger, +37 Zuneigung.", "fr": "Pile moelleuse nappée de beurre et de miel. +38 faim, +37 affection.", "es": "Tortitas esponjosas con mantequilla y miel. +38 hambre, +37 cariño.", "zh": "融化着黄油方块的松软双层蜂蜜松饼。饱腹+38，亲密度+37。"}'::jsonb where id = 'food_honey_pancake';
update public.shop_items set description_i18n = '{"en": "Plump rice ball wrapped in crisp nori seaweed. +26 hunger, +17 affection.", "ja": "パリッと海苔で包んだふっくら鮭おにぎり。おなか+26、なかよし+17。", "ko": "바삭한 김으로 감싼 통통한 연어 주먹밥. 배고픔+26, 애정+17.", "de": "Reisbällchen im knusprigen Nori-Blatt. +26 Hunger, +17 Zuneigung.", "fr": "Boulette de riz garnie de saumon grillé. +26 faim, +17 affection.", "es": "Bola de arroz envuelta en alga nori crujiente. +26 hambre, +17 cariño.", "zh": "脆海苔裹着满满烤三文鱼肉的三角饭团。饱腹+26，亲密度+17。"}'::jsonb where id = 'food_onigiri_salmon';
update public.shop_items set description_i18n = '{"en": "Whipped cream sponge crowned with sweet berries. +36 hunger, +42 affection.", "ja": "真っ白な生クリームと完熟いちごのご褒美。おなか+36、なかよし+42。", "ko": "새하얀 생크림과 잘 익은 딸기 케이크. 배고픔+36, 애정+42.", "de": "Biskuit mit Schlagsahne und reifen Erdbeeren. +36 Hunger, +42 Zuneigung.", "fr": "Génoise légère à la crème fouettée et fraises. +36 faim, +42 affection.", "es": "Bizcocho con nata montada y fresas dulces. +36 hambre, +42 cariño.", "zh": "绵密鲜奶油顶着三颗红润草莓的圆蛋糕。饱腹+36，亲密度+42。"}'::jsonb where id = 'food_strawberry_cake';
update public.shop_items set description_i18n = '{"en": "Rich creamy seafood chowder in toasted sourdough. +44 hunger, +46 affection.", "ja": "香ばしい丸パンに入った濃厚クラムチャウダー。おなか+44、なかよし+46。", "ko": "노릇한 사워도우 빵 속 진한 조개 크림수프. 배고픔+44, 애정+46.", "de": "Cremige Muschelsuppe im gerösteten Sauerteiglaib. +44 Hunger, +46 Zuneigung.", "fr": "Velouté marin crémeux dans une miche dorée. +44 faim, +46 affection.", "es": "Crema marinera caliente en pan artesanal. +44 hambre, +46 cariño.", "zh": "烤得酥香的圆面包盛满奶白海鲜浓汤。饱腹+44，亲密度+46。"}'::jsonb where id = 'food_clam_chowder';
update public.shop_items set description_i18n = '{"en": "Warm fish-shaped waffle filled with sweet azuki. +22 hunger, +15 affection.", "ja": "しっぽまであんこが詰まった温かいたい焼き。おなか+22、なかよし+15。", "ko": "꼬리까지 팥앙금이 가득 찬 따끈한 붕어빵. 배고픔+22, 애정+15.", "de": "Warme Fischwaffel mit süßer Bohnenfüllung. +22 Hunger, +15 Zuneigung.", "fr": "Gaufre poisson fourrée aux haricots sucrés. +22 faim, +15 affection.", "es": "Gofre en forma de pez relleno de dulce. +22 hambre, +15 cariño.", "zh": "刚出炉热乎乎、连鱼尾都塞满红豆馅的鲷鱼烧。饱腹+22，亲密度+15。"}'::jsonb where id = 'food_taiyaki';
update public.shop_items set description_i18n = '{"en": "Jiggly retro pudding topped with cream & cherry. +24 hunger, +21 affection.", "ja": "さくらんぼとクリームが乗った固めプリン。おなか+24、なかよし+21。", "ko": "체리와 생크림을 올린 탱글한 레트로 푸딩. 배고픔+24, 애정+21.", "de": "Klassischer Pudding mit Sahne und Kirsche. +24 Hunger, +21 Zuneigung.", "fr": "Crème renversée rétro avec chantilly et cerise. +24 faim, +21 affection.", "es": "Flan clásico con nata montada y cereza. +24 hambre, +21 cariño.", "zh": "银碟上晃动着奶油花与红樱桃的焦糖布丁。饱腹+24，亲密度+21。"}'::jsonb where id = 'food_caramel_pudding';
update public.shop_items set description_i18n = '{"en": "Buttered artisan toast with lemon & silver sardines. +32 hunger, +31 affection.", "ja": "レモンを添えた香ばしいオイルサーディンパン。おなか+32、なかよし+31。", "ko": "레몬을 곁들인 고소한 버터 정어리 오픈토스트. 배고픔+32, 애정+31.", "de": "Knusperbrot mit Butter, Zitrone und Sardinen. +32 Hunger, +31 Zuneigung.", "fr": "Pain grillé beurré aux sardines et citron. +32 faim, +31 affection.", "es": "Pan tostado con mantequilla, limón y sardinas. +32 hambre, +31 cariño.", "zh": "抹满黄油、铺着银亮沙丁鱼与柠檬片的烤吐司。饱腹+32，亲密度+31。"}'::jsonb where id = 'food_sardine_toast';
update public.shop_items set description_i18n = '{"en": "Two-tier wooden feast! Instantly restores fullness to 100 (Energized buff) and grants +55 Bond XP.", "ja": "豪華な二段木箱弁当！すぐにおなか100（元気ボーナス）＆なかよし+55。", "ko": "푸짐한 2단 목제 도시락! 즉시 포만감 100(활력 버프) 회복 및 애정 +55.", "de": "Füllt Sättigung sofort auf 100 (Energie-Bonus) und gibt +55 XP.", "fr": "Restaure la satiété à 100 (bonus actif) et offre +55 XP d''affection.", "es": "Llena la saciedad a 100 al instante y otorga +55 XP de cariño.", "zh": "丰盛双层木盒便当！使用后饱腹直满 100（开启元气加成）并 +55 亲密经验。"}'::jsonb where id = 'item_energy_bento';
update public.shop_items set description_i18n = '{"en": "Wind up a gentle lullaby chime for your penguin to instantly earn +90 Bond XP.", "ja": "やさしい子守唄を奏でて、ペンギンとのなかよしXPをすぐに+90。", "ko": "다정한 자장가 멜로디를 들려주고 즉시 친밀도 XP를 +90 높입니다.", "de": "Spielt eine sanfte Melodie und schenkt sofort +90 Vertrauens-XP.", "fr": "Joue une douce mélodie pour gagner instantanément +90 XP.", "es": "Toca una dulce melodía para ganar +90 XP de cariño al instante.", "zh": "拧动发条为小企鹅奏响温柔星夜曲，立即增加 +90 亲密经验。"}'::jsonb where id = 'item_affection_musicbox';

-- ============================================================
-- MIGRATION: 0015_rebalance_pro_economy.sql
-- ============================================================
-- Rebalance Pro catalog pricing to a consistent 25% member discount.
-- Exclusive member-only items remain free and are intentionally excluded.
update public.sticker_packs
set pro_price_fish = greatest(1, round(regular_price_fish * 0.75)::int)
where regular_price_fish > 0
  and pro_price_fish > 0
  and not is_pro_exclusive;

update public.shop_items
set pro_price_fish = greatest(1, round(regular_price_fish * 0.75)::int)
where regular_price_fish > 0
  and pro_price_fish > 0
  and not is_pro_exclusive;

-- Explicit catalog assignments keep local contract parsers and SQL clients aligned.
update public.sticker_packs set pro_price_fish = 0 where slug = 'mood_basics';
update public.sticker_packs set pro_price_fish = 0 where slug = 'polar_bakery';
update public.sticker_packs set pro_price_fish = 225 where slug = 'cozy_winter';
update public.sticker_packs set pro_price_fish = 225 where slug = 'daily_life';
update public.sticker_packs set pro_price_fish = 180 where slug = 'starry_camp';
update public.sticker_packs set pro_price_fish = 195 where slug = 'pressed_botanicals';
update public.sticker_packs set pro_price_fish = 165 where slug = 'rainy_window';
update public.sticker_packs set pro_price_fish = 210 where slug = 'glacier_post';
update public.sticker_packs set pro_price_fish = 0 where slug = 'pro_scarf_club';
update public.sticker_packs set pro_price_fish = 195 where slug = 'ocean_friends';
update public.sticker_packs set pro_price_fish = 0 where slug = 'cozy_craft_desk';
update public.sticker_packs set pro_price_fish = 90 where slug = 'sage_washi';
update public.sticker_packs set pro_price_fish = 120 where slug = 'floral_washi_tapes';
update public.sticker_packs set pro_price_fish = 38 where slug = 'cream_frames';
update public.sticker_packs set pro_price_fish = 135 where slug = 'vintage_photo_frames';
update public.shop_items set pro_price_fish = 8 where id = 'food_dried_fish';
update public.shop_items set pro_price_fish = 15 where id = 'food_cocoa';
update public.shop_items set pro_price_fish = 23 where id = 'food_berry_tart';
update public.shop_items set pro_price_fish = 30 where id = 'food_salmon';
update public.shop_items set pro_price_fish = 19 where id = 'food_shrimp_tempura';
update public.shop_items set pro_price_fish = 17 where id = 'food_matcha_latte';
update public.shop_items set pro_price_fish = 24 where id = 'food_honey_pancake';
update public.shop_items set pro_price_fish = 14 where id = 'food_onigiri_salmon';
update public.shop_items set pro_price_fish = 26 where id = 'food_strawberry_cake';
update public.shop_items set pro_price_fish = 29 where id = 'food_clam_chowder';
update public.shop_items set pro_price_fish = 12 where id = 'food_taiyaki';
update public.shop_items set pro_price_fish = 15 where id = 'food_caramel_pudding';
update public.shop_items set pro_price_fish = 21 where id = 'food_sardine_toast';
update public.shop_items set pro_price_fish = 38 where id = 'outfit_head_bow';
update public.shop_items set pro_price_fish = 105 where id = 'outfit_head_beanie';
update public.shop_items set pro_price_fish = 98 where id = 'outfit_head_beret';
update public.shop_items set pro_price_fish = 90 where id = 'outfit_head_earmuffs';
update public.shop_items set pro_price_fish = 113 where id = 'outfit_head_flower_crown';
update public.shop_items set pro_price_fish = 0 where id = 'outfit_neck_sage';
update public.shop_items set pro_price_fish = 68 where id = 'outfit_neck_scarf';
update public.shop_items set pro_price_fish = 90 where id = 'outfit_neck_bell';
update public.shop_items set pro_price_fish = 71 where id = 'outfit_neck_bowtie';
update public.shop_items set pro_price_fish = 120 where id = 'outfit_neck_camera';
update public.shop_items set pro_price_fish = 135 where id = 'outfit_body_sweater';
update public.shop_items set pro_price_fish = 165 where id = 'outfit_body_raincoat';
update public.shop_items set pro_price_fish = 150 where id = 'outfit_body_cardigan';
update public.shop_items set pro_price_fish = 158 where id = 'outfit_body_overalls';
update public.shop_items set pro_price_fish = 83 where id = 'outfit_hand_pencil';
update public.shop_items set pro_price_fish = 120 where id = 'outfit_hand_lantern';
update public.shop_items set pro_price_fish = 94 where id = 'outfit_hand_teacup';
update public.shop_items set pro_price_fish = 150 where id = 'outfit_aura_star';
update public.shop_items set pro_price_fish = 180 where id = 'outfit_aura_snow';
update public.shop_items set pro_price_fish = 173 where id = 'outfit_aura_petals';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_seal';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_ice_tea';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_snow_globe';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_polaroid_aurora';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_knit_hat';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_star_lantern';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_crown_penguin';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_crystal_igloo';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_igloo_teapot';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_muffin';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_wooden_sled';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_message_bottle';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_sailor_collar';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_music_carousel';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_celestial_orrery';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_wings';
update public.shop_items set pro_price_fish = 38 where id = 'item_streak_freeze';
update public.shop_items set pro_price_fish = 19 where id = 'item_adventure_compass';
update public.shop_items set pro_price_fish = 41 where id = 'item_energy_bento';
update public.shop_items set pro_price_fish = 36 where id = 'item_gacha_voucher';
update public.shop_items set pro_price_fish = 49 where id = 'item_affection_musicbox';
update public.shop_items set pro_price_fish = 45 where id = 'gacha_antarctic_box';
update public.shop_items set pro_price_fish = 0 where id = 'pro_monthly_gift_item';
update public.shop_items set pro_price_fish = 135 where id = 'item_aurora_snow_charm';
update public.shop_items set pro_price_fish = 259 where id = 'bundle_artist_pip';
update public.shop_items set pro_price_fish = 285 where id = 'bundle_explorer_pip';
update public.shop_items set pro_price_fish = 64 where id = 'bundle_afternoon_tea';
update public.shop_items set pro_price_fish = 180 where id = 'decor_wallpaper_aurora';
update public.shop_items set pro_price_fish = 135 where id = 'decor_wallpaper_cozy_wood';
update public.shop_items set pro_price_fish = 105 where id = 'decor_floor_ice';
update public.shop_items set pro_price_fish = 120 where id = 'decor_floor_oak';
update public.shop_items set pro_price_fish = 165 where id = 'decor_window_arch';
update public.shop_items set pro_price_fish = 195 where id = 'decor_window_porthole';
update public.shop_items set pro_price_fish = 68 where id = 'decor_rug_cream';
update public.shop_items set pro_price_fish = 150 where id = 'decor_desk_birch';
update public.shop_items set pro_price_fish = 90 where id = 'decor_lamp_warm';
update public.shop_items set pro_price_fish = 60 where id = 'decor_plant_fern';
update public.shop_items set pro_price_fish = 210 where id = 'decor_shelf_jar';
update public.shop_items set pro_price_fish = 165 where id = 'decor_wallpaper_sage';
update public.shop_items set pro_price_fish = 128 where id = 'decor_floor_terracotta';
update public.shop_items set pro_price_fish = 188 where id = 'decor_window_stained';
update public.shop_items set pro_price_fish = 98 where id = 'decor_rug_starry';
update public.shop_items set pro_price_fish = 173 where id = 'decor_desk_walnut';
update public.shop_items set pro_price_fish = 113 where id = 'decor_lamp_lantern';
update public.shop_items set pro_price_fish = 75 where id = 'decor_plant_lavender';
update public.shop_items set pro_price_fish = 158 where id = 'decor_keepsake_gramophone';
update public.shop_items set pro_price_fish = 210 where id = 'decor_shelf_books';
update public.shop_items set pro_price_fish = 585 where id = 'bundle_aurora_cottage';
update public.shop_items set pro_price_fish = 566 where id = 'bundle_woodland_hygge';
update public.shop_items set pro_price_fish = 645 where id = 'bundle_sage_conservatory';
update public.shop_items set pro_price_fish = 285 where id = 'bundle_starlight_nook';

-- ============================================================
-- MIGRATION: 20261219115333_verified_store_entitlements.sql
-- ============================================================
-- Only the verifier may record a store response. Do not persist raw receipts.
alter function public.generate_display_code() set search_path = pg_catalog, public;
alter function public.touch_updated_at() set search_path = pg_catalog, public;
alter function public.economy_rules() set search_path = pg_catalog, public;
alter function public.assert_service_role() set search_path = pg_catalog, public;
alter function public.public_penguin_subset(jsonb) set search_path = pg_catalog, public;

create table if not exists public.verified_store_purchases (
    receipt_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    product_id text not null,
    expires_at timestamptz,
    active boolean not null,
    checked_at timestamptz not null
);
create index if not exists verified_store_user on public.verified_store_purchases(user_id);
alter table public.verified_store_purchases enable row level security;
revoke all on public.verified_store_purchases from public, anon, authenticated;

-- Track which receipt produced the projection so refunds cannot erase unrelated grants.
alter table public.user_profiles add column if not exists store_receipt_key text;
create or replace function public.service_record_store_purchase(
    p_user_id uuid, p_receipt_key text, p_product_id text, p_active boolean,
    p_expires_at timestamptz, p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
    lifetime boolean := p_product_id = 'peelpage.pro.lifetime';
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_product_id is null or p_product_id not in
        ('peelpage.pro.weekly','peelpage.pro.monthly','peelpage.pro.annual','peelpage.pro.yearly','peelpage.pro.lifetime')
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute'
       or p_active is null or (p_active and not lifetime and (p_expires_at is null or p_expires_at <= now()))
       or (lifetime and p_expires_at is not null) then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;
    select * into strict profile from public.user_profiles where id = p_user_id for update;
    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, p_user_id, p_product_id, p_expires_at, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        expires_at = excluded.expires_at, active = excluded.active, checked_at = excluded.checked_at
    where previous.user_id = excluded.user_id and previous.product_id = excluded.product_id
        and previous.checked_at < excluded.checked_at;
    if not found then
        if exists (select 1 from public.verified_store_purchases
                   where receipt_key = p_receipt_key and (user_id <> p_user_id or product_id <> p_product_id)) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object('status','stale');
    end if;

    select * into best from public.verified_store_purchases
    where user_id = p_user_id and active and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status','protected');
    end if;
    if best.receipt_key is not null then
        update public.user_profiles set is_pro = true, pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = p_user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles set is_pro = false, pro_expires_at = null, pro_source = 'none',
            store_receipt_key = null where id = p_user_id;
    end if;
    return jsonb_build_object('status','synced');
end;
$$;
revoke all on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) to service_role;
-- Retire the unbound status writer. Keep older migrations replayable.
revoke execute on function public.service_sync_pro_status(uuid,boolean,boolean,timestamptz,text) from service_role;

-- ============================================================
-- MIGRATION: 20261221161000_google_play_rtdn_and_linked_receipts.sql
-- ============================================================
-- Google Play RTDN deduplication and linked/voided receipt deactivation.
create table if not exists public.google_play_rtdn_events (
    message_id text primary key,
    notification_type text not null,
    receipt_key text,
    product_id text,
    event_time_ms bigint,
    status text not null,
    processed_at timestamptz not null default now()
);
create index if not exists google_play_rtdn_receipt_idx
    on public.google_play_rtdn_events(receipt_key);
alter table public.google_play_rtdn_events enable row level security;
revoke all on public.google_play_rtdn_events from public, anon, authenticated;

create or replace function public.service_record_rtdn_event(
    p_message_id text,
    p_notification_type text,
    p_receipt_key text,
    p_product_id text,
    p_event_time_ms bigint,
    p_status text
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
begin
    perform public.assert_service_role();
    if p_message_id is null or length(trim(p_message_id)) = 0
       or p_notification_type is null or length(trim(p_notification_type)) = 0
       or p_status is null or length(trim(p_status)) = 0 then
        raise exception 'INVALID_RTDN_EVENT';
    end if;

    insert into public.google_play_rtdn_events
        (message_id, notification_type, receipt_key, product_id, event_time_ms, status)
    values (
        trim(p_message_id),
        trim(p_notification_type),
        nullif(trim(coalesce(p_receipt_key, '')), ''),
        nullif(trim(coalesce(p_product_id, '')), ''),
        p_event_time_ms,
        trim(p_status)
    )
    on conflict (message_id) do nothing;

    if not found then
        return jsonb_build_object('status', 'duplicate');
    end if;
    return jsonb_build_object('status', 'recorded');
end;
$$;
revoke all on function public.service_record_rtdn_event(text,text,text,text,bigint,text) from public, anon, authenticated;
grant execute on function public.service_record_rtdn_event(text,text,text,text,bigint,text) to service_role;

create or replace function public.service_deactivate_store_receipt(
    p_receipt_key text,
    p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    target public.verified_store_purchases%rowtype;
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    select * into target from public.verified_store_purchases
    where receipt_key = p_receipt_key
    for update;

    if not found then
        return jsonb_build_object('status', 'not_found');
    end if;

    if target.checked_at >= p_checked_at then
        return jsonb_build_object('status', 'stale');
    end if;

    select * into strict profile from public.user_profiles
    where id = target.user_id
    for update;

    update public.verified_store_purchases
    set active = false,
        checked_at = p_checked_at
    where receipt_key = p_receipt_key;

    select * into best from public.verified_store_purchases
    where user_id = target.user_id and active and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc
    limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status', 'protected');
    end if;

    if best.receipt_key is not null then
        update public.user_profiles
        set is_pro = true,
            pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = target.user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles
        set is_pro = false,
            pro_expires_at = null,
            pro_source = 'none',
            store_receipt_key = null
        where id = target.user_id;
    end if;

    return jsonb_build_object('status', 'deactivated');
end;
$$;
revoke all on function public.service_deactivate_store_receipt(text,timestamptz) from public, anon, authenticated;
grant execute on function public.service_deactivate_store_receipt(text,timestamptz) to service_role;

-- ============================================================
-- MIGRATION: 20261221170000_pricing_tiers_and_winback.sql
-- ============================================================
-- Update paywall pricing tiers, winback offer SKU whitelist, and remote config defaults.
insert into public.app_remote_config (config_key, config_value, description)
values (
    'paywall_config',
    '{
      "default_trial_days": 7,
      "highlight_plan": "annual",
      "show_weekly_option": false,
      "show_lifetime_option": true,
      "winback_cooldown_days": 30,
      "annual_display": "$29.99",
      "annual_winback_display": "$19.99",
      "monthly_display": "$6.99",
      "weekly_display": "$3.99",
      "lifetime_display": "$99.99",
      "starter_pack_display": "$1.99"
    }'::jsonb,
    'Paywall display and winback defaults when store prices are unavailable'
)
on conflict (config_key) do update set
    config_value = excluded.config_value,
    description = excluded.description,
    updated_at = now();

create or replace function public.service_record_store_purchase(
    p_user_id uuid, p_receipt_key text, p_product_id text, p_active boolean,
    p_expires_at timestamptz, p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
    lifetime boolean := p_product_id = 'peelpage.pro.lifetime';
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_product_id is null or p_product_id not in
        ('peelpage.pro.weekly','peelpage.pro.monthly','peelpage.pro.annual','peelpage.pro.annual.winback','peelpage.pro.yearly','peelpage.pro.lifetime')
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute'
       or p_active is null or (p_active and not lifetime and (p_expires_at is null or p_expires_at <= now()))
       or (lifetime and p_expires_at is not null) then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;
    select * into strict profile from public.user_profiles where id = p_user_id for update;
    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, p_user_id, p_product_id, p_expires_at, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        expires_at = excluded.expires_at, active = excluded.active, checked_at = excluded.checked_at
    where previous.user_id = excluded.user_id and previous.product_id = excluded.product_id
        and previous.checked_at < excluded.checked_at;
    if not found then
        if exists (select 1 from public.verified_store_purchases
                   where receipt_key = p_receipt_key and (user_id <> p_user_id or product_id <> p_product_id)) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object('status','stale');
    end if;

    select * into best from public.verified_store_purchases
    where user_id = p_user_id and active and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status','protected');
    end if;
    if best.receipt_key is not null then
        update public.user_profiles set is_pro = true, pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = p_user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles set is_pro = false, pro_expires_at = null, pro_source = 'none',
            store_receipt_key = null where id = p_user_id;
    end if;
    return jsonb_build_object('status','synced');
end;
$$;
revoke all on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) to service_role;

-- ============================================================
-- MIGRATION: 20261222010000_launch_readiness_hardening.sql
-- ============================================================
-- Google Play launch readiness: account deletion FK safety, starter pack server grant,
-- remote client ops controls, and friend content reporting.

-- 1. Preserve compliance audit logs and pseudonymized store receipt hashes upon account deletion.
alter table public.admin_audit_logs
    drop constraint if exists admin_audit_logs_target_user_id_fkey;
alter table public.admin_audit_logs
    add constraint admin_audit_logs_target_user_id_fkey
    foreign key (target_user_id) references public.user_profiles(id) on delete set null;

alter table public.verified_store_purchases
    alter column user_id drop not null;
alter table public.verified_store_purchases
    drop constraint if exists verified_store_purchases_user_id_fkey;
alter table public.verified_store_purchases
    add constraint verified_store_purchases_user_id_fkey
    foreign key (user_id) references public.user_profiles(id) on delete set null;

create or replace function public.service_prepare_account_deletion(
    p_user_id uuid
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_deleted boolean := false;
begin
    perform public.assert_service_role();
    if p_user_id is null then
        raise exception 'INVALID_USER_ID';
    end if;

    update public.verified_store_purchases
    set active = false,
        user_id = null,
        checked_at = greatest(checked_at, now())
    where user_id = p_user_id;

    update public.admin_audit_logs
    set target_user_id = null
    where target_user_id = p_user_id;

    delete from public.user_profiles
    where id = p_user_id;
    v_deleted := found;

    return jsonb_build_object(
        'status', 'prepared',
        'deleted_profile', v_deleted
    );
end;
$$;
revoke all on function public.service_prepare_account_deletion(uuid) from public, anon, authenticated;
grant execute on function public.service_prepare_account_deletion(uuid) to service_role;

-- 2. Exclude non-Pro starter pack receipts from Pro entitlement projections and add atomic starter pack grant.
create or replace function public.service_record_store_purchase(
    p_user_id uuid, p_receipt_key text, p_product_id text, p_active boolean,
    p_expires_at timestamptz, p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
    lifetime boolean := p_product_id = 'peelpage.pro.lifetime';
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_product_id is null or p_product_id not in
        ('peelpage.pro.weekly','peelpage.pro.monthly','peelpage.pro.annual','peelpage.pro.annual.winback','peelpage.pro.yearly','peelpage.pro.lifetime')
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute'
       or p_active is null or (p_active and not lifetime and (p_expires_at is null or p_expires_at <= now()))
       or (lifetime and p_expires_at is not null) then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;
    select * into strict profile from public.user_profiles where id = p_user_id for update;
    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, p_user_id, p_product_id, p_expires_at, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        expires_at = excluded.expires_at, active = excluded.active, checked_at = excluded.checked_at
    where previous.user_id = excluded.user_id and previous.product_id = excluded.product_id
        and previous.checked_at < excluded.checked_at;
    if not found then
        if exists (select 1 from public.verified_store_purchases
                   where receipt_key = p_receipt_key and (user_id is distinct from p_user_id or product_id <> p_product_id)) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object('status','stale');
    end if;

    select * into best from public.verified_store_purchases
    where user_id = p_user_id
      and product_id <> 'peelpage.pack.starter'
      and active
      and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status','protected');
    end if;
    if best.receipt_key is not null then
        update public.user_profiles set is_pro = true, pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = p_user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles set is_pro = false, pro_expires_at = null, pro_source = 'none',
            store_receipt_key = null where id = p_user_id;
    end if;
    return jsonb_build_object('status','synced');
end;
$$;
revoke all on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) to service_role;

create or replace function public.service_record_starter_pack_purchase(
    p_user_id uuid,
    p_receipt_key text,
    p_active boolean,
    p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    profile public.user_profiles%rowtype;
    v_idem_key text := 'starter_pack:' || p_user_id::text;
    v_already_granted boolean := false;
    v_new_balance integer;
begin
    perform public.assert_service_role();
    if p_user_id is null
       or p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_active is null
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    select * into strict profile from public.user_profiles where id = p_user_id for update;

    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, p_user_id, 'peelpage.pack.starter', null, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        active = excluded.active,
        checked_at = excluded.checked_at
    where previous.user_id = excluded.user_id
      and previous.product_id = 'peelpage.pack.starter'
      and previous.checked_at < excluded.checked_at;

    if not found then
        if exists (
            select 1 from public.verified_store_purchases
            where receipt_key = p_receipt_key
              and (user_id is distinct from p_user_id or product_id <> 'peelpage.pack.starter')
        ) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object(
            'status', 'stale',
            'granted', false,
            'fish_balance', profile.fish_balance,
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    if not p_active then
        return jsonb_build_object(
            'status', 'deactivated',
            'granted', false,
            'fish_balance', profile.fish_balance,
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    select exists(
        select 1 from public.fish_ledger where idempotency_key = v_idem_key
    ) into v_already_granted;

    if v_already_granted then
        return jsonb_build_object(
            'status', 'already_granted',
            'granted', false,
            'fish_balance', profile.fish_balance,
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    v_new_balance := public.apply_fish_delta(
        p_user_id,
        150,
        'starter_pack',
        v_idem_key,
        'peelpage.pack.starter',
        'starter_pack'
    );

    insert into public.user_items (user_id, item_id, quantity)
    values (p_user_id, 'outfit_head_beret', 1)
    on conflict (user_id, item_id) do nothing;

    insert into public.user_items (user_id, item_id, quantity)
    values (p_user_id, 'item_gacha_voucher', 1)
    on conflict (user_id, item_id) do update
    set quantity = public.user_items.quantity + 1,
        updated_at = now();

    return jsonb_build_object(
        'status', 'synced',
        'granted', true,
        'fish_balance', v_new_balance,
        'product_id', 'peelpage.pack.starter'
    );
end;
$$;
revoke all on function public.service_record_starter_pack_purchase(uuid,text,boolean,timestamptz) from public, anon, authenticated;
grant execute on function public.service_record_starter_pack_purchase(uuid,text,boolean,timestamptz) to service_role;

create or replace function public.service_deactivate_store_receipt(
    p_receipt_key text,
    p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    target public.verified_store_purchases%rowtype;
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    select * into target from public.verified_store_purchases
    where receipt_key = p_receipt_key
    for update;

    if not found then
        return jsonb_build_object('status', 'not_found');
    end if;

    if target.checked_at >= p_checked_at then
        return jsonb_build_object('status', 'stale');
    end if;

    update public.verified_store_purchases
    set active = false,
        checked_at = p_checked_at
    where receipt_key = p_receipt_key;

    if target.user_id is null or target.product_id = 'peelpage.pack.starter' then
        return jsonb_build_object('status', 'deactivated');
    end if;

    select * into strict profile from public.user_profiles
    where id = target.user_id
    for update;

    select * into best from public.verified_store_purchases
    where user_id = target.user_id
      and product_id <> 'peelpage.pack.starter'
      and active
      and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc
    limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status', 'protected');
    end if;

    if best.receipt_key is not null then
        update public.user_profiles
        set is_pro = true,
            pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = target.user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles
        set is_pro = false,
            pro_expires_at = null,
            pro_source = 'none',
            store_receipt_key = null
        where id = target.user_id;
    end if;

    return jsonb_build_object('status', 'deactivated');
end;
$$;
revoke all on function public.service_deactivate_store_receipt(text,timestamptz) from public, anon, authenticated;
grant execute on function public.service_deactivate_store_receipt(text,timestamptz) to service_role;

-- 3. Remote client ops kill switches, ad frequency caps, version gate, and maintenance controls.
insert into public.app_remote_config (config_key, config_value, description)
values (
    'client_ops_config',
    '{
      "ads_enabled": true,
      "splash_ads_enabled": true,
      "interstitial_ads_enabled": true,
      "rewarded_ads_enabled": true,
      "intro_ad_free_sessions": 3,
      "hot_start_splash_cooldown_seconds": 60,
      "interstitial_cooldown_seconds": 60,
      "interstitial_daily_cap": 12,
      "min_supported_android_version_code": 1,
      "min_supported_ios_build": 1,
      "maintenance_mode": false,
      "maintenance_message_i18n": {
        "en": "PeelPage is undergoing brief maintenance. Your local journal remains safely available on this device.",
        "ja": "PeelPageは現在メンテナンス中です。端末内の日記はそのままご利用いただけます。",
        "ko": "PeelPage가 잠시 점검 중입니다. 기기에 저장된 일기는 안전하게 보관되어 있습니다.",
        "de": "PeelPage wird kurz gewartet. Dein lokales Tagebuch bleibt sicher auf diesem Gerät verfügbar.",
        "fr": "PeelPage est en courte maintenance. Votre journal local reste disponible sur cet appareil.",
        "es": "PeelPage está en breve mantenimiento. Tu diario local sigue disponible de forma segura en este dispositivo.",
        "zh": "PeelPage 正在进行短暂维护，本机手账内容不受影响。"
      }
    }'::jsonb,
    'Remote ad switches, frequency controls, minimum version gate, and maintenance notice'
)
on conflict (config_key) do nothing;

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to anon, authenticated
using (
    config_key in (
        'economy_rules',
        'paywall_config',
        'reward_rules',
        'quest_definitions',
        'achievement_definitions',
        'client_ops_config'
    )
);

-- 4. Lightweight social abuse reporting for friend penguin nicknames.
create table if not exists public.user_reports (
    id uuid primary key default gen_random_uuid(),
    reporter_id uuid references public.user_profiles(id) on delete set null,
    target_user_id uuid references public.user_profiles(id) on delete set null,
    reason text not null default 'inappropriate_name',
    reported_name text,
    created_at timestamptz not null default now()
);
create index if not exists idx_user_reports_target on public.user_reports(target_user_id, created_at desc);
create index if not exists idx_user_reports_reporter on public.user_reports(reporter_id, created_at desc);
alter table public.user_reports enable row level security;
revoke all on public.user_reports from public, anon, authenticated;

create or replace function public.friend_report(
    p_friend_id uuid,
    p_reason text default 'inappropriate_name'
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_me uuid := auth.uid();
    v_reason text := left(coalesce(nullif(trim(p_reason), ''), 'inappropriate_name'), 64);
    v_target_name text;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    select left(coalesce(penguin_state->>'name', ''), 48)
    into v_target_name
    from public.user_profiles
    where id = p_friend_id;

    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.user_reports
        where reporter_id = v_me
          and target_user_id = p_friend_id
          and created_at > now() - interval '24 hours'
    ) then
        return jsonb_build_object('status', 'already_reported', 'friend_id', p_friend_id);
    end if;

    insert into public.user_reports (reporter_id, target_user_id, reason, reported_name)
    values (v_me, p_friend_id, v_reason, nullif(v_target_name, ''));

    return jsonb_build_object('status', 'reported', 'friend_id', p_friend_id);
end;
$$;
revoke all on function public.friend_report(uuid,text) from public, anon, authenticated;
grant execute on function public.friend_report(uuid,text) to authenticated;

-- ============================================================
-- MIGRATION: 20261222020000_security_anti_abuse_hardening.sql
-- ============================================================
-- PeelPage Security & Anti-Abuse Hardening Migration
-- Covers:
-- 1. Fix assert_service_role() inside SECURITY DEFINER functions (session_user + auth.role()).
-- 2. Add server-side distributed admin rate-limit & idempotency tables/RPCs for Cloud Run multi-instance.
-- 3. Close sliding-window streak replay & backdated seasonal event point exploits in claim_journal_reward / claim_event_tier.
-- 4. Harden claim_reward (mood_jar month window, achievement verification, quest backdate guard, return_gift 7d cooldown, key length bounds).
-- 5. Add daily quota & platform allowlist to record_analytics_events; guard client updates to user_profiles columns.
-- 6. Reclaim starter pack fish/items on refund in service_deactivate_store_receipt.
-- 7. Harden claim_announcement_gift (ordering, max_owned, user-scoped idempotency).
-- 8. Harden social RPCs (friend_report relationship & rate limit, friend_request caps, outgoing_requests privacy, save_penguin_state & public_penguin_subset bounds).
-- 9. Restrict consume_item to food/consumable items (prevent bundle repurchase arbitrage).
-- 10. Harden stickers storage bucket limits and revoke public execute on generate_display_code().

-- ============================================================
-- 1. Fix assert_service_role()
-- ============================================================
create or replace function public.assert_service_role()
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_role text := coalesce(auth.role(), '');
begin
    if v_role = 'service_role' then
        return;
    end if;
    -- Any non-empty JWT role other than service_role (anon / authenticated) is strictly forbidden.
    if v_role <> '' then
        raise exception 'FORBIDDEN';
    end if;
    -- Direct SQL maintenance sessions must connect as postgres / supabase_admin, never authenticator.
    if session_user not in ('postgres', 'supabase_admin') then
        raise exception 'FORBIDDEN';
    end if;
end;
$$;

revoke all on function public.assert_service_role() from public, anon, authenticated;
grant execute on function public.assert_service_role() to service_role;

-- ============================================================
-- 2. Distributed Admin Rate Limiting & Idempotency Persistence
-- ============================================================
create table if not exists public.admin_rate_limits (
    bucket_key text primary key,
    attempts integer not null default 0 check (attempts >= 0),
    window_reset_at timestamptz not null,
    updated_at timestamptz not null default now()
);

create index if not exists idx_admin_rate_limits_reset on public.admin_rate_limits(window_reset_at);
alter table public.admin_rate_limits enable row level security;
revoke all on public.admin_rate_limits from public, anon, authenticated;

create or replace function public.service_check_admin_rate_limit(
    p_bucket_key text,
    p_max_attempts integer default 5,
    p_window_seconds integer default 600,
    p_mode text default 'check'
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_key text := left(btrim(coalesce(p_bucket_key, '')), 160);
    v_max integer := greatest(1, least(coalesce(p_max_attempts, 5), 100));
    v_window integer := greatest(10, least(coalesce(p_window_seconds, 600), 86400));
    v_mode text := lower(coalesce(p_mode, 'check'));
    v_now timestamptz := now();
    v_row public.admin_rate_limits%rowtype;
    v_attempts integer := 0;
    v_reset_at timestamptz := v_now + make_interval(secs => v_window);
    v_retry_after integer := 0;
begin
    perform public.assert_service_role();
    if v_key = '' or v_key ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_BUCKET_KEY';
    end if;

    delete from public.admin_rate_limits
    where window_reset_at <= v_now - interval '1 hour';

    if v_mode = 'clear' then
        delete from public.admin_rate_limits where bucket_key = v_key;
        return jsonb_build_object('allowed', true, 'attempts', 0, 'retry_after_seconds', 0);
    end if;

    select * into v_row
    from public.admin_rate_limits
    where bucket_key = v_key
    for update;

    if v_mode = 'record_failure' then
        if not found or v_row.window_reset_at <= v_now then
            v_attempts := 1;
            v_reset_at := v_now + make_interval(secs => v_window);
            insert into public.admin_rate_limits (bucket_key, attempts, window_reset_at, updated_at)
            values (v_key, v_attempts, v_reset_at, v_now)
            on conflict (bucket_key) do update
                set attempts = excluded.attempts,
                    window_reset_at = excluded.window_reset_at,
                    updated_at = v_now;
        else
            v_attempts := v_row.attempts + 1;
            v_reset_at := v_row.window_reset_at;
            update public.admin_rate_limits
            set attempts = v_attempts,
                updated_at = v_now
            where bucket_key = v_key;
        end if;
    else
        if not found or v_row.window_reset_at <= v_now then
            return jsonb_build_object('allowed', true, 'attempts', 0, 'retry_after_seconds', 0);
        end if;
        v_attempts := v_row.attempts;
        v_reset_at := v_row.window_reset_at;
    end if;

    if v_attempts >= v_max then
        v_retry_after := greatest(1, ceil(extract(epoch from (v_reset_at - v_now)))::integer);
        return jsonb_build_object(
            'allowed', false,
            'attempts', v_attempts,
            'retry_after_seconds', v_retry_after
        );
    end if;

    return jsonb_build_object(
        'allowed', true,
        'attempts', v_attempts,
        'retry_after_seconds', 0
    );
end;
$$;

revoke all on function public.service_check_admin_rate_limit(text, integer, integer, text) from public, anon, authenticated;
grant execute on function public.service_check_admin_rate_limit(text, integer, integer, text) to service_role;

create table if not exists public.admin_idempotency_keys (
    idempotency_key text primary key,
    scope text not null,
    expires_at timestamptz not null,
    created_at timestamptz not null default now()
);

create index if not exists idx_admin_idempotency_keys_expires on public.admin_idempotency_keys(expires_at);
alter table public.admin_idempotency_keys enable row level security;
revoke all on public.admin_idempotency_keys from public, anon, authenticated;

create or replace function public.service_claim_admin_idempotency_key(
    p_scope text,
    p_nonce text,
    p_ttl_seconds integer default 600
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_scope text := left(btrim(coalesce(p_scope, '')), 64);
    v_nonce text := btrim(coalesce(p_nonce, ''));
    v_ttl integer := greatest(30, least(coalesce(p_ttl_seconds, 600), 86400));
    v_now timestamptz := now();
    v_key text;
    v_claimed boolean := false;
begin
    perform public.assert_service_role();
    if v_scope = '' or length(v_nonce) < 8 or length(v_nonce) > 128
       or v_scope ~ E'[\\x00-\\x1f\\x7f]' or v_nonce ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_IDEMPOTENCY_KEY';
    end if;

    v_key := v_scope || ':' || v_nonce;
    delete from public.admin_idempotency_keys
    where expires_at <= v_now;

    insert into public.admin_idempotency_keys (idempotency_key, scope, expires_at, created_at)
    values (v_key, v_scope, v_now + make_interval(secs => v_ttl), v_now)
    on conflict (idempotency_key) do nothing;

    v_claimed := found;
    return jsonb_build_object('claimed', v_claimed);
end;
$$;

revoke all on function public.service_claim_admin_idempotency_key(text, text, integer) from public, anon, authenticated;
grant execute on function public.service_claim_admin_idempotency_key(text, text, integer) to service_role;

-- ============================================================
-- 3. Harden claim_journal_reward & claim_event_tier
-- ============================================================
create or replace function public.claim_journal_reward(
    p_date_key text,
    p_entry_id text,
    p_streak_days integer default null,
    p_entry_kind text default 'full_journal'
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_date_key text := btrim(coalesce(p_date_key, ''), E' \t\n\r\f\v');
    v_entry_id text := btrim(coalesce(p_entry_id, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_date date;
    v_today_utc date;
    v_earliest_allowed date;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_total_count integer;
    v_full_count integer;
    v_daily_cap integer;
    v_entry_kind text := case when p_entry_kind = 'quick_checkin' then 'quick_checkin' else 'full_journal' end;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_existing_journal_user uuid;
    v_awarded_new boolean := false;
    v_streak_start text;
    v_legacy_streak_key text;
    v_legacy_user_streak_key text;
    v_streak_key text;
    v_computed_streak integer := 0;
    v_cursor date;
    v_steps integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_date_key is null
       or p_date_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_date_key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       or p_entry_id is null
       or p_entry_id ~ E'[\\x00-\\x1f\\x7f]'
       or length(v_entry_id) < 4
       or length(v_entry_id) > 128 then
        raise exception 'BAD_DATE';
    end if;

    begin
        v_date := v_date_key::date;
    exception when others then
        raise exception 'BAD_DATE';
    end;
    if to_char(v_date, 'YYYY-MM-DD') <> v_date_key then
        raise exception 'BAD_DATE';
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    if v_date > v_today_utc + 1 then
        raise exception 'BAD_DATE';
    end if;
    if v_date < v_today_utc - 14 then
        raise exception 'REWARD_EXPIRED';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- Prevent brand-new accounts from backfilling 14 days prior to account creation.
    v_earliest_allowed := greatest(v_today_utc - 14, (v_profile.created_at at time zone 'UTC')::date - 1);
    if v_date < v_earliest_allowed then
        raise exception 'REWARD_EXPIRED';
    end if;

    v_rules := public.economy_rules();
    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.25) else 1 end;

    v_journal_key := (case when v_entry_kind = 'quick_checkin' then 'checkin:' else 'journal:' end) || v_date_key || ':' || v_entry_id;
    select user_id into v_existing_journal_user
    from public.fish_ledger
    where idempotency_key = v_journal_key;

    if found and v_existing_journal_user <> v_user_id then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    if not found then
        select
            count(*),
            count(*) filter (where idempotency_key like 'journal:%'),
            coalesce(sum(delta), 0)
          into v_total_count, v_full_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || v_date_key;

        if v_entry_kind = 'quick_checkin' then
            v_base := case when v_total_count = 0
                then coalesce((v_rules->>'quick_checkin_fish')::int, 10)
                else 0 end;
        else
            if v_total_count = 0 then
                v_base := coalesce((v_rules->>'daily_first_journal_fish')::int, 30);
            elsif v_full_count = 0 then
                v_base := greatest(
                    0,
                    coalesce((v_rules->>'daily_first_journal_fish')::int, 30)
                        - coalesce((v_rules->>'quick_checkin_fish')::int, 10)
                );
            else
                v_base := coalesce((v_rules->>'extra_journal_fish')::int, 10);
            end if;
        end if;

        v_scaled := round(v_base * v_multiplier);
        v_daily_cap := case when v_is_pro
            then greatest(
                coalesce((v_rules->>'daily_journal_fish_cap')::int, 60),
                coalesce((v_rules->>'pro_daily_journal_fish_cap')::int, 75)
            )
            else coalesce((v_rules->>'daily_journal_fish_cap')::int, 60)
        end;
        v_room := greatest(0, v_daily_cap - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || v_date_key, v_entry_kind
            );
            v_awarded_new := true;
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));

            -- Only credit seasonal event points when the journal day itself lies within the event window.
            with awarded as (
                insert into public.user_event_daily_points (user_id, event_id, day_key, points_awarded)
                select v_user_id, e.id, v_date_key, 20
                from public.seasonal_events e
                where e.is_active
                  and now() between e.available_from and e.available_until
                  and v_date between (e.available_from at time zone 'UTC')::date and (e.available_until at time zone 'UTC')::date
                on conflict do nothing returning event_id
            )
            insert into public.user_event_progress (user_id, event_id, points)
            select v_user_id, event_id, 20 from awarded
            on conflict (user_id, event_id) do update set points = public.user_event_progress.points + 20;
        end if;
    else
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    end if;

    -- Compute streak directly from server ledger (day: refs) + streak_freezes.
    v_cursor := v_date;
    while v_steps < 3650 loop
        exit when not exists (
            select 1
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward'
              and ref_id = 'day:' || to_char(v_cursor, 'YYYY-MM-DD')
            union all
            select 1
            from public.streak_freezes
            where user_id = v_user_id
              and day_key = to_char(v_cursor, 'YYYY-MM-DD')
        );
        v_computed_streak := v_computed_streak + 1;
        v_cursor := v_cursor - 1;
        v_steps := v_steps + 1;
    end loop;

    -- Only award streak milestones on fresh (non-replay) claims for current/yesterday dates,
    -- keyed by the contiguous streak start date to prevent sliding-window backfill farming.
    if v_awarded_new
       and v_date >= v_today_utc - 1
       and v_computed_streak > 0
       and v_computed_streak % 7 = 0 then
        v_streak_start := to_char(v_date - (v_computed_streak - 1), 'YYYY-MM-DD');
        v_legacy_streak_key := 'streak7:' || v_date_key || ':' || v_computed_streak::text;
        v_legacy_user_streak_key := 'streak7:' || v_user_id::text || ':' || v_date_key || ':' || v_computed_streak::text;
        v_streak_key := 'streak7s:' || v_user_id::text || ':' || v_streak_start || ':' || v_computed_streak::text;
        if not exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and (
                  idempotency_key in (v_streak_key, v_legacy_user_streak_key, v_legacy_streak_key)
                  or (
                      reason_type = 'streak_bonus'
                      and created_at >= now() - interval '6 days'
                  )
              )
        ) then
            v_fish := coalesce((v_rules->>'streak_7_bonus_fish')::int, 100);
            if v_fish > 0 then
                v_balance := public.apply_fish_delta(
                    v_user_id, v_fish, 'streak_bonus', v_streak_key, 'streak:' || v_computed_streak::text, null
                );
                v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                    'delta', v_fish, 'reason_type', 'streak_bonus', 'idempotency_key', v_streak_key, 'balance', v_balance
                ));
            end if;
        end if;
    end if;

    select fish_balance into v_balance from public.user_profiles where id = v_user_id;
    return jsonb_build_object(
        'grants', v_grants,
        'fish_balance', v_balance,
        'computed_streak', v_computed_streak
    );
end;
$$;

revoke all on function public.claim_journal_reward(text, text, integer, text) from public, anon, authenticated;
grant execute on function public.claim_journal_reward(text, text, integer, text) to authenticated;

create or replace function public.claim_event_tier(
    p_event_id text,
    p_tier integer,
    p_track text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_event_id text := btrim(coalesce(p_event_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_ledger_user uuid;
    v_event public.seasonal_events%rowtype;
    v_progress public.user_event_progress%rowtype;
    v_ledger_points integer := 0;
    v_tier_obj jsonb;
    v_points_req integer;
    v_fish integer := 0;
    v_item_id text;
    v_item_stackable boolean;
    v_item_max_owned integer;
    v_is_pro boolean;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_event_id is null
       or p_event_id ~ E'[\\x00-\\x1f\\x7f]'
       or v_event_id = ''
       or length(v_event_id) > 128
       or p_tier is null
       or p_track is null
       or p_track not in ('free', 'pro')
       or length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_event
    from public.seasonal_events
    where id = v_event_id
      and is_active = true
      and now() between available_from and available_until;

    if not found then
        raise exception 'EVENT_NOT_ACTIVE';
    end if;

    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if p_track = 'pro' and not v_is_pro then
        raise exception 'PRO_REQUIRED';
    end if;

    select elem into v_tier_obj
    from jsonb_array_elements(v_event.tiers) as elem
    where (elem->>'tier')::integer = p_tier
    limit 1;

    if v_tier_obj is null then
        raise exception 'TIER_NOT_FOUND';
    end if;

    -- Reconcile points only for journal_reward days whose day_key itself falls inside the event window.
    select (count(distinct ref_id) * 20)::integer into v_ledger_points
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = 'journal_reward'
      and ref_id ~ '^day:[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      and created_at >= v_event.available_from
      and created_at <= v_event.available_until
      and substring(ref_id from 5)::date between (v_event.available_from at time zone 'UTC')::date
                                             and (v_event.available_until at time zone 'UTC')::date;

    insert into public.user_event_progress (user_id, event_id, points)
    values (v_user_id, v_event_id, coalesce(v_ledger_points, 0))
    on conflict (user_id, event_id) do update
        set points = greatest(public.user_event_progress.points, excluded.points);

    select * into v_progress
    from public.user_event_progress
    where user_id = v_user_id and event_id = v_event_id
    for update;

    v_points_req := coalesce((v_tier_obj->>'points_required')::integer, 0);
    if v_progress.points < v_points_req then
        raise exception 'INSUFFICIENT_EVENT_POINTS';
    end if;

    if p_track = 'free' then
        if p_tier = any(v_progress.claimed_free_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'free_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'free_reward_item_id';
        update public.user_event_progress
        set claimed_free_tiers = array_append(claimed_free_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    elsif p_track = 'pro' then
        if p_tier = any(v_progress.claimed_pro_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'pro_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'pro_reward_item_id';
        update public.user_event_progress
        set claimed_pro_tiers = array_append(claimed_pro_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    else
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, 'seasonal_event', v_idem_key, v_event_id || ':' || p_track || ':' || p_tier, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_item_id is not null and v_item_id <> '' then
        select stackable, max_owned into v_item_stackable, v_item_max_owned
        from public.shop_items
        where id = v_item_id;

        if found then
            insert into public.user_items (user_id, item_id, quantity)
            values (v_user_id, v_item_id, 1)
            on conflict (user_id, item_id) do update
                set quantity = case
                    when v_item_stackable then
                        case
                            when v_item_max_owned is not null
                            then greatest(public.user_items.quantity, least(v_item_max_owned, public.user_items.quantity + 1))
                            else public.user_items.quantity + 1
                        end
                    else greatest(1, public.user_items.quantity)
                end;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'delta', v_fish,
        'item_id', v_item_id,
        'points', v_progress.points,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_event_tier(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.claim_event_tier(text, integer, text, text) to authenticated;

-- ============================================================
-- 4. Harden claim_reward (mood_jar window, achievement verification, quest backdate, return_gift cooldown)
-- ============================================================
create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_reason text := lower(btrim(coalesce(p_reason, ''), E' \t\n\r\f\v'));
    v_canonical_reason text;
    v_ref_id text := nullif(btrim(coalesce(p_ref_id, ''), E' \t\n\r\f\v'), '');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_user_id uuid;
    v_rules jsonb;
    v_rule jsonb;
    v_defs jsonb;
    v_ach_elem jsonb;
    v_ach_metric text;
    v_ach_threshold integer;
    v_metric_value integer := 0;
    v_today_utc date;
    v_today_utc_text text;
    v_current_month text;
    v_prev_month text;
    v_earliest_quest_date date;
    v_quest_day text;
    v_quest_date date;
    v_quest_id text;
    v_canonical_quest_ref text;
    v_custom_fish integer;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_reason) < 2
       or length(v_reason) > 64
       or length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or length(coalesce(v_ref_id, '')) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    if v_reason in (
        'gacha_refund',
        'seasonal_event',
        'friend_greeting',
        'penguin_level_gift',
        'penguin_level_gift_double',
        'welcome_gift',
        'journal_reward',
        'streak_bonus',
        'announcement_gift',
        'admin_adjust',
        'starter_pack'
    ) then
        raise exception 'INTERNAL_REWARD_REASON';
    end if;

    if coalesce(p_reason, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    if v_reason not in (
        'quest',
        'achievement',
        'adventure_return',
        'adventure_reward',
        'mood_jar',
        'return_gift',
        'penguin_energized_bonus',
        'ad_fish_topup'
    ) then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_canonical_reason := case
        when v_reason = 'adventure_reward' then 'adventure_return'
        else v_reason
    end;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select user_id into v_existing_user_id
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    v_today_utc_text := to_char(v_today_utc, 'YYYY-MM-DD');

    if v_canonical_reason = 'adventure_return' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type in ('adventure_return', 'adventure_reward')
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    elsif v_canonical_reason = 'mood_jar' then
        v_current_month := to_char(now() at time zone 'UTC', 'YYYY-MM');
        v_prev_month := to_char((date_trunc('month', now() at time zone 'UTC') - interval '1 day'), 'YYYY-MM');
        if v_ref_id is null
           or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]'
           or v_ref_id !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
           or v_ref_id not in (v_current_month, v_prev_month) then
            raise exception 'BAD_MONTH';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'mood_jar'
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    elsif v_canonical_reason = 'achievement' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'INVALID_ACHIEVEMENT';
        end if;
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'achievement_definitions';

        select elem into v_ach_elem
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_ref_id
          and coalesce((elem->>'is_active')::boolean, true) = true
        limit 1;

        v_custom_fish := coalesce((v_ach_elem->>'reward_fish')::integer, 0);
        if v_ach_elem is null or v_custom_fish <= 0 then
            raise exception 'INVALID_ACHIEVEMENT';
        end if;

        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'achievement'
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;

        -- Server-side eligibility verification to block zero-activity achievement farming.
        v_ach_metric := coalesce(v_ach_elem->>'metric', '');
        v_ach_threshold := greatest(1, coalesce((v_ach_elem->>'threshold')::integer, 1));
        if v_ach_metric = 'total_entries' then
            select count(*)::integer into v_metric_value
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward';
            if v_metric_value < v_ach_threshold then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        elsif v_ach_metric = 'streak_days' then
            select count(distinct day_ref)::integer into v_metric_value
            from (
                select substring(ref_id from 5) as day_ref
                from public.fish_ledger
                where user_id = v_user_id
                  and reason_type = 'journal_reward'
                  and ref_id like 'day:%'
                union
                select day_key as day_ref
                from public.streak_freezes
                where user_id = v_user_id
            ) d;
            if v_metric_value < v_ach_threshold then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        elsif v_ach_metric = 'owned_collection' then
            select (
                (select count(*) from public.user_inventory where user_id = v_user_id)
                + (select count(*) from public.user_items where user_id = v_user_id and quantity > 0)
            )::integer into v_metric_value;
            if v_metric_value < v_ach_threshold then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        else
            -- Pure-local metrics still require at least one server-recorded journal activity.
            if not exists (
                select 1 from public.fish_ledger
                where user_id = v_user_id and reason_type = 'journal_reward'
            ) then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        end if;
    elsif v_canonical_reason = 'quest' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'INVALID_QUEST';
        end if;

        v_earliest_quest_date := greatest(v_today_utc - 14, (v_profile.created_at at time zone 'UTC')::date - 1);
        if v_ref_id ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}:[a-z0-9_]+$' then
            v_quest_day := left(v_ref_id, 10);
            begin
                v_quest_date := v_quest_day::date;
            exception when others then
                raise exception 'INVALID_QUEST';
            end;
            if to_char(v_quest_date, 'YYYY-MM-DD') <> v_quest_day then
                raise exception 'INVALID_QUEST';
            end if;
            if v_quest_date < v_earliest_quest_date or v_quest_date > v_today_utc + 1 then
                raise exception 'INVALID_QUEST';
            end if;
            v_quest_id := substring(v_ref_id from 12);
        elsif v_ref_id ~ '^[a-z0-9_]+$' then
            v_quest_day := v_today_utc_text;
            v_quest_id := v_ref_id;
        else
            raise exception 'INVALID_QUEST';
        end if;

        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'quest_definitions';

        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_quest_id
          and coalesce((elem->>'is_active')::boolean, true) = true
        limit 1;

        if v_custom_fish is null or v_custom_fish <= 0 then
            raise exception 'INVALID_QUEST';
        end if;

        v_canonical_quest_ref := v_quest_day || ':' || v_quest_id;

        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'quest'
              and (
                  ref_id = v_canonical_quest_ref
                  or (
                      v_quest_day = v_today_utc_text
                      and created_at >= date_trunc('day', now(), 'UTC')
                      and ref_id = v_quest_id
                  )
              )
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;

        v_ref_id := v_canonical_quest_ref;
    elsif v_canonical_reason = 'return_gift' then
        if coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'return_gift'
              and created_at >= now() - interval '7 days'
        ) then
            return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    else
        if coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->v_canonical_reason;
    if v_rule is null then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_amount := coalesce((v_rule->>'amount')::integer, 0);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);

    if v_canonical_reason in ('quest', 'achievement') and v_custom_fish is not null and v_custom_fish > 0 then
        v_amount := v_custom_fish;
    end if;

    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and (
          reason_type = v_canonical_reason
          or (v_canonical_reason = 'adventure_return' and reason_type = 'adventure_reward')
      )
      and delta > 0
      and created_at >= date_trunc('day', now(), 'UTC');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, v_canonical_reason, v_idem_key, v_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;

-- ============================================================
-- 5. Harden record_analytics_events (daily quota + client platform allowlist) & user_profiles client updates
-- ============================================================
create or replace function public.record_analytics_events(
    p_events jsonb
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item jsonb;
    v_name text;
    v_props jsonb;
    v_platform text;
    v_now timestamptz := now();
    v_created_at timestamptz;
    v_daily_existing integer := 0;
    v_daily_limit constant integer := 500;
    v_inserted integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_events is null or jsonb_typeof(p_events) <> 'array' then
        raise exception 'INVALID_PAYLOAD';
    end if;

    if jsonb_array_length(p_events) > 50 then
        raise exception 'BATCH_TOO_LARGE';
    end if;

    select count(*)::integer into v_daily_existing
    from public.analytics_events
    where user_id = v_user_id
      and created_at >= date_trunc('day', v_now, 'UTC');

    if v_daily_existing >= v_daily_limit then
        return 0;
    end if;

    for v_item in select * from jsonb_array_elements(p_events)
    loop
        exit when v_daily_existing + v_inserted >= v_daily_limit;
        if v_item is null or jsonb_typeof(v_item) <> 'object' then
            continue;
        end if;

        v_name := btrim(coalesce(v_item->>'event_name', ''), E' \t\n\r\f\v');
        if char_length(v_name) between 1 and 80 and v_name !~ E'[\\x00-\\x1f\\x7f]' then
            v_props := coalesce(v_item->'properties', '{}'::jsonb);
            if jsonb_typeof(v_props) <> 'object' then
                v_props := '{}'::jsonb;
            end if;
            v_props := v_props - array['text', 'body', 'content', 'title', 'diary', 'journal', 'photo', 'note', 'entry', 'mood_text'];

            if octet_length(v_props::text) > 4096 then
                v_props := jsonb_build_object('_truncated', true);
            end if;

            -- Clients may only submit client platforms, never forge 'admin'.
            v_platform := case
                when (v_item->>'platform') in ('ios', 'android', 'web') then (v_item->>'platform')
                else 'ios'
            end;

            v_created_at := v_now;
            if nullif(btrim(coalesce(v_item->>'created_at', ''), E' \t\n\r\f\v'), '') is not null then
                begin
                    v_created_at := (v_item->>'created_at')::timestamptz;
                exception when others then
                    v_created_at := v_now;
                end;
            end if;
            if v_created_at < v_now - interval '30 days' then
                v_created_at := v_now - interval '30 days';
            elsif v_created_at > v_now + interval '5 minutes' then
                v_created_at := v_now + interval '5 minutes';
            end if;

            insert into public.analytics_events (user_id, event_name, properties, app_version, platform, created_at)
            values (
                v_user_id,
                v_name,
                v_props,
                left(coalesce(v_item->>'app_version', ''), 32),
                v_platform,
                v_created_at
            );
            v_inserted := v_inserted + 1;
        end if;
    end loop;

    return v_inserted;
end;
$$;

revoke all on function public.record_analytics_events(jsonb) from public, anon, authenticated;
grant execute on function public.record_analytics_events(jsonb) to authenticated;

create or replace function public.enforce_user_profiles_client_update()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
    v_locale text;
    v_apple_sub text;
begin
    if coalesce(auth.role(), '') = 'authenticated' then
        v_locale := btrim(coalesce(new.locale, 'en'));
        if char_length(v_locale) > 16 or v_locale !~ '^[a-zA-Z]{2,3}(-[a-zA-Z0-9]{2,8})*$' then
            raise exception 'INVALID_LOCALE';
        end if;
        new.locale := v_locale;

        -- Clamp client-supplied last_active_at so users cannot forge far-future or backdated timestamps.
        if new.last_active_at is distinct from old.last_active_at then
            new.last_active_at := now();
        end if;

        if new.apple_sub is distinct from old.apple_sub then
            if old.apple_sub is not null and new.apple_sub is distinct from old.apple_sub then
                raise exception 'APPLE_SUB_IMMUTABLE';
            end if;
            v_apple_sub := btrim(coalesce(new.apple_sub, ''));
            if v_apple_sub = '' or char_length(v_apple_sub) > 128 or v_apple_sub ~ E'[\\x00-\\x1f\\x7f]' then
                raise exception 'INVALID_APPLE_SUB';
            end if;
            new.apple_sub := v_apple_sub;
        end if;
    end if;
    return new;
end;
$$;

drop trigger if exists trg_user_profiles_client_update on public.user_profiles;
create trigger trg_user_profiles_client_update
    before update on public.user_profiles
    for each row execute function public.enforce_user_profiles_client_update();

-- ============================================================
-- 6. Reclaim Starter Pack Rewards on Refund in service_deactivate_store_receipt
-- ============================================================
create or replace function public.service_deactivate_store_receipt(
    p_receipt_key text,
    p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    target public.verified_store_purchases%rowtype;
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
    v_refund_key text;
    v_reclaim_fish integer := 0;
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    select * into target from public.verified_store_purchases
    where receipt_key = p_receipt_key
    for update;

    if not found then
        return jsonb_build_object('status', 'not_found');
    end if;

    if target.checked_at >= p_checked_at then
        return jsonb_build_object('status', 'stale');
    end if;

    update public.verified_store_purchases
    set active = false,
        checked_at = p_checked_at
    where receipt_key = p_receipt_key;

    if target.user_id is null then
        return jsonb_build_object('status', 'deactivated');
    end if;

    select * into strict profile from public.user_profiles
    where id = target.user_id
    for update;

    if target.product_id = 'peelpage.pack.starter' then
        v_refund_key := 'starter_pack_refund:' || target.receipt_key;
        if exists (
            select 1 from public.fish_ledger
            where user_id = target.user_id and idempotency_key = 'starter_pack:' || target.user_id::text
        ) and not exists (
            select 1 from public.fish_ledger where idempotency_key = v_refund_key
        ) then
            v_reclaim_fish := least(150, greatest(0, profile.fish_balance));
            if v_reclaim_fish > 0 then
                perform public.apply_fish_delta(
                    target.user_id,
                    -v_reclaim_fish,
                    'admin_adjust',
                    v_refund_key,
                    'peelpage.pack.starter',
                    'starter_pack_refund'
                );
            end if;

            delete from public.user_items
            where user_id = target.user_id
              and item_id = 'outfit_head_beret';

            update public.user_items
            set quantity = greatest(0, quantity - 1),
                updated_at = now()
            where user_id = target.user_id
              and item_id = 'item_gacha_voucher'
              and quantity > 0;

            insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
            values (
                'system@store-rtdn',
                target.user_id,
                'starter_pack_refund',
                jsonb_build_object(
                    'receipt_key', target.receipt_key,
                    'reclaimed_fish', v_reclaim_fish,
                    'unrecovered_fish', 150 - v_reclaim_fish
                )
            );
        end if;
        return jsonb_build_object('status', 'deactivated', 'reclaimed_fish', v_reclaim_fish);
    end if;

    select * into best from public.verified_store_purchases
    where user_id = target.user_id
      and product_id <> 'peelpage.pack.starter'
      and active
      and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc
    limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status', 'protected');
    end if;

    if best.receipt_key is not null then
        update public.user_profiles
        set is_pro = true,
            pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = target.user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles
        set is_pro = false,
            pro_expires_at = null,
            pro_source = 'none',
            store_receipt_key = null
        where id = target.user_id;
    end if;

    return jsonb_build_object('status', 'deactivated');
end;
$$;

revoke all on function public.service_deactivate_store_receipt(text, timestamptz) from public, anon, authenticated;
grant execute on function public.service_deactivate_store_receipt(text, timestamptz) to service_role;

-- ============================================================
-- 7. Harden claim_announcement_gift
-- ============================================================
create or replace function public.claim_announcement_gift(
    p_announcement_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_ann public.announcements%rowtype;
    v_item_stackable boolean;
    v_item_max_owned integer;
    v_balance integer;
    v_key text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_announcement_id is null
       or length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- Validate announcement availability first to avoid cross-user idempotency oracle.
    select * into v_ann from public.announcements
    where id = p_announcement_id
      and is_active = true
      and starts_at <= now()
      and (ends_at is null or ends_at > now());
    if not found then
        raise exception 'ANNOUNCEMENT_UNAVAILABLE';
    end if;

    v_key := 'ann:' || p_announcement_id::text || ':' || v_user_id::text;
    if exists (
        select 1 from public.announcement_gift_claims
        where user_id = v_user_id
          and (announcement_id = p_announcement_id or idempotency_key = v_idem_key)
    ) or exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id
          and (idempotency_key = v_key or idempotency_key = v_idem_key)
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    insert into public.announcement_gift_claims (user_id, announcement_id, idempotency_key)
    values (v_user_id, p_announcement_id, v_user_id::text || ':' || v_idem_key);

    v_balance := v_profile.fish_balance;
    if v_ann.gift_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_ann.gift_fish, 'announcement_gift', v_key, p_announcement_id::text, v_ann.kind
        );
    end if;

    if v_ann.gift_item_id is not null then
        select stackable, max_owned into v_item_stackable, v_item_max_owned
        from public.shop_items
        where id = v_ann.gift_item_id;

        if found then
            insert into public.user_items (user_id, item_id, quantity)
            values (v_user_id, v_ann.gift_item_id, 1)
            on conflict (user_id, item_id) do update
                set quantity = case
                    when v_item_stackable then
                        case
                            when v_item_max_owned is not null
                            then greatest(public.user_items.quantity, least(v_item_max_owned, public.user_items.quantity + 1))
                            else public.user_items.quantity + 1
                        end
                    else greatest(1, public.user_items.quantity)
                end;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'gift_fish', v_ann.gift_fish,
        'gift_item_id', v_ann.gift_item_id,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_announcement_gift(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_announcement_gift(uuid, text) to authenticated;

-- ============================================================
-- 8. Harden Social RPCs & Penguin State Payload Bounds
-- ============================================================
create or replace function public.public_penguin_subset(p_state jsonb)
returns jsonb
language sql
immutable
set search_path = pg_catalog, public
as $$
    select jsonb_build_object(
        'name', coalesce(nullif(left(regexp_replace(coalesce(p_state->>'name', ''), E'[\\x00-\\x1f\\x7f]', '', 'g'), 48), ''), 'Pip'),
        'outfit', coalesce(
            case
                when jsonb_typeof(p_state->'outfit') = 'object' and octet_length((p_state->'outfit')::text) <= 2048
                then p_state->'outfit'
                else '{}'::jsonb
            end,
            '{}'::jsonb
        ),
        'mood', coalesce(nullif(left(regexp_replace(coalesce(p_state->>'mood', ''), E'[\\x00-\\x1f\\x7f]', '', 'g'), 32), ''), 'calm'),
        'affectionXP', case
            when p_state is not null
             and jsonb_typeof(p_state) = 'object'
             and (p_state->>'affectionXP') ~ '^[0-9]{1,7}$'
            then least((p_state->>'affectionXP')::int, 1000000)
            else 0
        end,
        'room', coalesce(
            case
                when jsonb_typeof(p_state->'room') = 'object' and octet_length((p_state->'room')::text) <= 2048
                then p_state->'room'
                else '{}'::jsonb
            end,
            '{}'::jsonb
        )
    );
$$;

revoke all on function public.public_penguin_subset(jsonb) from public, anon, authenticated;

create or replace function public.save_penguin_state(
    p_state jsonb
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_clean_state jsonb;
    v_name text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_state is null or jsonb_typeof(p_state) <> 'object' then
        raise exception 'INVALID_PENGUIN_STATE';
    end if;
    if octet_length(p_state::text) > 8192 then
        raise exception 'PENGUIN_STATE_TOO_LARGE';
    end if;

    v_clean_state := p_state;
    if p_state ? 'name' and jsonb_typeof(p_state->'name') = 'string' then
        v_name := left(regexp_replace(coalesce(p_state->>'name', ''), E'[\\x00-\\x1f\\x7f]', '', 'g'), 48);
        v_clean_state := jsonb_set(v_clean_state, '{name}', to_jsonb(coalesce(nullif(v_name, ''), 'Pip')), true);
    end if;

    update public.user_profiles
    set penguin_state = v_clean_state
    where id = v_user_id;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    return jsonb_build_object('status', 'saved');
end;
$$;

revoke all on function public.save_penguin_state(jsonb) from public, anon, authenticated;
grant execute on function public.save_penguin_state(jsonb) to authenticated;

create or replace function public.friend_request(
    p_display_code text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(btrim(coalesce(p_display_code, ''), E' \t\n\r\f\v'));
    v_target uuid;
    v_low uuid;
    v_high uuid;
    v_existing public.friendships%rowtype;
    v_friend_count integer := 0;
    v_pending_sent integer := 0;
    v_recent_sent integer := 0;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if v_code = '' or length(v_code) > 32 or coalesce(p_display_code, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;

    select id into v_target
    from public.user_profiles
    where upper(display_code) = v_code;

    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if v_target = v_me then
        raise exception 'CANNOT_ADD_SELF';
    end if;

    v_low := least(v_me, v_target);
    v_high := greatest(v_me, v_target);

    select * into v_existing
    from public.friendships
    where user_low = v_low and user_high = v_high
    for update;

    if found then
        if v_existing.status = 'blocked' then
            raise exception 'FRIEND_BLOCKED';
        elsif v_existing.status = 'accepted' then
            return jsonb_build_object('status', 'already_friends', 'friend_id', v_target);
        elsif v_existing.status = 'pending' then
            if v_existing.requester_id = v_target then
                update public.friendships
                set status = 'accepted'
                where id = v_existing.id;
                return jsonb_build_object('status', 'accepted', 'friend_id', v_target);
            end if;
            return jsonb_build_object('status', 'pending', 'friend_id', v_target);
        end if;
    end if;

    select count(*)::integer into v_friend_count
    from public.friendships
    where (user_low = v_me or user_high = v_me) and status = 'accepted';
    if v_friend_count >= 100 then
        raise exception 'FRIEND_LIMIT_REACHED';
    end if;

    select count(*)::integer into v_pending_sent
    from public.friendships
    where requester_id = v_me and status = 'pending';
    if v_pending_sent >= 50 then
        raise exception 'PENDING_LIMIT_REACHED';
    end if;

    select count(*)::integer into v_recent_sent
    from public.friendships
    where requester_id = v_me and created_at >= now() - interval '24 hours';
    if v_recent_sent >= 30 then
        raise exception 'RATE_LIMITED';
    end if;

    insert into public.friendships (user_low, user_high, requester_id, status)
    values (v_low, v_high, v_me, 'pending');

    return jsonb_build_object('status', 'pending', 'friend_id', v_target);
end;
$$;

revoke all on function public.friend_request(text) from public, anon, authenticated;
grant execute on function public.friend_request(text) to authenticated;

create or replace function public.list_friends()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_me uuid := auth.uid();
    v_day text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD');
    v_friends jsonb;
    v_incoming jsonb;
    v_outgoing jsonb;
    v_sent_today integer := 0;
    v_rules jsonb;
    v_cap integer := 15;
    v_amount integer := 5;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    if v_rules ? 'friend_greeting' then
        v_amount := greatest(1, coalesce((v_rules->'friend_greeting'->>'amount')::int, 5));
        v_cap := greatest(0, coalesce((v_rules->'friend_greeting'->>'daily_cap')::int, 15));
    end if;

    select count(*) into v_sent_today
    from public.daily_greetings
    where sender_id = v_me and day_key = v_day;

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', public.public_penguin_subset(p.penguin_state),
        'greeted_today', exists(
            select 1 from public.daily_greetings g
            where g.sender_id = v_me and g.recipient_id = p.id and g.day_key = v_day
        ),
        'received_greeting_today', exists(
            select 1 from public.daily_greetings g
            where g.sender_id = p.id and g.recipient_id = v_me and g.day_key = v_day
        )
    ) order by f.updated_at desc), '[]'::jsonb)
    into v_friends
    from public.friendships f
    join public.user_profiles p
      on p.id = case when f.user_low = v_me then f.user_high else f.user_low end
    where (f.user_low = v_me or f.user_high = v_me)
      and f.status = 'accepted';

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', public.public_penguin_subset(p.penguin_state),
        'created_at', f.created_at
    ) order by f.created_at desc), '[]'::jsonb)
    into v_incoming
    from public.friendships f
    join public.user_profiles p on p.id = f.requester_id
    where (f.user_low = v_me or f.user_high = v_me)
      and f.status = 'pending'
      and f.requester_id <> v_me;

    -- Outgoing unaccepted requests expose minimal summary only (no outfit/room/affectionXP before consent).
    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', jsonb_build_object(
            'name', coalesce(nullif(left(regexp_replace(coalesce(p.penguin_state->>'name', ''), E'[\\x00-\\x1f\\x7f]', '', 'g'), 48), ''), 'Pip'),
            'outfit', '{}'::jsonb,
            'mood', 'calm',
            'affectionXP', 0,
            'room', '{}'::jsonb
        ),
        'created_at', f.created_at
    ) order by f.created_at desc), '[]'::jsonb)
    into v_outgoing
    from public.friendships f
    join public.user_profiles p
      on p.id = case when f.user_low = v_me then f.user_high else f.user_low end
    where (f.user_low = v_me or f.user_high = v_me)
      and f.status = 'pending'
      and f.requester_id = v_me;

    return jsonb_build_object(
        'friends', v_friends,
        'incoming_requests', v_incoming,
        'outgoing_requests', v_outgoing,
        'greetings_sent_today', v_sent_today,
        'max_greetings_per_day', case when v_amount > 0 then (v_cap / v_amount) else 0 end
    );
end;
$$;

revoke all on function public.list_friends() from public, anon, authenticated;
grant execute on function public.list_friends() to authenticated;

create or replace function public.friend_report(
    p_friend_id uuid,
    p_reason text default 'inappropriate_name'
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_me uuid := auth.uid();
    v_low uuid;
    v_high uuid;
    v_reason text := left(coalesce(nullif(btrim(regexp_replace(coalesce(p_reason, ''), E'[\\x00-\\x1f\\x7f]', '', 'g')), ''), 'inappropriate_name'), 64);
    v_target_name text;
    v_recent_reports integer := 0;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    -- Only users with an active friendship or pending request may report each other.
    if not exists (
        select 1 from public.friendships
        where user_low = v_low
          and user_high = v_high
          and status in ('accepted', 'pending')
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    select count(*)::integer into v_recent_reports
    from public.user_reports
    where reporter_id = v_me
      and created_at > now() - interval '24 hours';

    if v_recent_reports >= 10 then
        raise exception 'RATE_LIMITED';
    end if;

    select left(coalesce(penguin_state->>'name', ''), 48)
    into v_target_name
    from public.user_profiles
    where id = p_friend_id;

    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.user_reports
        where reporter_id = v_me
          and target_user_id = p_friend_id
          and created_at > now() - interval '24 hours'
    ) then
        return jsonb_build_object('status', 'already_reported', 'friend_id', p_friend_id);
    end if;

    insert into public.user_reports (reporter_id, target_user_id, reason, reported_name)
    values (v_me, p_friend_id, v_reason, nullif(v_target_name, ''));

    return jsonb_build_object('status', 'reported', 'friend_id', p_friend_id);
end;
$$;

revoke all on function public.friend_report(uuid, text) from public, anon, authenticated;
grant execute on function public.friend_report(uuid, text) to authenticated;

-- ============================================================
-- 9. Restrict consume_item to Consumable/Food Items
-- ============================================================
create or replace function public.consume_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text,
    p_ref_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item_id text := btrim(coalesce(p_item_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_item_kind text;
    v_existing public.item_consumption_log%rowtype;
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_quantity is null or p_quantity < 1 or p_quantity > 999 then
        raise exception 'INVALID_QUANTITY';
    end if;
    if length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;
    if v_item_id = '' or v_item_id in ('item_streak_freeze', 'item_gacha_voucher') then
        raise exception 'ITEM_NOT_CONSUMABLE';
    end if;

    select kind into v_item_kind
    from public.shop_items
    where id = v_item_id;

    if not found or v_item_kind not in ('food', 'consumable') then
        raise exception 'ITEM_NOT_CONSUMABLE';
    end if;

    perform 1 from public.user_profiles where id = v_user_id for update;

    select * into v_existing
    from public.item_consumption_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, v_existing.remaining_quantity) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'item_id', v_item_id,
            'quantity', coalesce(v_remaining, v_existing.remaining_quantity)
        );
    end if;

    update public.user_items
    set quantity = quantity - p_quantity
    where user_id = v_user_id
      and item_id = v_item_id
      and quantity >= p_quantity
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.item_consumption_log (idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id)
    values (v_idem_key, v_user_id, v_item_id, p_quantity, v_remaining, left(coalesce(p_ref_id, ''), 128));

    return jsonb_build_object(
        'status', 'consumed',
        'item_id', v_item_id,
        'quantity', v_remaining
    );
end;
$$;

revoke all on function public.consume_item(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.consume_item(text, integer, text, text) to authenticated;

-- ============================================================
-- 10. Storage Bucket Limits & Helper Function Privilege Tightening
-- ============================================================
do $$
begin
    if to_regclass('storage.buckets') is not null then
        update storage.buckets
        set file_size_limit = 5242880,
            allowed_mime_types = array['image/png', 'image/webp', 'image/jpeg']
        where id = 'stickers';
    end if;
end $$;

revoke all on function public.generate_display_code() from public, anon, authenticated;

-- ============================================================
-- MIGRATION: 20261222030000_ops_monitoring_and_budget_guard.sql
-- ============================================================
-- PeelPage Operations Monitoring, Budget Guard & Auto Circuit Breaker Migration
-- All tables and RPCs in this migration are strictly restricted to service_role.

-- ============================================================
-- 1. Single-row Monitoring & Budget Circuit Breaker Config
-- ============================================================
create table if not exists public.ops_monitor_config (
    id integer primary key default 1 check (id = 1),
    monthly_budget_usd numeric(10,2) not null default 35.00 check (monthly_budget_usd >= 1),
    warn_percent integer not null default 60 check (warn_percent between 10 and 100),
    crit_percent integer not null default 80 check (crit_percent between 20 and 150),
    hard_stop_percent integer not null default 150 check (hard_stop_percent between 100 and 500),
    hard_stop_grace_hours integer not null default 24 check (hard_stop_grace_hours between 0 and 168),
    auto_stop_enabled boolean not null default true,
    alert_email text not null default '421779639@qq.com',
    alert_cooldown_minutes integer not null default 360 check (alert_cooldown_minutes between 5 and 10080),
    disk_warn_percent integer not null default 75 check (disk_warn_percent between 30 and 95),
    disk_crit_percent integer not null default 85 check (disk_crit_percent between 40 and 99),
    egress_warn_gb integer not null default 140 check (egress_warn_gb >= 1),
    egress_crit_gb integer not null default 180 check (egress_crit_gb >= 1),
    db_conn_warn_percent integer not null default 70 check (db_conn_warn_percent between 20 and 95),
    db_conn_crit_percent integer not null default 85 check (db_conn_crit_percent between 30 and 99),
    backup_max_age_hours integer not null default 26 check (backup_max_age_hours between 1 and 168),
    signup_1h_warn integer not null default 200 check (signup_1h_warn >= 1),
    signup_1h_crit integer not null default 1000 check (signup_1h_crit >= 1),
    circuit_state text not null default 'normal' check (circuit_state in ('normal', 'countdown', 'stopped', 'overridden')),
    circuit_month text not null default '',
    circuit_triggered_at timestamptz,
    circuit_stop_scheduled_at timestamptz,
    circuit_stopped_at timestamptz,
    circuit_overridden_at timestamptz,
    circuit_overridden_by text,
    circuit_override_note text,
    updated_at timestamptz not null default now()
);

insert into public.ops_monitor_config (id)
values (1)
on conflict (id) do nothing;

alter table public.ops_monitor_config enable row level security;
revoke all on public.ops_monitor_config from public, anon, authenticated;
grant select, insert, update on public.ops_monitor_config to service_role;

-- ============================================================
-- 2. Host Heartbeats (VM Disk / Memory / Swap / Docker Status)
-- ============================================================
create table if not exists public.ops_host_heartbeats (
    id bigserial primary key,
    host_name text not null,
    disk_total_bytes bigint not null default 0,
    disk_used_bytes bigint not null default 0,
    disk_used_percent numeric(5,2) not null default 0,
    mem_total_mb integer not null default 0,
    mem_available_mb integer not null default 0,
    mem_used_percent numeric(5,2) not null default 0,
    swap_total_mb integer not null default 0,
    swap_used_mb integer not null default 0,
    load_1m numeric(6,2) not null default 0,
    load_5m numeric(6,2) not null default 0,
    uptime_seconds bigint not null default 0,
    containers jsonb not null default '[]'::jsonb,
    apple_jwt_days_left integer,
    storage_backend text not null default 'unknown',
    recorded_at timestamptz not null default now()
);

create index if not exists idx_ops_host_heartbeats_recorded on public.ops_host_heartbeats(recorded_at desc);
alter table public.ops_host_heartbeats enable row level security;
revoke all on public.ops_host_heartbeats from public, anon, authenticated;
grant select, insert, delete on public.ops_host_heartbeats to service_role;
grant usage, select on sequence public.ops_host_heartbeats_id_seq to service_role;

-- ============================================================
-- 3. Budget Snapshots (GCP Billing Pub/Sub, BigQuery, Estimates)
-- ============================================================
create table if not exists public.ops_budget_snapshots (
    id bigserial primary key,
    source text not null check (source in ('gcp_budget_pubsub', 'gcp_bigquery', 'estimated')),
    billing_month text not null,
    cost_amount numeric(10,4) not null,
    budget_amount numeric(10,2) not null,
    currency_code text not null default 'USD',
    threshold_exceeded numeric(6,4),
    cost_interval_start timestamptz,
    raw_payload jsonb not null default '{}'::jsonb,
    recorded_at timestamptz not null default now()
);

create index if not exists idx_ops_budget_snapshots_month_recorded
    on public.ops_budget_snapshots(billing_month, recorded_at desc);
alter table public.ops_budget_snapshots enable row level security;
revoke all on public.ops_budget_snapshots from public, anon, authenticated;
grant select, insert, delete on public.ops_budget_snapshots to service_role;
grant usage, select on sequence public.ops_budget_snapshots_id_seq to service_role;

-- ============================================================
-- 4. Alert State Machine & Alert Event Audit History
-- ============================================================
create table if not exists public.ops_alert_states (
    alert_key text primary key,
    severity text not null default 'ok' check (severity in ('ok', 'warn', 'crit')),
    title text not null default '',
    message text not null default '',
    metric_value text not null default '',
    last_notified_at timestamptz,
    last_changed_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

alter table public.ops_alert_states enable row level security;
revoke all on public.ops_alert_states from public, anon, authenticated;
grant select, insert, update, delete on public.ops_alert_states to service_role;

create table if not exists public.ops_alert_events (
    id bigserial primary key,
    alert_key text not null,
    severity text not null check (severity in ('ok', 'warn', 'crit', 'action')),
    title text not null,
    message text not null,
    channel text not null default 'gcp_log_email',
    delivered boolean not null default false,
    metadata jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
);

create index if not exists idx_ops_alert_events_created on public.ops_alert_events(created_at desc);
alter table public.ops_alert_events enable row level security;
revoke all on public.ops_alert_events from public, anon, authenticated;
grant select, insert, delete on public.ops_alert_events to service_role;
grant usage, select on sequence public.ops_alert_events_id_seq to service_role;

-- ============================================================
-- 5. Host Heartbeat Recorder RPC (Prunes >14d history)
-- ============================================================
create or replace function public.service_record_host_heartbeat(
    p_host_name text,
    p_disk_total_bytes bigint,
    p_disk_used_bytes bigint,
    p_disk_used_percent numeric,
    p_mem_total_mb integer,
    p_mem_available_mb integer,
    p_mem_used_percent numeric,
    p_swap_total_mb integer,
    p_swap_used_mb integer,
    p_load_1m numeric,
    p_load_5m numeric,
    p_uptime_seconds bigint,
    p_containers jsonb default '[]'::jsonb,
    p_apple_jwt_days_left integer default null,
    p_storage_backend text default 'unknown'
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_id bigint;
begin
    perform public.assert_service_role();

    insert into public.ops_host_heartbeats (
        host_name,
        disk_total_bytes,
        disk_used_bytes,
        disk_used_percent,
        mem_total_mb,
        mem_available_mb,
        mem_used_percent,
        swap_total_mb,
        swap_used_mb,
        load_1m,
        load_5m,
        uptime_seconds,
        containers,
        apple_jwt_days_left,
        storage_backend,
        recorded_at
    ) values (
        coalesce(nullif(btrim(p_host_name), ''), 'peelpage-api'),
        greatest(0, coalesce(p_disk_total_bytes, 0)),
        greatest(0, coalesce(p_disk_used_bytes, 0)),
        greatest(0, least(100, coalesce(p_disk_used_percent, 0))),
        greatest(0, coalesce(p_mem_total_mb, 0)),
        greatest(0, coalesce(p_mem_available_mb, 0)),
        greatest(0, least(100, coalesce(p_mem_used_percent, 0))),
        greatest(0, coalesce(p_swap_total_mb, 0)),
        greatest(0, coalesce(p_swap_used_mb, 0)),
        greatest(0, coalesce(p_load_1m, 0)),
        greatest(0, coalesce(p_load_5m, 0)),
        greatest(0, coalesce(p_uptime_seconds, 0)),
        coalesce(p_containers, '[]'::jsonb),
        p_apple_jwt_days_left,
        coalesce(nullif(btrim(p_storage_backend), ''), 'unknown'),
        now()
    )
    returning id into v_id;

    delete from public.ops_host_heartbeats
    where recorded_at < now() - interval '14 days';

    return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;

revoke all on function public.service_record_host_heartbeat(
    text, bigint, bigint, numeric, integer, integer, numeric, integer, integer, numeric, numeric, bigint, jsonb, integer, text
) from public, anon, authenticated;
grant execute on function public.service_record_host_heartbeat(
    text, bigint, bigint, numeric, integer, integer, numeric, integer, integer, numeric, numeric, bigint, jsonb, integer, text
) to service_role;

-- ============================================================
-- 6. Read-only Operations Health Snapshot RPC
-- ============================================================
create or replace function public.service_ops_health_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_db_size bigint := 0;
    v_total_conn integer := 0;
    v_active_conn integer := 0;
    v_max_conn integer := 100;
    v_cache_hit numeric := 100;
    v_top_tables jsonb := '[]'::jsonb;
    v_storage_count bigint := 0;
    v_storage_bytes bigint := 0;
    v_signups_1h bigint := 0;
    v_signups_24h bigint := 0;
    v_anon_24h bigint := 0;
    v_total_users bigint := 0;
    v_active_pro bigint := 0;
    v_purchases_active_24h bigint := 0;
    v_purchases_inactive_24h bigint := 0;
    v_fish_issued_24h bigint := 0;
    v_ad_topup_count_24h bigint := 0;
    v_ad_topup_max_user_24h bigint := 0;
    v_audit_24h bigint := 0;
    v_latest_hb jsonb := null;
    v_recent_hbs jsonb := '[]'::jsonb;
    v_month text := to_char(now() at time zone 'UTC', 'YYYY-MM');
    v_latest_billing jsonb := null;
    v_recent_billing jsonb := '[]'::jsonb;
begin
    perform public.assert_service_role();

    select pg_database_size(current_database()) into v_db_size;

    select
        count(*)::integer,
        count(*) filter (where state = 'active')::integer
    into v_total_conn, v_active_conn
    from pg_stat_activity
    where datname = current_database();

    select coalesce(nullif(current_setting('max_connections', true), '')::integer, 100)
    into v_max_conn;

    select coalesce(
        round(
            (sum(blks_hit)::numeric / nullif(sum(blks_hit + blks_read), 0)::numeric) * 100,
            2
        ),
        100
    )
    into v_cache_hit
    from pg_stat_database
    where datname = current_database();

    select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    into v_top_tables
    from (
        select
            n.nspname || '.' || c.relname as table_name,
            pg_total_relation_size(c.oid) as total_bytes,
            coalesce(s.n_live_tup, 0) as approx_rows
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        left join pg_stat_user_tables s on s.relid = c.oid
        where c.relkind = 'r'
          and n.nspname in ('public', 'auth', 'storage')
        order by pg_total_relation_size(c.oid) desc
        limit 6
    ) t;

    if to_regclass('storage.objects') is not null then
        execute $q$
            select
                count(*)::bigint,
                coalesce(sum(
                    case
                        when (metadata->>'size') ~ '^[0-9]+$' then (metadata->>'size')::bigint
                        else 0
                    end
                ), 0)::bigint
            from storage.objects
        $q$ into v_storage_count, v_storage_bytes;
    end if;

    if to_regclass('auth.users') is not null then
        execute $q$
            select
                count(*) filter (where created_at >= now() - interval '1 hour')::bigint,
                count(*) filter (where created_at >= now() - interval '24 hours')::bigint,
                count(*) filter (where created_at >= now() - interval '24 hours' and coalesce(is_anonymous, false) = true)::bigint
            from auth.users
        $q$ into v_signups_1h, v_signups_24h, v_anon_24h;
    end if;

    select
        count(*)::bigint,
        count(*) filter (where is_pro and (pro_expires_at is null or pro_expires_at > now()))::bigint
    into v_total_users, v_active_pro
    from public.user_profiles;

    select
        count(*) filter (where checked_at >= now() - interval '24 hours' and active = true)::bigint,
        count(*) filter (where checked_at >= now() - interval '24 hours' and active = false)::bigint
    into v_purchases_active_24h, v_purchases_inactive_24h
    from public.verified_store_purchases;

    select
        coalesce(sum(delta) filter (where delta > 0), 0)::bigint,
        count(*) filter (where reason_type = 'ad_fish_topup')::bigint
    into v_fish_issued_24h, v_ad_topup_count_24h
    from public.fish_ledger
    where created_at >= now() - interval '24 hours';

    select coalesce(max(cnt), 0)::bigint
    into v_ad_topup_max_user_24h
    from (
        select count(*) as cnt
        from public.fish_ledger
        where created_at >= now() - interval '24 hours'
          and reason_type = 'ad_fish_topup'
        group by user_id
    ) sub;

    select count(*)::bigint
    into v_audit_24h
    from public.admin_audit_logs
    where created_at >= now() - interval '24 hours';

    select row_to_json(h)::jsonb
    into v_latest_hb
    from (
        select
            host_name,
            disk_total_bytes,
            disk_used_bytes,
            disk_used_percent,
            mem_total_mb,
            mem_available_mb,
            mem_used_percent,
            swap_total_mb,
            swap_used_mb,
            load_1m,
            load_5m,
            uptime_seconds,
            containers,
            apple_jwt_days_left,
            storage_backend,
            recorded_at
        from public.ops_host_heartbeats
        order by recorded_at desc
        limit 1
    ) h;

    select coalesce(jsonb_agg(row_to_json(h) order by h.recorded_at asc), '[]'::jsonb)
    into v_recent_hbs
    from (
        select
            disk_used_percent,
            mem_used_percent,
            swap_used_mb,
            load_1m,
            recorded_at
        from public.ops_host_heartbeats
        order by recorded_at desc
        limit 24
    ) h;

    select row_to_json(b)::jsonb
    into v_latest_billing
    from (
        select
            source,
            billing_month,
            cost_amount,
            budget_amount,
            currency_code,
            threshold_exceeded,
            cost_interval_start,
            recorded_at
        from public.ops_budget_snapshots
        where billing_month = v_month
          and source in ('gcp_budget_pubsub', 'gcp_bigquery')
        order by recorded_at desc
        limit 1
    ) b;

    select coalesce(jsonb_agg(row_to_json(b) order by b.recorded_at asc), '[]'::jsonb)
    into v_recent_billing
    from (
        select
            source,
            billing_month,
            cost_amount,
            budget_amount,
            recorded_at
        from public.ops_budget_snapshots
        where billing_month = v_month
        order by recorded_at desc
        limit 30
    ) b;

    return jsonb_build_object(
        'collected_at', now(),
        'db', jsonb_build_object(
            'size_bytes', v_db_size,
            'total_connections', v_total_conn,
            'active_connections', v_active_conn,
            'max_connections', v_max_conn,
            'cache_hit_ratio', v_cache_hit,
            'top_tables', v_top_tables
        ),
        'storage', jsonb_build_object(
            'object_count', v_storage_count,
            'total_bytes', v_storage_bytes
        ),
        'activity', jsonb_build_object(
            'signups_1h', v_signups_1h,
            'signups_24h', v_signups_24h,
            'anonymous_signups_24h', v_anon_24h,
            'total_users', v_total_users,
            'active_pro_users', v_active_pro,
            'purchases_active_24h', v_purchases_active_24h,
            'purchases_inactive_24h', v_purchases_inactive_24h,
            'fish_issued_24h', v_fish_issued_24h,
            'ad_topup_count_24h', v_ad_topup_count_24h,
            'ad_topup_max_user_24h', v_ad_topup_max_user_24h,
            'audit_events_24h', v_audit_24h
        ),
        'latest_heartbeat', v_latest_hb,
        'recent_heartbeats', v_recent_hbs,
        'latest_billing_snapshot', v_latest_billing,
        'recent_billing_snapshots', v_recent_billing
    );
end;
$$;

revoke all on function public.service_ops_health_snapshot() from public, anon, authenticated;
grant execute on function public.service_ops_health_snapshot() to service_role;

-- ============================================================
-- MIGRATION: 20261222040000_schedule_windows_and_sticker_compat.sql
-- ============================================================
-- PeelPage Scheduled Availability Windows (templates & shop_items) + Sticker Asset URL Compatibility
-- 1. Exposes generated `sticker_items.asset_url` so existing Android v2.2.3 clients render remote R2 stickers without an app release.
-- 2. Adds optional `available_from` / `available_until` schedule windows + RLS/RPC guards to `templates` and `shop_items` for zero-touch seasonal launches.

-- ============================================================
-- 1. Backwards-compatible generated asset_url on sticker_items
-- ============================================================
alter table public.sticker_items
    add column if not exists asset_url text generated always as (
        coalesce(nullif(btrim(image_url), ''), nullif(btrim(thumbnail_url), ''))
    ) stored;

-- ============================================================
-- 2. Scheduled availability windows on templates
-- ============================================================
alter table public.templates
    add column if not exists available_from timestamptz,
    add column if not exists available_until timestamptz;

alter table public.templates
    drop constraint if exists templates_availability_window_check;
alter table public.templates
    add constraint templates_availability_window_check
    check (available_until is null or available_from is null or available_until > available_from);

drop policy if exists templates_read on public.templates;
create policy templates_read on public.templates
    for select to anon, authenticated
    using (
        is_active = true
        and (available_from is null or available_from <= now())
        and (available_until is null or available_until >= now())
    );

-- ============================================================
-- 3. Scheduled availability windows on shop_items + purchase_item guard
-- ============================================================
alter table public.shop_items
    add column if not exists available_from timestamptz,
    add column if not exists available_until timestamptz;

alter table public.shop_items
    drop constraint if exists shop_items_availability_window_check;
alter table public.shop_items
    add constraint shop_items_availability_window_check
    check (available_until is null or available_from is null or available_until > available_from);

drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
    for select to anon, authenticated
    using (
        (
            is_available = true
            and (available_from is null or available_from <= now())
            and (available_until is null or available_until >= now())
        )
        or left(id, 6) = 'gacha_'
        or id = 'pro_monthly_gift_item'
    );

create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item_id text := btrim(coalesce(p_item_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_existing_log public.item_purchase_log%rowtype;
    v_existing_ledger_user uuid;
    v_item public.shop_items%rowtype;
    v_child_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
    v_meta jsonb;
    v_child_id text;
    v_total_child_sum integer := 0;
    v_unowned_child_sum integer := 0;
    v_child_count integer := 0;
    v_owned_child_count integer := 0;
    v_child_price integer := 0;
    v_child_owned integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 or p_quantity > 999 then
        raise exception 'INVALID_QUANTITY';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    if v_item_id = '' or coalesce(p_item_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    -- User-scoped replay check in item_purchase_log (covers both 0-fish and paid purchases).
    select * into v_existing_log
    from public.item_purchase_log
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_log.user_id <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    -- Legacy fish_ledger replay check.
    select user_id into v_existing_ledger_user
    from public.fish_ledger
    where idempotency_key = v_idem_key;

    if found then
        if v_existing_ledger_user <> v_user_id then
            raise exception 'IDEMPOTENCY_CONFLICT';
        end if;
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item
    from public.shop_items
    where id = v_item_id
      and is_available = true
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        if v_item.kind = 'bundle' then
            begin
                v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
            exception when others then
                v_meta := '{}'::jsonb;
            end;
            if jsonb_typeof(v_meta->'item_ids') = 'array' then
                for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                    select * into v_child_item from public.shop_items where id = v_child_id;
                    if found and not v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end loop;
            end if;
        end if;
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    -- Dynamic owned-item deduction for non-stackable theme/outfit bundles.
    if v_item.kind = 'bundle' and not v_item.stackable then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select greatest(0, case when v_is_pro_active then pro_price_fish else regular_price_fish end)
                  into v_child_price
                from public.shop_items where id = v_child_id;

                if found then
                    v_child_count := v_child_count + 1;
                    v_total_child_sum := v_total_child_sum + v_child_price;
                    select coalesce(quantity, 0) into v_child_owned
                    from public.user_items where user_id = v_user_id and item_id = v_child_id;
                    if coalesce(v_child_owned, 0) >= 1 then
                        v_owned_child_count := v_owned_child_count + 1;
                    else
                        v_unowned_child_sum := v_unowned_child_sum + v_child_price;
                    end if;
                end if;
            end loop;

            if v_child_count > 0 and v_owned_child_count >= v_child_count then
                return jsonb_build_object(
                    'status', 'already_owned',
                    'paid_fish', 0,
                    'acquired_via', 'already_owned',
                    'fish_balance', v_profile.fish_balance,
                    'quantity', greatest(1, v_owned)
                );
            end if;

            if v_owned_child_count > 0 and v_total_child_sum > 0 and v_base_unit > 0 then
                v_base_unit := least(
                    v_unowned_child_sum,
                    greatest(1, round((v_base_unit::numeric * v_unowned_child_sum::numeric) / v_total_child_sum::numeric)::integer)
                );
            end if;
        end if;
    end if;

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', v_idem_key, v_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.item_purchase_log (
        idempotency_key, user_id, item_id, quantity, paid_fish, acquired_via
    ) values (
        v_idem_key, v_user_id, v_item_id, p_quantity, v_total_price, v_acquired_via
    )
    on conflict (idempotency_key) do nothing;
    if not found then
        raise exception 'IDEMPOTENCY_CONFLICT';
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, v_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    if v_item.kind = 'bundle' then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select * into v_child_item from public.shop_items where id = v_child_id;
                if found then
                    if v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (
                            v_user_id,
                            v_child_id,
                            case
                                when v_child_item.max_owned is not null
                                then least(v_child_item.max_owned, p_quantity)
                                else p_quantity
                            end
                        )
                        on conflict (user_id, item_id) do update
                            set quantity = case
                                when v_child_item.max_owned is not null
                                then greatest(public.user_items.quantity, least(v_child_item.max_owned, public.user_items.quantity + p_quantity))
                                else public.user_items.quantity + p_quantity
                            end;
                    else
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end if;
            end loop;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
grant execute on function public.purchase_item(text, integer, text) to authenticated;

notify pgrst, 'reload schema';

-- ============================================================
-- MIGRATION: 20261224010000_ops_monitor_hardening.sql
-- ============================================================
-- PeelPage Operations Monitoring Hardening Migration (2026-12-24)
-- 1. Align ops_monitor_config defaults & active row with real $33.11/mo baseline ($45 budget, 80%/100%/130%, 4h grace).
-- 2. Align service_ops_health_snapshot billing month with GCP Cloud Billing timezone (America/Los_Angeles).
-- 3. Auto-prune ops_budget_snapshots and ops_alert_events (>180 days) inside service_record_host_heartbeat().

alter table public.ops_monitor_config
    alter column monthly_budget_usd set default 45.00,
    alter column warn_percent set default 80,
    alter column crit_percent set default 100,
    alter column hard_stop_percent set default 130,
    alter column hard_stop_grace_hours set default 4;

update public.ops_monitor_config
set
    monthly_budget_usd = 45.00,
    warn_percent = 80,
    crit_percent = 100,
    hard_stop_percent = 130,
    hard_stop_grace_hours = 4,
    updated_at = now()
where id = 1
  and monthly_budget_usd = 35.00
  and warn_percent = 60
  and crit_percent = 80
  and hard_stop_percent = 150;

create or replace function public.service_record_host_heartbeat(
    p_host_name text,
    p_disk_total_bytes bigint,
    p_disk_used_bytes bigint,
    p_disk_used_percent numeric,
    p_mem_total_mb integer,
    p_mem_available_mb integer,
    p_mem_used_percent numeric,
    p_swap_total_mb integer,
    p_swap_used_mb integer,
    p_load_1m numeric,
    p_load_5m numeric,
    p_uptime_seconds bigint,
    p_containers jsonb default '[]'::jsonb,
    p_apple_jwt_days_left integer default null,
    p_storage_backend text default 'unknown'
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_id bigint;
begin
    perform public.assert_service_role();

    insert into public.ops_host_heartbeats (
        host_name,
        disk_total_bytes,
        disk_used_bytes,
        disk_used_percent,
        mem_total_mb,
        mem_available_mb,
        mem_used_percent,
        swap_total_mb,
        swap_used_mb,
        load_1m,
        load_5m,
        uptime_seconds,
        containers,
        apple_jwt_days_left,
        storage_backend,
        recorded_at
    ) values (
        coalesce(nullif(btrim(p_host_name), ''), 'peelpage-api'),
        greatest(0, coalesce(p_disk_total_bytes, 0)),
        greatest(0, coalesce(p_disk_used_bytes, 0)),
        greatest(0, least(100, coalesce(p_disk_used_percent, 0))),
        greatest(0, coalesce(p_mem_total_mb, 0)),
        greatest(0, coalesce(p_mem_available_mb, 0)),
        greatest(0, least(100, coalesce(p_mem_used_percent, 0))),
        greatest(0, coalesce(p_swap_total_mb, 0)),
        greatest(0, coalesce(p_swap_used_mb, 0)),
        greatest(0, coalesce(p_load_1m, 0)),
        greatest(0, coalesce(p_load_5m, 0)),
        greatest(0, coalesce(p_uptime_seconds, 0)),
        coalesce(p_containers, '[]'::jsonb),
        p_apple_jwt_days_left,
        coalesce(nullif(btrim(p_storage_backend), ''), 'unknown'),
        now()
    )
    returning id into v_id;

    delete from public.ops_host_heartbeats
    where recorded_at < now() - interval '14 days';

    delete from public.ops_budget_snapshots
    where recorded_at < now() - interval '180 days';

    delete from public.ops_alert_events
    where created_at < now() - interval '180 days';

    return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;

create or replace function public.service_ops_health_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_db_size bigint := 0;
    v_total_conn integer := 0;
    v_active_conn integer := 0;
    v_max_conn integer := 100;
    v_cache_hit numeric := 100;
    v_top_tables jsonb := '[]'::jsonb;
    v_storage_count bigint := 0;
    v_storage_bytes bigint := 0;
    v_signups_1h bigint := 0;
    v_signups_24h bigint := 0;
    v_anon_24h bigint := 0;
    v_total_users bigint := 0;
    v_active_pro bigint := 0;
    v_purchases_active_24h bigint := 0;
    v_purchases_inactive_24h bigint := 0;
    v_fish_issued_24h bigint := 0;
    v_ad_topup_count_24h bigint := 0;
    v_ad_topup_max_user_24h bigint := 0;
    v_audit_24h bigint := 0;
    v_latest_hb jsonb := null;
    v_recent_hbs jsonb := '[]'::jsonb;
    -- Match GCP Cloud Billing monthly cycle (America/Los_Angeles).
    v_month text := to_char(now() at time zone 'America/Los_Angeles', 'YYYY-MM');
    v_latest_billing jsonb := null;
    v_recent_billing jsonb := '[]'::jsonb;
begin
    perform public.assert_service_role();

    select pg_database_size(current_database()) into v_db_size;

    select
        count(*)::integer,
        count(*) filter (where state = 'active')::integer
    into v_total_conn, v_active_conn
    from pg_stat_activity
    where datname = current_database();

    select coalesce(nullif(current_setting('max_connections', true), '')::integer, 100)
    into v_max_conn;

    select coalesce(
        round(
            (sum(blks_hit)::numeric / nullif(sum(blks_hit + blks_read), 0)::numeric) * 100,
            2
        ),
        100
    )
    into v_cache_hit
    from pg_stat_database
    where datname = current_database();

    select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    into v_top_tables
    from (
        select
            n.nspname || '.' || c.relname as table_name,
            pg_total_relation_size(c.oid) as total_bytes,
            coalesce(s.n_live_tup, 0) as approx_rows
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        left join pg_stat_user_tables s on s.relid = c.oid
        where c.relkind = 'r'
          and n.nspname in ('public', 'auth', 'storage')
        order by pg_total_relation_size(c.oid) desc
        limit 6
    ) t;

    if to_regclass('storage.objects') is not null then
        execute $q$
            select
                count(*)::bigint,
                coalesce(sum(
                    case
                        when (metadata->>'size') ~ '^[0-9]+$' then (metadata->>'size')::bigint
                        else 0
                    end
                ), 0)::bigint
            from storage.objects
        $q$ into v_storage_count, v_storage_bytes;
    end if;

    if to_regclass('auth.users') is not null then
        execute $q$
            select
                count(*) filter (where created_at >= now() - interval '1 hour')::bigint,
                count(*) filter (where created_at >= now() - interval '24 hours')::bigint,
                count(*) filter (where created_at >= now() - interval '24 hours' and coalesce(is_anonymous, false) = true)::bigint
            from auth.users
        $q$ into v_signups_1h, v_signups_24h, v_anon_24h;
    end if;

    select
        count(*)::bigint,
        count(*) filter (where is_pro and (pro_expires_at is null or pro_expires_at > now()))::bigint
    into v_total_users, v_active_pro
    from public.user_profiles;

    select
        count(*) filter (where checked_at >= now() - interval '24 hours' and active = true)::bigint,
        count(*) filter (where checked_at >= now() - interval '24 hours' and active = false)::bigint
    into v_purchases_active_24h, v_purchases_inactive_24h
    from public.verified_store_purchases;

    select
        coalesce(sum(delta) filter (where delta > 0), 0)::bigint,
        count(*) filter (where reason_type = 'ad_fish_topup')::bigint
    into v_fish_issued_24h, v_ad_topup_count_24h
    from public.fish_ledger
    where created_at >= now() - interval '24 hours';

    select coalesce(max(cnt), 0)::bigint
    into v_ad_topup_max_user_24h
    from (
        select count(*) as cnt
        from public.fish_ledger
        where created_at >= now() - interval '24 hours'
          and reason_type = 'ad_fish_topup'
        group by user_id
    ) sub;

    select count(*)::bigint
    into v_audit_24h
    from public.admin_audit_logs
    where created_at >= now() - interval '24 hours';

    select row_to_json(h)::jsonb
    into v_latest_hb
    from (
        select
            host_name,
            disk_total_bytes,
            disk_used_bytes,
            disk_used_percent,
            mem_total_mb,
            mem_available_mb,
            mem_used_percent,
            swap_total_mb,
            swap_used_mb,
            load_1m,
            load_5m,
            uptime_seconds,
            containers,
            apple_jwt_days_left,
            storage_backend,
            recorded_at
        from public.ops_host_heartbeats
        order by recorded_at desc
        limit 1
    ) h;

    select coalesce(jsonb_agg(row_to_json(h) order by h.recorded_at asc), '[]'::jsonb)
    into v_recent_hbs
    from (
        select
            disk_used_percent,
            mem_used_percent,
            swap_used_mb,
            load_1m,
            recorded_at
        from public.ops_host_heartbeats
        order by recorded_at desc
        limit 24
    ) h;

    select row_to_json(b)::jsonb
    into v_latest_billing
    from (
        select
            source,
            billing_month,
            cost_amount,
            budget_amount,
            currency_code,
            threshold_exceeded,
            cost_interval_start,
            raw_payload,
            recorded_at
        from public.ops_budget_snapshots
        where billing_month = v_month
          and source in ('gcp_budget_pubsub', 'gcp_bigquery')
        order by recorded_at desc
        limit 1
    ) b;

    select coalesce(jsonb_agg(row_to_json(b) order by b.recorded_at asc), '[]'::jsonb)
    into v_recent_billing
    from (
        select
            source,
            billing_month,
            cost_amount,
            budget_amount,
            recorded_at
        from public.ops_budget_snapshots
        where billing_month = v_month
        order by recorded_at desc
        limit 30
    ) b;

    return jsonb_build_object(
        'collected_at', now(),
        'db', jsonb_build_object(
            'size_bytes', v_db_size,
            'total_connections', v_total_conn,
            'active_connections', v_active_conn,
            'max_connections', v_max_conn,
            'cache_hit_ratio', v_cache_hit,
            'top_tables', v_top_tables
        ),
        'storage', jsonb_build_object(
            'object_count', v_storage_count,
            'total_bytes', v_storage_bytes
        ),
        'activity', jsonb_build_object(
            'signups_1h', v_signups_1h,
            'signups_24h', v_signups_24h,
            'anonymous_signups_24h', v_anon_24h,
            'total_users', v_total_users,
            'active_pro_users', v_active_pro,
            'purchases_active_24h', v_purchases_active_24h,
            'purchases_inactive_24h', v_purchases_inactive_24h,
            'fish_issued_24h', v_fish_issued_24h,
            'ad_topup_count_24h', v_ad_topup_count_24h,
            'ad_topup_max_user_24h', v_ad_topup_max_user_24h,
            'audit_events_24h', v_audit_24h
        ),
        'latest_heartbeat', v_latest_hb,
        'recent_heartbeats', v_recent_hbs,
        'latest_billing_snapshot', v_latest_billing,
        'recent_billing_snapshots', v_recent_billing
    );
end;
$$;

-- ============================================================
-- MIGRATION: 20261229010000_pre_release_p0_fixes.sql
-- ============================================================
-- Unified pre-release P0/P1 fixes for iOS & Android:
-- 1. User-scoped idempotency across fish_ledger and economy/reward logs (P0-04)
-- 2. Server-validated penguin level-up gifts via claim_reward & claim_penguin_level_gift (P0-05)
-- 3. Unified starter pack refund clawback preserving separately purchased beret (NEW-03)
-- 4. Non-swallowing RTDN check + Apple ASSN V2 dedup & owner lookup (NEW-02, P0-02)
-- 5. Account aliases (user_linked_account_aliases) & atomic anonymous merge + post-deletion re-bind (P0-06)
-- 6. Cross-timezone monthly perks, adventure reward parity, moderation & ad reporting, Apple revoke storage

-- ============================================================
-- 1. User-Scoped Idempotency Constraints (P0-04)
-- ============================================================
alter table public.fish_ledger
    drop constraint if exists fish_ledger_idempotency_key_key;
create unique index if not exists idx_fish_ledger_user_idem
    on public.fish_ledger(user_id, idempotency_key);

alter table public.sticker_pack_gifts
    drop constraint if exists sticker_pack_gifts_idempotency_key_key;
create unique index if not exists idx_sticker_pack_gifts_sender_idem
    on public.sticker_pack_gifts(sender_id, idempotency_key);

drop index if exists public.idx_pro_monthly_claims_idempotency_key;
create unique index if not exists idx_pro_monthly_claims_user_idem
    on public.pro_monthly_claims(user_id, idempotency_key)
    where idempotency_key is not null;

drop index if exists public.idx_streak_freezes_idempotency_key;
create unique index if not exists idx_streak_freezes_user_idem
    on public.streak_freezes(user_id, idempotency_key)
    where idempotency_key is not null;

do $$
declare
    v_tbl text;
    v_pk_name text;
    v_pk_cols integer;
begin
    foreach v_tbl in array array[
        'item_consumption_log',
        'gacha_pull_log',
        'item_purchase_log',
        'sticker_pack_purchase_log'
    ] loop
        select conname, array_length(conkey, 1)
          into v_pk_name, v_pk_cols
        from pg_constraint
        where conrelid = ('public.' || v_tbl)::regclass
          and contype = 'p'
        limit 1;

        if v_pk_name is not null and coalesce(v_pk_cols, 0) = 1 then
            execute format('alter table public.%I drop constraint %I', v_tbl, v_pk_name);
            execute format('alter table public.%I add primary key (user_id, idempotency_key)', v_tbl);
        end if;
    end loop;
end $$;

create or replace function public.apply_fish_delta(
    p_user_id uuid,
    p_delta integer,
    p_reason text,
    p_idempotency_key text,
    p_ref_id text,
    p_note text default null
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_balance integer;
    v_existing_balance integer;
begin
    select balance_after
      into v_existing_balance
    from public.fish_ledger
    where user_id = p_user_id
      and idempotency_key = p_idempotency_key;
    if found then
        return v_existing_balance;
    end if;

    if p_delta = 0 then
        select fish_balance into v_balance from public.user_profiles where id = p_user_id;
        return coalesce(v_balance, 0);
    end if;

    begin
        update public.user_profiles
        set fish_balance = fish_balance + p_delta
        where id = p_user_id
          and fish_balance + p_delta >= 0
        returning fish_balance into v_balance;

        if not found then
            raise exception 'INSUFFICIENT_FISH';
        end if;

        insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, note)
        values (p_user_id, p_delta, v_balance, p_reason, p_ref_id, p_idempotency_key, p_note);
    exception when unique_violation then
        select balance_after
          into v_existing_balance
        from public.fish_ledger
        where user_id = p_user_id
          and idempotency_key = p_idempotency_key;
        if found then
            return v_existing_balance;
        end if;
        raise exception 'IDEMPOTENCY_CONFLICT';
    end;

    return v_balance;
end;
$$;

revoke all on function public.apply_fish_delta(uuid, integer, text, text, text, text) from public, anon, authenticated;
grant execute on function public.apply_fish_delta(uuid, integer, text, text, text, text) to service_role;

-- ============================================================
-- 2. Dedicated Penguin Level Gift Table & RPC (P0-05)
-- ============================================================
create or replace function public.penguin_level_for_xp(p_xp integer)
returns integer
language plpgsql
immutable
set search_path = pg_catalog, public
as $$
declare
    v_remaining integer := greatest(0, coalesce(p_xp, 0));
    v_level integer := 1;
    v_needed integer;
begin
    while v_level < 20 loop
        v_needed := 25 + (v_level - 1) * 15;
        if v_remaining < v_needed then
            return v_level;
        end if;
        v_remaining := v_remaining - v_needed;
        v_level := v_level + 1;
    end loop;
    return 20;
end;
$$;

create table if not exists public.user_penguin_level_claims (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    level integer not null check (level between 2 and 20),
    doubled boolean not null default false,
    fish_granted integer not null default 0,
    idempotency_key text not null,
    claimed_at timestamptz not null default now(),
    primary key (user_id, level)
);

alter table public.user_penguin_level_claims enable row level security;
drop policy if exists user_penguin_level_claims_own on public.user_penguin_level_claims;
create policy user_penguin_level_claims_own
    on public.user_penguin_level_claims
    for select to authenticated
    using (auth.uid() = user_id);
grant select on public.user_penguin_level_claims to authenticated;

create or replace function public.claim_penguin_level_gift(
    p_level integer,
    p_doubled boolean default false,
    p_idempotency_key text default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_doubled boolean := coalesce(p_doubled, false);
    v_idem_key text;
    v_profile public.user_profiles%rowtype;
    v_existing public.user_penguin_level_claims%rowtype;
    v_raw_xp text;
    v_xp integer := 0;
    v_server_level integer := 1;
    v_reason text;
    v_rules jsonb;
    v_rule jsonb;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_level is null or p_level < 2 or p_level > 20 then
        raise exception 'INVALID_LEVEL';
    end if;

    if p_idempotency_key is not null then
        v_idem_key := btrim(p_idempotency_key, E' \t\n\r\f\v');
        if length(v_idem_key) < 4
           or length(v_idem_key) > 128
           or p_idempotency_key ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_IDEMPOTENCY_KEY';
        end if;
    else
        v_idem_key := 'reward:penguin_level_gift:lv_' || p_level::text;
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_existing
    from public.user_penguin_level_claims
    where user_id = v_user_id
      and level = p_level;

    if found then
        return jsonb_build_object(
            'status', 'replay',
            'level', p_level,
            'doubled', v_existing.doubled,
            'delta', 0,
            'fish_balance', v_profile.fish_balance
        );
    end if;

    if exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id
          and reason_type in ('penguin_level_gift', 'penguin_level_gift_double')
          and ref_id in ('lv_' || p_level::text, 'lvl_' || p_level::text)
    ) then
        return jsonb_build_object(
            'status', 'replay',
            'level', p_level,
            'doubled', v_doubled,
            'delta', 0,
            'fish_balance', v_profile.fish_balance
        );
    end if;

    v_raw_xp := coalesce(v_profile.penguin_state->>'affectionXP', '0');
    if v_raw_xp ~ '^[0-9]{1,7}$' then
        v_xp := least(v_raw_xp::integer, 1000000);
    end if;
    v_server_level := public.penguin_level_for_xp(v_xp);

    if p_level > v_server_level then
        raise exception 'LEVEL_NOT_REACHED';
    end if;

    v_reason := case when v_doubled then 'penguin_level_gift_double' else 'penguin_level_gift' end;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->v_reason;
    v_amount := coalesce((v_rule->>'amount')::integer, case when v_doubled then 30 else 15 end);
    v_cap := coalesce((v_rule->>'daily_cap')::integer, 300);

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type in ('penguin_level_gift', 'penguin_level_gift_double')
      and delta > 0
      and created_at >= date_trunc('day', now(), 'UTC');

    v_fish := least(greatest(0, v_amount), greatest(0, v_cap - v_earned));
    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id,
            v_fish,
            v_reason,
            v_idem_key,
            'lv_' || p_level::text,
            case when v_doubled then 'doubled' else 'standard' end
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    insert into public.user_penguin_level_claims (
        user_id, level, doubled, fish_granted, idempotency_key
    ) values (
        v_user_id, p_level, v_doubled, v_fish, v_idem_key
    )
    on conflict (user_id, level) do nothing;

    return jsonb_build_object(
        'status', 'claimed',
        'level', p_level,
        'doubled', v_doubled,
        'delta', v_fish,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_penguin_level_gift(integer, boolean, text) from public, anon, authenticated;
grant execute on function public.claim_penguin_level_gift(integer, boolean, text) to authenticated;

-- ============================================================
-- 3. Update User-Scoped Idempotency Across All Reward/Economy RPCs
-- ============================================================
create or replace function public.claim_journal_reward(
    p_date_key text,
    p_entry_id text,
    p_streak_days integer default null,
    p_entry_kind text default 'full_journal'
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_date_key text := btrim(coalesce(p_date_key, ''), E' \t\n\r\f\v');
    v_entry_id text := btrim(coalesce(p_entry_id, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_date date;
    v_today_utc date;
    v_earliest_allowed date;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_total_count integer;
    v_full_count integer;
    v_daily_cap integer;
    v_entry_kind text := case when p_entry_kind = 'quick_checkin' then 'quick_checkin' else 'full_journal' end;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_awarded_new boolean := false;
    v_streak_start text;
    v_legacy_streak_key text;
    v_legacy_user_streak_key text;
    v_streak_key text;
    v_computed_streak integer := 0;
    v_cursor date;
    v_steps integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_date_key is null
       or p_date_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_date_key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       or p_entry_id is null
       or p_entry_id ~ E'[\\x00-\\x1f\\x7f]'
       or length(v_entry_id) < 4
       or length(v_entry_id) > 128 then
        raise exception 'BAD_DATE';
    end if;

    begin
        v_date := v_date_key::date;
    exception when others then
        raise exception 'BAD_DATE';
    end;
    if to_char(v_date, 'YYYY-MM-DD') <> v_date_key then
        raise exception 'BAD_DATE';
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    if v_date > v_today_utc + 1 then
        raise exception 'BAD_DATE';
    end if;
    if v_date < v_today_utc - 14 then
        raise exception 'REWARD_EXPIRED';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_earliest_allowed := greatest(v_today_utc - 14, (v_profile.created_at at time zone 'UTC')::date - 1);
    if v_date < v_earliest_allowed then
        raise exception 'REWARD_EXPIRED';
    end if;

    v_rules := public.economy_rules();
    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.25) else 1 end;

    v_journal_key := (case when v_entry_kind = 'quick_checkin' then 'checkin:' else 'journal:' end) || v_date_key || ':' || v_entry_id;
    if exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and idempotency_key = v_journal_key
    ) then
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    else
        select
            count(*),
            count(*) filter (where idempotency_key like 'journal:%'),
            coalesce(sum(delta), 0)
          into v_total_count, v_full_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || v_date_key;

        if v_entry_kind = 'quick_checkin' then
            v_base := case when v_total_count = 0
                then coalesce((v_rules->>'quick_checkin_fish')::int, 10)
                else 0 end;
        else
            if v_total_count = 0 then
                v_base := coalesce((v_rules->>'daily_first_journal_fish')::int, 30);
            elsif v_full_count = 0 then
                v_base := greatest(
                    0,
                    coalesce((v_rules->>'daily_first_journal_fish')::int, 30)
                        - coalesce((v_rules->>'quick_checkin_fish')::int, 10)
                );
            else
                v_base := coalesce((v_rules->>'extra_journal_fish')::int, 10);
            end if;
        end if;

        v_scaled := round(v_base * v_multiplier);
        v_daily_cap := case when v_is_pro
            then greatest(
                coalesce((v_rules->>'daily_journal_fish_cap')::int, 60),
                coalesce((v_rules->>'pro_daily_journal_fish_cap')::int, 75)
            )
            else coalesce((v_rules->>'daily_journal_fish_cap')::int, 60)
        end;
        v_room := greatest(0, v_daily_cap - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || v_date_key, v_entry_kind
            );
            v_awarded_new := true;
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));

            with awarded as (
                insert into public.user_event_daily_points (user_id, event_id, day_key, points_awarded)
                select v_user_id, e.id, v_date_key, 20
                from public.seasonal_events e
                where e.is_active
                  and now() between e.available_from and e.available_until
                  and v_date between (e.available_from at time zone 'UTC')::date and (e.available_until at time zone 'UTC')::date
                on conflict do nothing returning event_id
            )
            insert into public.user_event_progress (user_id, event_id, points)
            select v_user_id, event_id, 20 from awarded
            on conflict (user_id, event_id) do update set points = public.user_event_progress.points + 20;
        elsif v_base > 0 and v_entry_kind = 'full_journal' then
            insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, note)
            values (v_user_id, 0, v_profile.fish_balance, 'journal_reward', 'day:' || v_date_key, v_journal_key, 'capped')
            on conflict (user_id, idempotency_key) do nothing;
        end if;
    end if;

    v_cursor := v_date;
    while v_steps < 3650 loop
        exit when not exists (
            select 1
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward'
              and ref_id = 'day:' || to_char(v_cursor, 'YYYY-MM-DD')
            union all
            select 1
            from public.streak_freezes
            where user_id = v_user_id
              and day_key = to_char(v_cursor, 'YYYY-MM-DD')
        );
        v_computed_streak := v_computed_streak + 1;
        v_cursor := v_cursor - 1;
        v_steps := v_steps + 1;
    end loop;

    if v_awarded_new
       and v_date >= v_today_utc - 1
       and v_computed_streak > 0
       and v_computed_streak % 7 = 0 then
        v_streak_start := to_char(v_date - (v_computed_streak - 1), 'YYYY-MM-DD');
        v_legacy_streak_key := 'streak7:' || v_date_key || ':' || v_computed_streak::text;
        v_legacy_user_streak_key := 'streak7:' || v_user_id::text || ':' || v_date_key || ':' || v_computed_streak::text;
        v_streak_key := 'streak7s:' || v_user_id::text || ':' || v_streak_start || ':' || v_computed_streak::text;
        if not exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and (
                  idempotency_key in (v_streak_key, v_legacy_user_streak_key, v_legacy_streak_key)
                  or (
                      reason_type = 'streak_bonus'
                      and created_at >= now() - interval '6 days'
                  )
              )
        ) then
            v_fish := coalesce((v_rules->>'streak_7_bonus_fish')::int, 100);
            if v_fish > 0 then
                v_balance := public.apply_fish_delta(
                    v_user_id, v_fish, 'streak_bonus', v_streak_key, 'streak:' || v_computed_streak::text, null
                );
                v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                    'delta', v_fish, 'reason_type', 'streak_bonus', 'idempotency_key', v_streak_key, 'balance', v_balance
                ));
            end if;
        end if;
    end if;

    select fish_balance into v_balance from public.user_profiles where id = v_user_id;
    return jsonb_build_object(
        'grants', v_grants,
        'fish_balance', v_balance,
        'computed_streak', v_computed_streak
    );
end;
$$;

revoke all on function public.claim_journal_reward(text, text, integer, text) from public, anon, authenticated;
grant execute on function public.claim_journal_reward(text, text, integer, text) to authenticated;

create or replace function public.claim_event_tier(
    p_event_id text,
    p_tier integer,
    p_track text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_event_id text := btrim(coalesce(p_event_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_event public.seasonal_events%rowtype;
    v_progress public.user_event_progress%rowtype;
    v_tier_obj jsonb;
    v_ledger_points integer := 0;
    v_points_req integer := 0;
    v_fish integer := 0;
    v_item_id text;
    v_item_stackable boolean;
    v_item_max_owned integer;
    v_is_pro boolean;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_event_id is null
       or p_event_id ~ E'[\\x00-\\x1f\\x7f]'
       or v_event_id = ''
       or length(v_event_id) > 128
       or p_tier is null
       or p_track is null
       or p_track not in ('free', 'pro')
       or length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_event
    from public.seasonal_events
    where id = v_event_id
      and is_active = true
      and now() between available_from and available_until;

    if not found then
        raise exception 'EVENT_NOT_ACTIVE';
    end if;

    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if p_track = 'pro' and not v_is_pro then
        raise exception 'PRO_REQUIRED';
    end if;

    select elem into v_tier_obj
    from jsonb_array_elements(v_event.tiers) as elem
    where (elem->>'tier')::integer = p_tier
    limit 1;

    if v_tier_obj is null then
        raise exception 'TIER_NOT_FOUND';
    end if;

    select (count(distinct ref_id) * 20)::integer into v_ledger_points
    from public.fish_ledger
    where user_id = v_user_id
      and reason_type = 'journal_reward'
      and ref_id ~ '^day:[0-9]{4}-[0-9]{2}-[0-9]{2}$'
      and created_at >= v_event.available_from
      and created_at <= v_event.available_until
      and substring(ref_id from 5)::date between (v_event.available_from at time zone 'UTC')::date
                                             and (v_event.available_until at time zone 'UTC')::date;

    insert into public.user_event_progress (user_id, event_id, points)
    values (v_user_id, v_event_id, coalesce(v_ledger_points, 0))
    on conflict (user_id, event_id) do update
        set points = greatest(public.user_event_progress.points, excluded.points);

    select * into v_progress
    from public.user_event_progress
    where user_id = v_user_id and event_id = v_event_id
    for update;

    v_points_req := coalesce((v_tier_obj->>'points_required')::integer, 0);
    if v_progress.points < v_points_req then
        raise exception 'INSUFFICIENT_EVENT_POINTS';
    end if;

    if p_track = 'free' then
        if p_tier = any(v_progress.claimed_free_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'free_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'free_reward_item_id';
        update public.user_event_progress
        set claimed_free_tiers = array_append(claimed_free_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    elsif p_track = 'pro' then
        if p_tier = any(v_progress.claimed_pro_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'pro_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'pro_reward_item_id';
        update public.user_event_progress
        set claimed_pro_tiers = array_append(claimed_pro_tiers, p_tier)
        where user_id = v_user_id and event_id = v_event_id;
    else
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, 'seasonal_event', v_idem_key, v_event_id || ':' || p_track || ':' || p_tier, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_item_id is not null and v_item_id <> '' then
        select stackable, max_owned into v_item_stackable, v_item_max_owned
        from public.shop_items
        where id = v_item_id;

        if found then
            insert into public.user_items (user_id, item_id, quantity)
            values (v_user_id, v_item_id, 1)
            on conflict (user_id, item_id) do update
                set quantity = case
                    when v_item_stackable then
                        case
                            when v_item_max_owned is not null
                            then greatest(public.user_items.quantity, least(v_item_max_owned, public.user_items.quantity + 1))
                            else public.user_items.quantity + 1
                        end
                    else greatest(1, public.user_items.quantity)
                end;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'delta', v_fish,
        'item_id', v_item_id,
        'points', v_progress.points,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.claim_event_tier(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.claim_event_tier(text, integer, text, text) to authenticated;

create or replace function public.claim_reward(
    p_reason text,
    p_ref_id text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_reason text := lower(btrim(coalesce(p_reason, ''), E' \t\n\r\f\v'));
    v_canonical_reason text;
    v_ref_id text := nullif(btrim(coalesce(p_ref_id, ''), E' \t\n\r\f\v'), '');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_is_pro boolean;
    v_rules jsonb;
    v_rule jsonb;
    v_defs jsonb;
    v_ach_elem jsonb;
    v_ach_metric text;
    v_ach_threshold integer;
    v_metric_value integer := 0;
    v_today_utc date;
    v_today_utc_text text;
    v_current_month text;
    v_prev_month text;
    v_next_month text;
    v_earliest_quest_date date;
    v_quest_day text;
    v_quest_date date;
    v_quest_id text;
    v_canonical_quest_ref text;
    v_level_num integer;
    v_raw_xp text;
    v_xp integer := 0;
    v_server_level integer := 1;
    v_adv_seed_str text;
    v_adv_seed_mod integer;
    v_custom_fish integer;
    v_amount integer;
    v_cap integer;
    v_earned integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_reason) < 2
       or length(v_reason) > 64
       or length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or length(coalesce(v_ref_id, '')) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    if v_reason in (
        'gacha_refund',
        'seasonal_event',
        'friend_greeting',
        'welcome_gift',
        'journal_reward',
        'streak_bonus',
        'announcement_gift',
        'admin_adjust',
        'starter_pack'
    ) then
        raise exception 'INTERNAL_REWARD_REASON';
    end if;

    if coalesce(p_reason, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_REWARD_INPUT';
    end if;

    if v_reason not in (
        'quest',
        'achievement',
        'adventure_return',
        'adventure_reward',
        'mood_jar',
        'return_gift',
        'penguin_energized_bonus',
        'ad_fish_topup',
        'penguin_level_gift',
        'penguin_level_gift_double'
    ) then
        raise exception 'UNKNOWN_REWARD_REASON';
    end if;

    v_canonical_reason := case
        when v_reason = 'adventure_reward' then 'adventure_return'
        else v_reason
    end;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) then
        return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    v_is_pro := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    v_today_utc := (now() at time zone 'UTC')::date;
    v_today_utc_text := to_char(v_today_utc, 'YYYY-MM-DD');

    if v_canonical_reason in ('penguin_level_gift', 'penguin_level_gift_double') then
        if v_ref_id is null
           or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]'
           or v_ref_id !~ '^lv_([2-9]|1[0-9]|20)$' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
        v_level_num := substring(v_ref_id from '^lv_([0-9]+)$')::integer;
        if exists (
            select 1 from public.user_penguin_level_claims
            where user_id = v_user_id and level = v_level_num
        ) or exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type in ('penguin_level_gift', 'penguin_level_gift_double')
              and ref_id in (v_ref_id, 'lvl_' || v_level_num::text)
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
        v_raw_xp := coalesce(v_profile.penguin_state->>'affectionXP', '0');
        if v_raw_xp ~ '^[0-9]{1,7}$' then
            v_xp := least(v_raw_xp::integer, 1000000);
        end if;
        v_server_level := public.penguin_level_for_xp(v_xp);
        if v_level_num > v_server_level then
            raise exception 'LEVEL_NOT_REACHED';
        end if;
    elsif v_canonical_reason = 'adventure_return' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type in ('adventure_return', 'adventure_reward')
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
        v_adv_seed_str := substring(v_ref_id from ':seed:([0-9]{1,18})$');
        if v_adv_seed_str is not null then
            v_adv_seed_mod := ((v_adv_seed_str::bigint % 11)::integer + 11) % 11;
            v_custom_fish := least(30, 10 + v_adv_seed_mod + case when v_is_pro then 10 else 0 end);
        end if;
    elsif v_canonical_reason = 'mood_jar' then
        v_current_month := to_char(now() at time zone 'UTC', 'YYYY-MM');
        v_prev_month := to_char((date_trunc('month', now() at time zone 'UTC') - interval '1 day'), 'YYYY-MM');
        v_next_month := to_char(((now() at time zone 'UTC') + interval '1 day'), 'YYYY-MM');
        if v_ref_id is null
           or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]'
           or v_ref_id !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
           or v_ref_id not in (v_current_month, v_prev_month, v_next_month) then
            raise exception 'BAD_MONTH';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'mood_jar'
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    elsif v_canonical_reason = 'achievement' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'INVALID_ACHIEVEMENT';
        end if;
        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'achievement_definitions';

        select elem into v_ach_elem
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_ref_id
          and coalesce((elem->>'is_active')::boolean, true) = true
        limit 1;

        v_custom_fish := coalesce((v_ach_elem->>'reward_fish')::integer, 0);
        if v_ach_elem is null or v_custom_fish <= 0 then
            raise exception 'INVALID_ACHIEVEMENT';
        end if;

        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'achievement'
              and ref_id = v_ref_id
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;

        v_ach_metric := coalesce(v_ach_elem->>'metric', '');
        v_ach_threshold := greatest(1, coalesce((v_ach_elem->>'threshold')::integer, 1));
        if v_ach_metric = 'total_entries' then
            select count(*)::integer into v_metric_value
            from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'journal_reward';
            if v_metric_value < v_ach_threshold then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        elsif v_ach_metric = 'streak_days' then
            select count(distinct day_ref)::integer into v_metric_value
            from (
                select substring(ref_id from 5) as day_ref
                from public.fish_ledger
                where user_id = v_user_id
                  and reason_type = 'journal_reward'
                  and ref_id like 'day:%'
                union
                select day_key as day_ref
                from public.streak_freezes
                where user_id = v_user_id
            ) d;
            if v_metric_value < v_ach_threshold then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        elsif v_ach_metric = 'owned_collection' then
            select (
                (select count(*) from public.user_inventory where user_id = v_user_id)
                + (select count(*) from public.user_items where user_id = v_user_id and quantity > 0)
            )::integer into v_metric_value;
            if v_metric_value < v_ach_threshold then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        else
            if not exists (
                select 1 from public.fish_ledger
                where user_id = v_user_id and reason_type = 'journal_reward'
            ) then
                raise exception 'ACHIEVEMENT_NOT_MET';
            end if;
        end if;
    elsif v_canonical_reason = 'quest' then
        if v_ref_id is null or coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'INVALID_QUEST';
        end if;

        v_earliest_quest_date := greatest(v_today_utc - 14, (v_profile.created_at at time zone 'UTC')::date - 1);
        if v_ref_id ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}:[a-z0-9_]+$' then
            v_quest_day := left(v_ref_id, 10);
            begin
                v_quest_date := v_quest_day::date;
            exception when others then
                raise exception 'INVALID_QUEST';
            end;
            if to_char(v_quest_date, 'YYYY-MM-DD') <> v_quest_day then
                raise exception 'INVALID_QUEST';
            end if;
            if v_quest_date < v_earliest_quest_date or v_quest_date > v_today_utc + 1 then
                raise exception 'INVALID_QUEST';
            end if;
            v_quest_id := substring(v_ref_id from 12);
        elsif v_ref_id ~ '^[a-z0-9_]+$' then
            v_quest_day := v_today_utc_text;
            v_quest_id := v_ref_id;
        else
            raise exception 'INVALID_QUEST';
        end if;

        select config_value into v_defs
        from public.app_remote_config
        where config_key = 'quest_definitions';

        select (elem->>'reward_fish')::integer into v_custom_fish
        from jsonb_array_elements(coalesce(v_defs, '[]'::jsonb)) as elem
        where elem->>'id' = v_quest_id
          and coalesce((elem->>'is_active')::boolean, true) = true
        limit 1;

        if v_custom_fish is null or v_custom_fish <= 0 then
            raise exception 'INVALID_QUEST';
        end if;

        v_canonical_quest_ref := v_quest_day || ':' || v_quest_id;

        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'quest'
              and (
                  ref_id = v_canonical_quest_ref
                  or (
                      v_quest_day = v_today_utc_text
                      and created_at >= date_trunc('day', now(), 'UTC')
                      and ref_id = v_quest_id
                  )
              )
        ) then
            return jsonb_build_object('status', 'replay', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;

        v_ref_id := v_canonical_quest_ref;
    elsif v_canonical_reason = 'return_gift' then
        if coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
        if exists (
            select 1 from public.fish_ledger
            where user_id = v_user_id
              and reason_type = 'return_gift'
              and created_at >= now() - interval '7 days'
        ) then
            return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
        end if;
    else
        if coalesce(p_ref_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_REWARD_INPUT';
        end if;
    end if;

    select config_value into v_rules
    from public.app_remote_config
    where config_key = 'reward_rules';

    v_rule := coalesce(v_rules, '{}'::jsonb)->v_canonical_reason;
    if v_rule is null then
        if v_canonical_reason = 'penguin_level_gift' then
            v_amount := 15;
            v_cap := 300;
        elsif v_canonical_reason = 'penguin_level_gift_double' then
            v_amount := 30;
            v_cap := 300;
        else
            raise exception 'UNKNOWN_REWARD_REASON';
        end if;
    else
        v_amount := coalesce((v_rule->>'amount')::integer, 0);
        v_cap := coalesce((v_rule->>'daily_cap')::integer, 0);
    end if;

    if v_canonical_reason in ('quest', 'achievement', 'adventure_return') and v_custom_fish is not null and v_custom_fish > 0 then
        v_amount := v_custom_fish;
    end if;

    if v_amount <= 0 or v_cap <= 0 then
        return jsonb_build_object('status', 'capped', 'delta', 0, 'fish_balance', v_profile.fish_balance);
    end if;

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_user_id
      and (
          reason_type = v_canonical_reason
          or (v_canonical_reason = 'adventure_return' and reason_type = 'adventure_reward')
          or (
              v_canonical_reason in ('penguin_level_gift', 'penguin_level_gift_double')
              and reason_type in ('penguin_level_gift', 'penguin_level_gift_double')
          )
      )
      and delta > 0
      and created_at >= date_trunc('day', now(), 'UTC');

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, v_canonical_reason, v_idem_key, v_ref_id, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_canonical_reason in ('penguin_level_gift', 'penguin_level_gift_double') and v_level_num is not null then
        insert into public.user_penguin_level_claims (
            user_id, level, doubled, fish_granted, idempotency_key
        ) values (
            v_user_id, v_level_num, v_canonical_reason = 'penguin_level_gift_double', v_fish, v_idem_key
        )
        on conflict (user_id, level) do nothing;
    end if;

    return jsonb_build_object('status', 'claimed', 'delta', v_fish, 'fish_balance', v_balance);
end;
$$;

revoke all on function public.claim_reward(text, text, text) from public, anon, authenticated;
grant execute on function public.claim_reward(text, text, text) to authenticated;

create or replace function public.claim_pro_monthly_perks(
    p_month_key text,
    p_idempotency_key text default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_month_key text := btrim(coalesce(p_month_key, ''), E' \t\n\r\f\v');
    v_idem_key text;
    v_current_month text := to_char(now() at time zone 'UTC', 'YYYY-MM');
    v_prev_day_month text := to_char((now() at time zone 'UTC') - interval '1 day', 'YYYY-MM');
    v_next_day_month text := to_char((now() at time zone 'UTC') + interval '1 day', 'YYYY-MM');
    v_profile public.user_profiles%rowtype;
    v_existing_claim public.pro_monthly_claims%rowtype;
    v_is_pro_active boolean;
    v_freeze_qty integer := 0;
    v_granted_freeze boolean := false;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_month_key is null
       or p_month_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_month_key !~ '^[0-9]{4}-(0[1-9]|1[0-2])$'
       or v_month_key not in (v_current_month, v_prev_day_month, v_next_day_month) then
        raise exception 'BAD_MONTH';
    end if;

    if p_idempotency_key is not null then
        v_idem_key := btrim(p_idempotency_key, E' \t\n\r\f\v');
        if length(v_idem_key) < 4 or p_idempotency_key ~ E'[\\x00-\\x1f\\x7f]' then
            raise exception 'BAD_IDEMPOTENCY_KEY';
        end if;
    else
        v_idem_key := null;
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    if v_idem_key is not null then
        select * into v_existing_claim
        from public.pro_monthly_claims
        where user_id = v_user_id
          and idempotency_key = v_idem_key;

        if found then
            return jsonb_build_object(
                'status', 'replay',
                'month_key', v_existing_claim.month_key,
                'gift_item_id', 'pro_monthly_gift_item',
                'granted_freeze', false
            );
        end if;
    end if;

    if exists (
        select 1 from public.pro_monthly_claims
        where user_id = v_user_id and month_key = v_month_key
    ) then
        return jsonb_build_object('status', 'already_claimed', 'month_key', v_month_key);
    end if;

    insert into public.pro_monthly_claims (user_id, month_key, idempotency_key)
    values (v_user_id, v_month_key, v_idem_key)
    on conflict (user_id, idempotency_key) where idempotency_key is not null do nothing;
    if not found then
        return jsonb_build_object(
            'status', 'replay',
            'month_key', v_month_key,
            'gift_item_id', 'pro_monthly_gift_item',
            'granted_freeze', false
        );
    end if;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, 'pro_monthly_gift_item', 1)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + 1;

    select coalesce(quantity, 0) into v_freeze_qty
    from public.user_items
    where user_id = v_user_id and item_id = 'item_streak_freeze';

    if coalesce(v_freeze_qty, 0) < 2 then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, 'item_streak_freeze', 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(public.user_items.quantity, least(2, public.user_items.quantity + 1));
        v_granted_freeze := true;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'month_key', v_month_key,
        'gift_item_id', 'pro_monthly_gift_item',
        'granted_freeze', v_granted_freeze
    );
end;
$$;

revoke all on function public.claim_pro_monthly_perks(text, text) from public, anon, authenticated;
grant execute on function public.claim_pro_monthly_perks(text, text) to authenticated;

create or replace function public.apply_streak_freeze(
    p_day_key text,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_day_key text := btrim(coalesce(p_day_key, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_day date;
    v_today_utc date;
    v_existing_freeze public.streak_freezes%rowtype;
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;
    if p_day_key is null
       or p_day_key ~ E'[\\x00-\\x1f\\x7f]'
       or v_day_key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
        raise exception 'BAD_DATE';
    end if;

    begin
        v_day := v_day_key::date;
    exception when others then
        raise exception 'BAD_DATE';
    end;
    if to_char(v_day, 'YYYY-MM-DD') <> v_day_key then
        raise exception 'BAD_DATE';
    end if;

    v_today_utc := (now() at time zone 'UTC')::date;
    if v_day > v_today_utc + 1 or v_day < v_today_utc - 14 then
        raise exception 'BAD_DATE';
    end if;

    perform 1 from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_existing_freeze
    from public.streak_freezes
    where user_id = v_user_id
      and idempotency_key = v_idem_key;

    if found then
        select coalesce(quantity, 0) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = 'item_streak_freeze';
        return jsonb_build_object(
            'status', 'replay',
            'day_key', v_existing_freeze.day_key,
            'remaining', coalesce(v_remaining, 0)
        );
    end if;

    if exists (
        select 1 from public.streak_freezes
        where user_id = v_user_id and day_key = v_day_key
    ) then
        select coalesce(quantity, 0) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = 'item_streak_freeze';
        return jsonb_build_object(
            'status', 'already_frozen',
            'day_key', v_day_key,
            'remaining', coalesce(v_remaining, 0)
        );
    end if;

    update public.user_items
    set quantity = quantity - 1
    where user_id = v_user_id
      and item_id = 'item_streak_freeze'
      and quantity >= 1
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.streak_freezes (user_id, day_key, idempotency_key)
    values (v_user_id, v_day_key, v_idem_key)
    on conflict (user_id, idempotency_key) where idempotency_key is not null do nothing;

    return jsonb_build_object(
        'status', 'frozen',
        'day_key', v_day_key,
        'remaining', coalesce(v_remaining, 0)
    );
end;
$$;

revoke all on function public.apply_streak_freeze(text, text) from public, anon, authenticated;
grant execute on function public.apply_streak_freeze(text, text) to authenticated;

create or replace function public.consume_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text,
    p_ref_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item_id text := btrim(coalesce(p_item_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_item_kind text;
    v_existing public.item_consumption_log%rowtype;
    v_remaining integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_quantity is null or p_quantity < 1 or p_quantity > 999 then
        raise exception 'INVALID_QUANTITY';
    end if;
    if length(v_idem_key) < 4
       or length(v_idem_key) > 128
       or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;
    if v_item_id = '' or v_item_id in ('item_streak_freeze', 'item_gacha_voucher') then
        raise exception 'ITEM_NOT_CONSUMABLE';
    end if;

    select kind into v_item_kind
    from public.shop_items
    where id = v_item_id;

    if not found or v_item_kind not in ('food', 'consumable') then
        raise exception 'ITEM_NOT_CONSUMABLE';
    end if;

    perform 1 from public.user_profiles where id = v_user_id for update;

    select * into v_existing
    from public.item_consumption_log
    where user_id = v_user_id
      and idempotency_key = v_idem_key;

    if found then
        select coalesce(quantity, v_existing.remaining_quantity) into v_remaining
        from public.user_items
        where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'item_id', v_item_id,
            'quantity', coalesce(v_remaining, v_existing.remaining_quantity)
        );
    end if;

    update public.user_items
    set quantity = quantity - p_quantity
    where user_id = v_user_id
      and item_id = v_item_id
      and quantity >= p_quantity
    returning quantity into v_remaining;

    if not found then
        raise exception 'INSUFFICIENT_ITEMS';
    end if;

    insert into public.item_consumption_log (idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id)
    values (v_idem_key, v_user_id, v_item_id, p_quantity, v_remaining, left(coalesce(p_ref_id, ''), 128))
    on conflict (user_id, idempotency_key) do nothing;

    return jsonb_build_object(
        'status', 'consumed',
        'item_id', v_item_id,
        'quantity', v_remaining
    );
end;
$$;

revoke all on function public.consume_item(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.consume_item(text, integer, text, text) to authenticated;

create or replace function public.purchase_sticker_pack(
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_is_pro_active boolean;
    v_base_price integer;
    v_final_price integer;
    v_acquired_via text;
    v_new_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.sticker_pack_purchase_log
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) or exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (select 1 from public.user_inventory where user_id = v_user_id and pack_id = p_pack_id) then
        return jsonb_build_object('status', 'already_owned', 'fish_balance', v_profile.fish_balance);
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_price := greatest(0, case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end);

    if v_pack.sale_price_fish is not null
       and (v_pack.sale_until is null or v_pack.sale_until > now())
       and v_pack.sale_price_fish < v_base_price then
        v_final_price := v_pack.sale_price_fish;
        v_acquired_via := case
            when v_final_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_final_price := v_base_price;
        if v_is_pro_active then
            v_acquired_via := case when v_final_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_final_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_final_price, 'shop_purchase', v_idem_key, p_pack_id::text, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.sticker_pack_purchase_log (
        idempotency_key, user_id, pack_id, paid_fish, acquired_via
    ) values (
        v_idem_key, v_user_id, p_pack_id, v_final_price, v_acquired_via
    )
    on conflict (user_id, idempotency_key) do nothing;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_user_id, p_pack_id, v_acquired_via, v_final_price)
    on conflict (user_id, pack_id) do nothing;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_final_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance
    );
end;
$$;

revoke all on function public.purchase_sticker_pack(uuid, text) from public, anon, authenticated;
grant execute on function public.purchase_sticker_pack(uuid, text) to authenticated;

create or replace function public.gift_sticker_pack(
    p_friend_display_code text,
    p_pack_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(btrim(coalesce(p_friend_display_code, ''), E' \t\n\r\f\v'));
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_recipient_id uuid;
    v_profile public.user_profiles%rowtype;
    v_recipient public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_low uuid;
    v_high uuid;
    v_is_pro_active boolean;
    v_base_price integer;
    v_final_price integer;
    v_new_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if v_code = '' or coalesce(p_friend_display_code, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select id into v_recipient_id
    from public.user_profiles
    where upper(display_code) = v_code;

    if v_recipient_id is null then
        raise exception 'FRIEND_NOT_FOUND';
    end if;
    if v_recipient_id = v_me then
        raise exception 'CANNOT_GIFT_SELF';
    end if;

    v_low := least(v_me, v_recipient_id);
    v_high := greatest(v_me, v_recipient_id);
    perform 1 from public.user_profiles where id in (v_low, v_high) order by id for update;

    select * into v_profile from public.user_profiles where id = v_me;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;
    select * into v_recipient from public.user_profiles where id = v_recipient_id;
    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.sticker_pack_gifts
        where sender_id = v_me and idempotency_key = v_idem_key
    ) or exists (
        select 1 from public.fish_ledger
        where user_id = v_me and idempotency_key = v_idem_key
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if not exists (
        select 1 from public.friendships
        where user_low = v_low and user_high = v_high and status = 'accepted'
    ) then
        raise exception 'NOT_FRIENDS';
    end if;

    select * into v_pack
    from public.sticker_packs
    where id = p_pack_id
      and status = 'published'
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'PACK_UNAVAILABLE';
    end if;

    if exists (
        select 1 from public.user_inventory
        where user_id = v_recipient.id and pack_id = p_pack_id
    ) then
        raise exception 'RECIPIENT_ALREADY_OWNS';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_pack.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_price := greatest(0, case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end);

    if v_pack.sale_price_fish is not null
       and (v_pack.sale_until is null or v_pack.sale_until > now())
       and v_pack.sale_price_fish < v_base_price then
        v_final_price := v_pack.sale_price_fish;
    else
        v_final_price := v_base_price;
    end if;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_recipient.id, p_pack_id, 'friend_gift', v_final_price);

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_me, -v_final_price, 'gift_sticker_pack', v_idem_key, p_pack_id::text, 'gift:' || v_recipient.display_code
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.sticker_pack_gifts (sender_id, recipient_id, pack_id, paid_fish, idempotency_key)
    values (v_me, v_recipient.id, p_pack_id, v_final_price, v_idem_key)
    on conflict (sender_id, idempotency_key) do nothing;

    return jsonb_build_object(
        'status', 'gifted',
        'paid_fish', v_final_price,
        'fish_balance', v_new_balance,
        'recipient_display_code', v_recipient.display_code
    );
end;
$$;

revoke all on function public.gift_sticker_pack(text, uuid, text) from public, anon, authenticated;
grant execute on function public.gift_sticker_pack(text, uuid, text) to authenticated;

create or replace function public.purchase_item(
    p_item_id text,
    p_quantity integer,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_item_id text := btrim(coalesce(p_item_id, ''), E' \t\n\r\f\v');
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_profile public.user_profiles%rowtype;
    v_item public.shop_items%rowtype;
    v_child_item public.shop_items%rowtype;
    v_owned integer := 0;
    v_is_pro_active boolean;
    v_base_unit integer;
    v_unit_price integer;
    v_total_price integer;
    v_acquired_via text;
    v_new_balance integer;
    v_new_quantity integer;
    v_meta jsonb;
    v_child_id text;
    v_total_child_sum integer := 0;
    v_unowned_child_sum integer := 0;
    v_child_count integer := 0;
    v_owned_child_count integer := 0;
    v_child_price integer := 0;
    v_child_owned integer := 0;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_quantity is null or p_quantity < 1 or p_quantity > 999 then
        raise exception 'INVALID_QUANTITY';
    end if;

    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    if v_item_id = '' or coalesce(p_item_id, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (
        select 1 from public.item_purchase_log
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) or exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) then
        select coalesce(quantity, 0) into v_owned
        from public.user_items where user_id = v_user_id and item_id = v_item_id;
        return jsonb_build_object(
            'status', 'replay',
            'fish_balance', v_profile.fish_balance,
            'quantity', coalesce(v_owned, 0)
        );
    end if;

    select * into v_item
    from public.shop_items
    where id = v_item_id
      and is_available = true
      and (available_from is null or available_from <= now())
      and (available_until is null or available_until >= now());

    if not found then
        raise exception 'ITEM_UNAVAILABLE';
    end if;

    if not v_item.stackable and p_quantity > 1 then
        raise exception 'INVALID_QUANTITY';
    end if;

    select quantity into v_owned
    from public.user_items
    where user_id = v_user_id and item_id = v_item_id
    for update;
    v_owned := coalesce(v_owned, 0);

    if not v_item.stackable and v_owned >= 1 then
        if v_item.kind = 'bundle' then
            begin
                v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
            exception when others then
                v_meta := '{}'::jsonb;
            end;
            if jsonb_typeof(v_meta->'item_ids') = 'array' then
                for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                    select * into v_child_item from public.shop_items where id = v_child_id;
                    if found and not v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end loop;
            end if;
        end if;
        return jsonb_build_object(
            'status', 'already_owned',
            'paid_fish', 0,
            'acquired_via', 'already_owned',
            'fish_balance', v_profile.fish_balance,
            'quantity', v_owned
        );
    end if;

    if v_item.max_owned is not null and v_owned + p_quantity > v_item.max_owned then
        raise exception 'MAX_OWNED_REACHED';
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());
    if v_item.is_pro_exclusive and not v_is_pro_active then
        raise exception 'PRO_REQUIRED';
    end if;

    v_base_unit := greatest(0, case when v_is_pro_active then v_item.pro_price_fish else v_item.regular_price_fish end);

    if v_item.kind = 'bundle' and not v_item.stackable then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select greatest(0, case when v_is_pro_active then pro_price_fish else regular_price_fish end)
                  into v_child_price
                from public.shop_items where id = v_child_id;

                if found then
                    v_child_count := v_child_count + 1;
                    v_total_child_sum := v_total_child_sum + v_child_price;
                    select coalesce(quantity, 0) into v_child_owned
                    from public.user_items where user_id = v_user_id and item_id = v_child_id;
                    if coalesce(v_child_owned, 0) >= 1 then
                        v_owned_child_count := v_owned_child_count + 1;
                    else
                        v_unowned_child_sum := v_unowned_child_sum + v_child_price;
                    end if;
                end if;
            end loop;

            if v_child_count > 0 and v_owned_child_count >= v_child_count then
                return jsonb_build_object(
                    'status', 'already_owned',
                    'paid_fish', 0,
                    'acquired_via', 'already_owned',
                    'fish_balance', v_profile.fish_balance,
                    'quantity', greatest(1, v_owned)
                );
            end if;

            if v_owned_child_count > 0 and v_total_child_sum > 0 and v_base_unit > 0 then
                v_base_unit := least(
                    v_unowned_child_sum,
                    greatest(1, round((v_base_unit::numeric * v_unowned_child_sum::numeric) / v_total_child_sum::numeric)::integer)
                );
            end if;
        end if;
    end if;

    if v_item.sale_price_fish is not null
       and (v_item.sale_until is null or v_item.sale_until > now())
       and v_item.sale_price_fish < v_base_unit then
        v_unit_price := v_item.sale_price_fish;
        v_acquired_via := case
            when v_unit_price = 0 then (case when v_is_pro_active then 'pro_free' else 'free_claim' end)
            else 'sale'
        end;
    else
        v_unit_price := v_base_unit;
        if v_is_pro_active then
            v_acquired_via := case when v_unit_price = 0 then 'pro_free' else 'fish_pro_discount' end;
        else
            v_acquired_via := case when v_unit_price = 0 then 'free_claim' else 'fish_regular' end;
        end if;
    end if;

    v_total_price := v_unit_price * p_quantity;
    if v_total_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_user_id, -v_total_price, 'item_purchase', v_idem_key, v_item_id, v_acquired_via
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.item_purchase_log (
        idempotency_key, user_id, item_id, quantity, paid_fish, acquired_via
    ) values (
        v_idem_key, v_user_id, v_item_id, p_quantity, v_total_price, v_acquired_via
    )
    on conflict (user_id, idempotency_key) do nothing;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_user_id, v_item_id, p_quantity)
    on conflict (user_id, item_id) do update
        set quantity = public.user_items.quantity + excluded.quantity
    returning quantity into v_new_quantity;

    if v_item.kind = 'bundle' then
        begin
            v_meta := coalesce(v_item.metadata_json, '{}')::jsonb;
        exception when others then
            v_meta := '{}'::jsonb;
        end;
        if jsonb_typeof(v_meta->'item_ids') = 'array' then
            for v_child_id in select jsonb_array_elements_text(v_meta->'item_ids') loop
                select * into v_child_item from public.shop_items where id = v_child_id;
                if found then
                    if v_child_item.stackable then
                        insert into public.user_items (user_id, item_id, quantity)
                        values (
                            v_user_id,
                            v_child_id,
                            case
                                when v_child_item.max_owned is not null
                                then least(v_child_item.max_owned, p_quantity)
                                else p_quantity
                            end
                        )
                        on conflict (user_id, item_id) do update
                            set quantity = case
                                when v_child_item.max_owned is not null
                                then greatest(public.user_items.quantity, least(v_child_item.max_owned, public.user_items.quantity + p_quantity))
                                else public.user_items.quantity + p_quantity
                            end;
                    else
                        insert into public.user_items (user_id, item_id, quantity)
                        values (v_user_id, v_child_id, 1)
                        on conflict (user_id, item_id) do update
                            set quantity = greatest(1, public.user_items.quantity);
                    end if;
                end if;
            end loop;
        end if;
    end if;

    return jsonb_build_object(
        'status', 'purchased',
        'paid_fish', v_total_price,
        'acquired_via', v_acquired_via,
        'fish_balance', v_new_balance,
        'quantity', v_new_quantity
    );
end;
$$;

revoke all on function public.purchase_item(text, integer, text) from public, anon, authenticated;
grant execute on function public.purchase_item(text, integer, text) to authenticated;

create or replace function public.pull_gacha(
    p_idempotency_key text,
    p_use_voucher boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid := auth.uid();
    v_idem_key text := btrim(coalesce(p_idempotency_key, ''), E' \t\n\r\f\v');
    v_use_voucher boolean := coalesce(p_use_voucher, false);
    v_profile public.user_profiles%rowtype;
    v_existing_log public.gacha_pull_log%rowtype;
    v_cost integer := 60;
    v_balance integer;
    v_voucher_remaining integer;
    v_roll integer;
    v_consecutive_dups integer;
    v_pity_triggered boolean := false;
    v_random double precision := random();
    v_item_id text;
    v_rarity text;
    v_refund integer := 0;
    v_refund_key text;
    v_is_dup boolean := false;
    v_bonus_items text[] := array[]::text[];
    v_bonus_id text;
    v_bonus_stackable boolean;
    v_bonus_max_owned integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if length(v_idem_key) < 4 or coalesce(p_idempotency_key, '') ~ E'[\\x00-\\x1f\\x7f]' then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile
    from public.user_profiles
    where id = v_user_id
    for update;

    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    select * into v_existing_log
    from public.gacha_pull_log
    where user_id = v_user_id
      and idempotency_key = v_idem_key;

    if found then
        return jsonb_build_object(
            'status', 'replay',
            'item_id', v_existing_log.item_id,
            'rarity', v_existing_log.rarity,
            'is_duplicate', v_existing_log.is_duplicate,
            'refund_fish', v_existing_log.refund_fish,
            'used_voucher', v_existing_log.used_voucher,
            'fish_balance', v_profile.fish_balance
        );
    end if;

    if exists (
        select 1 from public.fish_ledger
        where user_id = v_user_id and idempotency_key = v_idem_key
    ) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    if v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now()) then
        v_cost := 45;
    end if;

    if v_use_voucher then
        if exists (
            select 1 from public.item_consumption_log
            where user_id = v_user_id
              and idempotency_key = 'gacha_voucher:' || v_idem_key
        ) then
            return jsonb_build_object('status', 'replay', 'used_voucher', true, 'fish_balance', v_profile.fish_balance);
        end if;

        update public.user_items
        set quantity = quantity - 1
        where user_id = v_user_id
          and item_id = 'item_gacha_voucher'
          and quantity >= 1
        returning quantity into v_voucher_remaining;

        if not found then
            raise exception 'INSUFFICIENT_ITEMS';
        end if;

        insert into public.item_consumption_log (
            idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id
        ) values (
            'gacha_voucher:' || v_idem_key, v_user_id, 'item_gacha_voucher', 1, v_voucher_remaining, 'gacha_antarctic_box'
        )
        on conflict (user_id, idempotency_key) do nothing;

        v_balance := v_profile.fish_balance;
    else
        v_balance := public.apply_fish_delta(
            v_user_id, -v_cost, 'gacha_pull', v_idem_key, 'gacha_antarctic_box', 'gacha'
        );
    end if;

    insert into public.user_gacha_pity (user_id, consecutive_duplicates)
    values (v_user_id, 0)
    on conflict (user_id) do nothing;

    select consecutive_duplicates into v_consecutive_dups
    from public.user_gacha_pity
    where user_id = v_user_id
    for update;

    if v_consecutive_dups >= 9 then
        with pool(item_id, rarity, weight, ord) as (
            values
                ('gacha_aurora_seal', 'common', 30, 1),
                ('gacha_ice_tea', 'common', 30, 2),
                ('gacha_snow_globe', 'common', 30, 3),
                ('gacha_polaroid_aurora', 'rare', 15, 4),
                ('gacha_knit_hat', 'rare', 15, 5),
                ('gacha_star_lantern', 'rare', 15, 6),
                ('gacha_crown_penguin', 'epic', 5, 7),
                ('gacha_crystal_igloo', 'epic', 5, 8),
                ('gacha_igloo_teapot', 'common', 25, 9),
                ('gacha_aurora_muffin', 'common', 25, 10),
                ('gacha_wooden_sled', 'common', 25, 11),
                ('gacha_message_bottle', 'rare', 14, 12),
                ('gacha_sailor_collar', 'rare', 14, 13),
                ('gacha_music_carousel', 'rare', 14, 14),
                ('gacha_celestial_orrery', 'epic', 5, 15),
                ('gacha_aurora_wings', 'epic', 5, 16)
        ),
        eligible as (
            select p.item_id, p.rarity, p.weight, p.ord
            from pool p
            where not exists (
                select 1 from public.user_gacha_collection c
                where c.user_id = v_user_id and c.item_id = p.item_id
            )
        ),
        weighted as (
            select
                item_id,
                rarity,
                sum(weight) over (order by ord) as cum_weight,
                sum(weight) over () as total_weight
            from eligible
        )
        select w.item_id, w.rarity
          into v_item_id, v_rarity
        from weighted w
        where w.cum_weight > floor(v_random * w.total_weight)::integer
        order by w.cum_weight
        limit 1;

        v_pity_triggered := found;
    end if;

    if not v_pity_triggered then
        v_roll := floor(random() * 272)::integer;
        if v_roll < 30 then
            v_item_id := 'gacha_aurora_seal'; v_rarity := 'common'; v_bonus_items := array['decor_shelf_jar'];
        elsif v_roll < 60 then
            v_item_id := 'gacha_ice_tea'; v_rarity := 'common'; v_bonus_items := array['food_cocoa'];
        elsif v_roll < 90 then
            v_item_id := 'gacha_snow_globe'; v_rarity := 'common'; v_bonus_items := array['item_aurora_snow_charm'];
        elsif v_roll < 105 then
            v_item_id := 'gacha_polaroid_aurora'; v_rarity := 'rare'; v_bonus_items := array['decor_wallpaper_aurora'];
        elsif v_roll < 120 then
            v_item_id := 'gacha_knit_hat'; v_rarity := 'rare'; v_bonus_items := array['outfit_head_beanie'];
        elsif v_roll < 135 then
            v_item_id := 'gacha_star_lantern'; v_rarity := 'rare'; v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
        elsif v_roll < 140 then
            v_item_id := 'gacha_crown_penguin'; v_rarity := 'epic'; v_bonus_items := array['outfit_aura_star'];
        elsif v_roll < 145 then
            v_item_id := 'gacha_crystal_igloo'; v_rarity := 'epic'; v_bonus_items := array['decor_window_arch'];
        elsif v_roll < 170 then
            v_item_id := 'gacha_igloo_teapot'; v_rarity := 'common'; v_bonus_items := array['decor_shelf_books'];
        elsif v_roll < 195 then
            v_item_id := 'gacha_aurora_muffin'; v_rarity := 'common'; v_bonus_items := array['food_berry_tart'];
        elsif v_roll < 220 then
            v_item_id := 'gacha_wooden_sled'; v_rarity := 'common'; v_bonus_items := array['decor_rug_cream'];
        elsif v_roll < 234 then
            v_item_id := 'gacha_message_bottle'; v_rarity := 'rare'; v_bonus_items := array['decor_keepsake_gramophone'];
        elsif v_roll < 248 then
            v_item_id := 'gacha_sailor_collar'; v_rarity := 'rare'; v_bonus_items := array['outfit_neck_bowtie'];
        elsif v_roll < 262 then
            v_item_id := 'gacha_music_carousel'; v_rarity := 'rare'; v_bonus_items := array['decor_lamp_lantern'];
        elsif v_roll < 267 then
            v_item_id := 'gacha_celestial_orrery'; v_rarity := 'epic'; v_bonus_items := array['decor_desk_walnut'];
        else
            v_item_id := 'gacha_aurora_wings'; v_rarity := 'epic'; v_bonus_items := array['outfit_aura_petals'];
        end if;
    else
        case v_item_id
            when 'gacha_aurora_seal' then v_bonus_items := array['decor_shelf_jar'];
            when 'gacha_ice_tea' then v_bonus_items := array['food_cocoa'];
            when 'gacha_snow_globe' then v_bonus_items := array['item_aurora_snow_charm'];
            when 'gacha_polaroid_aurora' then v_bonus_items := array['decor_wallpaper_aurora'];
            when 'gacha_knit_hat' then v_bonus_items := array['outfit_head_beanie'];
            when 'gacha_star_lantern' then v_bonus_items := array['decor_lamp_warm', 'outfit_hand_lantern'];
            when 'gacha_crown_penguin' then v_bonus_items := array['outfit_aura_star'];
            when 'gacha_crystal_igloo' then v_bonus_items := array['decor_window_arch'];
            when 'gacha_igloo_teapot' then v_bonus_items := array['decor_shelf_books'];
            when 'gacha_aurora_muffin' then v_bonus_items := array['food_berry_tart'];
            when 'gacha_wooden_sled' then v_bonus_items := array['decor_rug_cream'];
            when 'gacha_message_bottle' then v_bonus_items := array['decor_keepsake_gramophone'];
            when 'gacha_sailor_collar' then v_bonus_items := array['outfit_neck_bowtie'];
            when 'gacha_music_carousel' then v_bonus_items := array['decor_lamp_lantern'];
            when 'gacha_celestial_orrery' then v_bonus_items := array['decor_desk_walnut'];
            when 'gacha_aurora_wings' then v_bonus_items := array['outfit_aura_petals'];
        end case;
    end if;

    insert into public.user_gacha_collection(user_id, item_id) values (v_user_id, v_item_id)
    on conflict do nothing;
    v_is_dup := not found;

    update public.user_gacha_pity
    set consecutive_duplicates = case when v_is_dup then consecutive_duplicates + 1 else 0 end,
        updated_at = now()
    where user_id = v_user_id
    returning consecutive_duplicates into v_consecutive_dups;

    if v_is_dup then
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_refund_key := 'gacha_refund:' || v_user_id::text || ':' || v_idem_key;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', v_refund_key, v_item_id, 'duplicate'
        );
    else
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = greatest(1, public.user_items.quantity);

        foreach v_bonus_id in array v_bonus_items loop
            select stackable, max_owned into v_bonus_stackable, v_bonus_max_owned
            from public.shop_items
            where id = v_bonus_id;

            if found then
                insert into public.user_items (user_id, item_id, quantity)
                values (v_user_id, v_bonus_id, 1)
                on conflict (user_id, item_id) do update
                    set quantity = case
                        when v_bonus_stackable then
                            case
                                when v_bonus_max_owned is not null
                                then greatest(public.user_items.quantity, least(v_bonus_max_owned, public.user_items.quantity + 1))
                                else public.user_items.quantity + 1
                            end
                        else greatest(1, public.user_items.quantity)
                    end;
            end if;
        end loop;

        if v_item_id = 'gacha_polaroid_aurora' and exists (
            select 1 from public.sticker_packs where id = 'a1000000-0000-4000-8000-000000000006'::uuid
        ) then
            insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
            values (v_user_id, 'a1000000-0000-4000-8000-000000000006'::uuid, 'gacha', 0)
            on conflict (user_id, pack_id) do nothing;
        end if;
    end if;

    insert into public.gacha_pull_log (
        idempotency_key, user_id, used_voucher, item_id, rarity, is_duplicate, refund_fish
    ) values (
        v_idem_key, v_user_id, v_use_voucher, v_item_id, v_rarity, v_is_dup, v_refund
    )
    on conflict (user_id, idempotency_key) do nothing;

    return jsonb_build_object(
        'status', 'pulled',
        'pity_triggered', v_pity_triggered,
        'consecutive_duplicates', v_consecutive_dups,
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'used_voucher', v_use_voucher,
        'fish_balance', v_balance
    );
end;
$$;

revoke all on function public.pull_gacha(text, boolean) from public, anon, authenticated;
grant execute on function public.pull_gacha(text, boolean) to authenticated;

-- ============================================================
-- 4. Account Aliases & Atomic Anonymous Account Link/Merge (P0-06)
-- ============================================================
create table if not exists public.user_linked_account_aliases (
    alias_user_id uuid primary key,
    primary_user_id uuid not null references public.user_profiles(id) on delete cascade,
    linked_at timestamptz not null default now(),
    constraint user_linked_account_aliases_distinct check (alias_user_id <> primary_user_id)
);

create index if not exists idx_user_linked_account_aliases_primary
    on public.user_linked_account_aliases (primary_user_id);

alter table public.user_linked_account_aliases enable row level security;
drop policy if exists "users read own linked aliases" on public.user_linked_account_aliases;
create policy "users read own linked aliases"
    on public.user_linked_account_aliases
    for select
    to authenticated
    using (auth.uid() = primary_user_id);
grant select on public.user_linked_account_aliases to authenticated;

create or replace function public.service_resolve_canonical_user(
    p_user_id uuid
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_current uuid := p_user_id;
    v_next uuid;
    v_hops integer := 0;
begin
    perform public.assert_service_role();
    if v_current is null then
        return null;
    end if;
    while v_hops < 8 loop
        select primary_user_id into v_next
        from public.user_linked_account_aliases
        where alias_user_id = v_current;
        exit when not found or v_next is null or v_next = v_current;
        v_current := v_next;
        v_hops := v_hops + 1;
    end loop;
    return v_current;
end;
$$;
revoke all on function public.service_resolve_canonical_user(uuid) from public, anon, authenticated;
grant execute on function public.service_resolve_canonical_user(uuid) to service_role;

create or replace function public.service_list_account_aliases(
    p_user_id uuid
) returns uuid[]
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_canonical uuid;
    v_aliases uuid[];
begin
    perform public.assert_service_role();
    if p_user_id is null then
        return array[]::uuid[];
    end if;
    v_canonical := public.service_resolve_canonical_user(p_user_id);
    select array_agg(distinct uid) into v_aliases
    from (
        select v_canonical as uid
        union all
        select p_user_id as uid
        union all
        select alias_user_id as uid
        from public.user_linked_account_aliases
        where primary_user_id = v_canonical
    ) s
    where uid is not null;
    return coalesce(v_aliases, array[p_user_id]);
end;
$$;
revoke all on function public.service_list_account_aliases(uuid) from public, anon, authenticated;
grant execute on function public.service_list_account_aliases(uuid) to service_role;

create or replace function public.service_link_anonymous_account(
    p_alias_user_id uuid,
    p_primary_user_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_primary public.user_profiles%rowtype;
    v_alias public.user_profiles%rowtype;
    v_has_alias_profile boolean := false;
    v_best public.verified_store_purchases%rowtype;
    v_moved_receipts integer := 0;
    v_rules jsonb;
    v_welcome integer;
    v_dst_has_activity boolean := false;
    v_transfer_fish integer := 0;
    v_new_balance integer := 0;
    v_item_rec record;
    v_item_stackable boolean;
    v_item_max_owned integer;
    v_first uuid;
    v_second uuid;
begin
    perform public.assert_service_role();
    if p_alias_user_id is null or p_primary_user_id is null or p_alias_user_id = p_primary_user_id then
        raise exception 'INVALID_LINK_INPUT';
    end if;

    v_first := least(p_alias_user_id, p_primary_user_id);
    v_second := greatest(p_alias_user_id, p_primary_user_id);
    perform id from public.user_profiles where id in (v_first, v_second) order by id for update;

    select * into strict v_primary from public.user_profiles where id = p_primary_user_id;
    select * into v_alias from public.user_profiles where id = p_alias_user_id;
    v_has_alias_profile := found;

    insert into public.user_linked_account_aliases (alias_user_id, primary_user_id)
    values (p_alias_user_id, p_primary_user_id)
    on conflict (alias_user_id) do update
    set primary_user_id = excluded.primary_user_id,
        linked_at = now();

    update public.user_linked_account_aliases
    set primary_user_id = p_primary_user_id,
        linked_at = now()
    where primary_user_id = p_alias_user_id
      and alias_user_id <> p_primary_user_id;

    update public.verified_store_purchases
    set user_id = p_primary_user_id
    where user_id = p_alias_user_id;
    get diagnostics v_moved_receipts = row_count;

    if v_has_alias_profile then
        insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish, acquired_at)
        select p_primary_user_id, pack_id, acquired_via, paid_fish, acquired_at
        from public.user_inventory
        where user_id = p_alias_user_id
        on conflict (user_id, pack_id) do nothing;

        for v_item_rec in
            select ui.item_id, ui.quantity
            from public.user_items ui
            where ui.user_id = p_alias_user_id and ui.quantity > 0
        loop
            select stackable, max_owned into v_item_stackable, v_item_max_owned
            from public.shop_items
            where id = v_item_rec.item_id;
            v_item_stackable := coalesce(v_item_stackable, false);

            insert into public.user_items (user_id, item_id, quantity)
            values (p_primary_user_id, v_item_rec.item_id, v_item_rec.quantity)
            on conflict (user_id, item_id) do update
            set quantity = case
                    when v_item_stackable then
                        case
                            when v_item_max_owned is not null
                            then greatest(public.user_items.quantity, least(v_item_max_owned, public.user_items.quantity + excluded.quantity))
                            else public.user_items.quantity + excluded.quantity
                        end
                    else greatest(public.user_items.quantity, excluded.quantity)
                end,
                updated_at = now();
        end loop;

        insert into public.user_gacha_collection (user_id, item_id)
        select p_primary_user_id, item_id from public.user_gacha_collection where user_id = p_alias_user_id
        on conflict do nothing;

        insert into public.user_penguin_level_claims (user_id, level, doubled, fish_granted, idempotency_key, claimed_at)
        select p_primary_user_id, level, doubled, fish_granted, idempotency_key, claimed_at
        from public.user_penguin_level_claims where user_id = p_alias_user_id
        on conflict (user_id, level) do nothing;

        insert into public.announcement_gift_claims (user_id, announcement_id, idempotency_key)
        select p_primary_user_id, announcement_id, idempotency_key
        from public.announcement_gift_claims where user_id = p_alias_user_id
        on conflict (user_id, announcement_id) do nothing;

        insert into public.pro_monthly_claims (user_id, month_key, idempotency_key)
        select p_primary_user_id, month_key, null
        from public.pro_monthly_claims where user_id = p_alias_user_id
        on conflict (user_id, month_key) do nothing;

        insert into public.streak_freezes (user_id, day_key, idempotency_key)
        select p_primary_user_id, day_key, null
        from public.streak_freezes where user_id = p_alias_user_id
        on conflict (user_id, day_key) do nothing;

        insert into public.item_purchase_log (idempotency_key, user_id, item_id, quantity, paid_fish, acquired_via)
        select idempotency_key, p_primary_user_id, item_id, quantity, paid_fish, acquired_via
        from public.item_purchase_log where user_id = p_alias_user_id
        on conflict (user_id, idempotency_key) do nothing;

        if exists (
            select 1 from public.fish_ledger
            where user_id = p_alias_user_id and reason_type = 'starter_pack'
        ) and not exists (
            select 1 from public.fish_ledger
            where user_id = p_primary_user_id and reason_type = 'starter_pack'
        ) then
            insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, note)
            values (p_primary_user_id, 0, v_primary.fish_balance, 'starter_pack', 'peelpage.pack.starter', 'starter_pack:' || p_primary_user_id::text, 'starter_pack_migrated')
            on conflict (user_id, idempotency_key) do nothing;
        end if;

        v_rules := public.economy_rules();
        v_welcome := coalesce((v_rules->>'welcome_bonus_fish')::integer, 50);
        select exists (
            select 1 from public.fish_ledger
            where user_id = p_primary_user_id and reason_type not in ('welcome_gift', 'starter_pack')
        ) into v_dst_has_activity;

        if not v_dst_has_activity then
            v_transfer_fish := greatest(0, v_alias.fish_balance - v_primary.fish_balance);
        else
            v_transfer_fish := greatest(0, v_alias.fish_balance - v_welcome);
        end if;

        if v_transfer_fish > 0 then
            v_new_balance := public.apply_fish_delta(
                p_primary_user_id,
                v_transfer_fish,
                'admin_adjust',
                'merge_anon:' || p_alias_user_id::text || ':' || p_primary_user_id::text,
                p_alias_user_id::text,
                'anonymous_account_merge'
            );
        else
            v_new_balance := v_primary.fish_balance;
        end if;

        if (v_primary.penguin_state->>'adoptedAt') is null and (v_alias.penguin_state->>'adoptedAt') is not null then
            update public.user_profiles
            set penguin_state = v_alias.penguin_state
            where id = p_primary_user_id;
        end if;

        update public.user_profiles
        set fish_balance = 0
        where id = p_alias_user_id;
    else
        v_new_balance := v_primary.fish_balance;
    end if;

    select * into v_best from public.verified_store_purchases
    where user_id = p_primary_user_id
      and product_id <> 'peelpage.pack.starter'
      and active
      and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc
    limit 1;

    if v_best.receipt_key is not null then
        if not (
            v_primary.is_pro
            and (v_primary.pro_expires_at is null or v_primary.pro_expires_at > now())
            and v_primary.pro_source = 'admin_grant'
        ) then
            update public.user_profiles
            set is_pro = true,
                pro_expires_at = v_best.expires_at,
                pro_source = case when v_best.expires_at is null then 'lifetime' else 'subscription' end,
                store_receipt_key = v_best.receipt_key
            where id = p_primary_user_id;
        end if;
    end if;

    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (
        'system@account-link',
        p_primary_user_id,
        'link_anonymous_account',
        jsonb_build_object(
            'alias_user_id', p_alias_user_id,
            'moved_receipts', v_moved_receipts,
            'transferred_fish', v_transfer_fish
        )
    );

    return jsonb_build_object(
        'status', 'linked',
        'alias_user_id', p_alias_user_id,
        'primary_user_id', p_primary_user_id,
        'moved_receipts', v_moved_receipts,
        'transferred_fish', v_transfer_fish,
        'fish_balance', v_new_balance
    );
end;
$$;
revoke all on function public.service_link_anonymous_account(uuid, uuid) from public, anon, authenticated;
grant execute on function public.service_link_anonymous_account(uuid, uuid) to service_role;

create or replace function public.service_prepare_account_deletion(
    p_user_id uuid
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_deleted boolean := false;
begin
    perform public.assert_service_role();
    if p_user_id is null then
        raise exception 'INVALID_USER_ID';
    end if;

    delete from public.user_linked_account_aliases
    where alias_user_id = p_user_id or primary_user_id = p_user_id;

    update public.verified_store_purchases
    set active = false,
        user_id = null,
        checked_at = greatest(checked_at, now())
    where user_id = p_user_id;

    update public.admin_audit_logs
    set target_user_id = null
    where target_user_id = p_user_id;

    delete from public.user_profiles
    where id = p_user_id;
    v_deleted := found;

    return jsonb_build_object(
        'status', 'prepared',
        'deleted_profile', v_deleted
    );
end;
$$;
revoke all on function public.service_prepare_account_deletion(uuid) from public, anon, authenticated;
grant execute on function public.service_prepare_account_deletion(uuid) to service_role;

-- ============================================================
-- 5. Unified Starter Pack Refund Clawback & Alias-Aware Store Receipt RPCs (NEW-03, P0-06)
-- ============================================================
create or replace function public.service_reclaim_starter_pack_rewards(
    p_user_id uuid,
    p_receipt_key text
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_profile public.user_profiles%rowtype;
    v_refund_key text := 'starter_pack_refund:' || p_receipt_key;
    v_reclaim_fish integer := 0;
    v_bought_beret_independently boolean := false;
begin
    perform public.assert_service_role();
    if p_user_id is null or p_receipt_key is null then
        return 0;
    end if;

    select * into v_profile
    from public.user_profiles
    where id = p_user_id
    for update;
    if not found then
        return 0;
    end if;

    if not exists (
        select 1 from public.fish_ledger
        where user_id = p_user_id
          and reason_type = 'starter_pack'
    ) then
        return 0;
    end if;

    if exists (
        select 1 from public.fish_ledger
        where user_id = p_user_id
          and idempotency_key = v_refund_key
    ) then
        return 0;
    end if;

    v_reclaim_fish := least(150, greatest(0, v_profile.fish_balance));
    if v_reclaim_fish > 0 then
        perform public.apply_fish_delta(
            p_user_id,
            -v_reclaim_fish,
            'admin_adjust',
            v_refund_key,
            'peelpage.pack.starter',
            'starter_pack_refund'
        );
    else
        insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, note)
        values (p_user_id, 0, v_profile.fish_balance, 'admin_adjust', 'peelpage.pack.starter', v_refund_key, 'starter_pack_refund')
        on conflict (user_id, idempotency_key) do nothing;
    end if;

    select exists (
        select 1 from public.item_purchase_log
        where user_id = p_user_id
          and item_id = 'outfit_head_beret'
    ) into v_bought_beret_independently;

    if not v_bought_beret_independently then
        delete from public.user_items
        where user_id = p_user_id
          and item_id = 'outfit_head_beret';
    end if;

    update public.user_items
    set quantity = greatest(0, quantity - 1),
        updated_at = now()
    where user_id = p_user_id
      and item_id = 'item_gacha_voucher'
      and quantity > 0;

    insert into public.admin_audit_logs (admin_email, target_user_id, action_type, payload)
    values (
        'system@store-rtdn',
        p_user_id,
        'starter_pack_refund',
        jsonb_build_object(
            'receipt_key', p_receipt_key,
            'reclaimed_fish', v_reclaim_fish,
            'unrecovered_fish', 150 - v_reclaim_fish,
            'preserved_purchased_beret', v_bought_beret_independently
        )
    );

    return v_reclaim_fish;
end;
$$;
revoke all on function public.service_reclaim_starter_pack_rewards(uuid, text) from public, anon, authenticated;
grant execute on function public.service_reclaim_starter_pack_rewards(uuid, text) to service_role;

create or replace function public.service_record_store_purchase(
    p_user_id uuid, p_receipt_key text, p_product_id text, p_active boolean,
    p_expires_at timestamptz, p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_owner_id uuid;
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
    lifetime boolean := p_product_id = 'peelpage.pro.lifetime';
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_product_id is null or p_product_id not in
        ('peelpage.pro.weekly','peelpage.pro.monthly','peelpage.pro.annual','peelpage.pro.annual.winback','peelpage.pro.yearly','peelpage.pro.lifetime')
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute'
       or p_active is null or (p_active and not lifetime and (p_expires_at is null or p_expires_at <= now()))
       or (lifetime and p_expires_at is not null) then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    v_owner_id := public.service_resolve_canonical_user(p_user_id);
    select * into strict profile from public.user_profiles where id = v_owner_id for update;

    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, v_owner_id, p_product_id, p_expires_at, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        user_id = case
            when previous.user_id is null and excluded.active then excluded.user_id
            when public.service_resolve_canonical_user(previous.user_id) = excluded.user_id then excluded.user_id
            else previous.user_id
        end,
        expires_at = excluded.expires_at,
        active = excluded.active,
        checked_at = excluded.checked_at
    where (
        previous.user_id = excluded.user_id
        or public.service_resolve_canonical_user(previous.user_id) = excluded.user_id
        or (previous.user_id is null and excluded.active)
    )
      and previous.product_id = excluded.product_id
      and previous.checked_at < excluded.checked_at;

    if not found then
        if exists (select 1 from public.verified_store_purchases
                   where receipt_key = p_receipt_key
                     and ((user_id is not null
                           and user_id <> v_owner_id
                           and public.service_resolve_canonical_user(user_id) <> v_owner_id)
                          or (user_id is null and not p_active)
                          or product_id <> p_product_id)) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object('status','stale');
    end if;

    select * into best from public.verified_store_purchases
    where user_id = v_owner_id
      and product_id <> 'peelpage.pack.starter'
      and active
      and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status','protected');
    end if;
    if best.receipt_key is not null then
        update public.user_profiles set is_pro = true, pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = v_owner_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles set is_pro = false, pro_expires_at = null, pro_source = 'none',
            store_receipt_key = null where id = v_owner_id;
    end if;
    return jsonb_build_object('status','synced');
end;
$$;
revoke all on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) from public, anon, authenticated;
grant execute on function public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz) to service_role;

create or replace function public.service_record_starter_pack_purchase(
    p_user_id uuid,
    p_receipt_key text,
    p_active boolean,
    p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_owner_id uuid;
    profile public.user_profiles%rowtype;
    v_idem_key text;
    v_already_granted boolean := false;
    v_new_balance integer;
    v_reclaimed integer := 0;
begin
    perform public.assert_service_role();
    if p_user_id is null
       or p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_active is null
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    v_owner_id := public.service_resolve_canonical_user(p_user_id);
    v_idem_key := 'starter_pack:' || v_owner_id::text;
    select * into strict profile from public.user_profiles where id = v_owner_id for update;

    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, v_owner_id, 'peelpage.pack.starter', null, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        user_id = case
            when previous.user_id is null and excluded.active then excluded.user_id
            when public.service_resolve_canonical_user(previous.user_id) = excluded.user_id then excluded.user_id
            else previous.user_id
        end,
        active = excluded.active,
        checked_at = excluded.checked_at
    where (
        previous.user_id = excluded.user_id
        or public.service_resolve_canonical_user(previous.user_id) = excluded.user_id
        or (previous.user_id is null and excluded.active)
    )
      and previous.product_id = 'peelpage.pack.starter'
      and previous.checked_at < excluded.checked_at;

    if not found then
        if exists (
            select 1 from public.verified_store_purchases
            where receipt_key = p_receipt_key
              and ((user_id is not null
                    and user_id <> v_owner_id
                    and public.service_resolve_canonical_user(user_id) <> v_owner_id)
                   or (user_id is null and not p_active)
                   or product_id <> 'peelpage.pack.starter')
        ) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object(
            'status', 'stale',
            'granted', false,
            'fish_balance', profile.fish_balance,
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    if not p_active then
        v_reclaimed := public.service_reclaim_starter_pack_rewards(v_owner_id, p_receipt_key);
        select fish_balance into v_new_balance from public.user_profiles where id = v_owner_id;
        return jsonb_build_object(
            'status', 'deactivated',
            'granted', false,
            'reclaimed_fish', v_reclaimed,
            'fish_balance', coalesce(v_new_balance, profile.fish_balance),
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    select exists(
        select 1 from public.fish_ledger
        where user_id = v_owner_id and reason_type = 'starter_pack'
    ) into v_already_granted;

    if v_already_granted then
        return jsonb_build_object(
            'status', 'already_granted',
            'granted', false,
            'fish_balance', profile.fish_balance,
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    v_new_balance := public.apply_fish_delta(
        v_owner_id,
        150,
        'starter_pack',
        v_idem_key,
        'peelpage.pack.starter',
        'starter_pack'
    );

    insert into public.user_items (user_id, item_id, quantity)
    values (v_owner_id, 'outfit_head_beret', 1)
    on conflict (user_id, item_id) do nothing;

    insert into public.user_items (user_id, item_id, quantity)
    values (v_owner_id, 'item_gacha_voucher', 1)
    on conflict (user_id, item_id) do update
    set quantity = public.user_items.quantity + 1,
        updated_at = now();

    return jsonb_build_object(
        'status', 'synced',
        'granted', true,
        'fish_balance', v_new_balance,
        'product_id', 'peelpage.pack.starter'
    );
end;
$$;
revoke all on function public.service_record_starter_pack_purchase(uuid,text,boolean,timestamptz) from public, anon, authenticated;
grant execute on function public.service_record_starter_pack_purchase(uuid,text,boolean,timestamptz) to service_role;

create or replace function public.service_deactivate_store_receipt(
    p_receipt_key text,
    p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    target public.verified_store_purchases%rowtype;
    profile public.user_profiles%rowtype;
    best public.verified_store_purchases%rowtype;
    v_reclaim_fish integer := 0;
begin
    perform public.assert_service_role();
    if p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    select * into target from public.verified_store_purchases
    where receipt_key = p_receipt_key
    for update;

    if not found then
        return jsonb_build_object('status', 'not_found');
    end if;

    if target.checked_at >= p_checked_at then
        return jsonb_build_object('status', 'stale');
    end if;

    update public.verified_store_purchases
    set active = false,
        checked_at = p_checked_at
    where receipt_key = p_receipt_key;

    if target.user_id is null then
        return jsonb_build_object('status', 'deactivated');
    end if;

    if target.product_id = 'peelpage.pack.starter' then
        v_reclaim_fish := public.service_reclaim_starter_pack_rewards(target.user_id, target.receipt_key);
        return jsonb_build_object('status', 'deactivated', 'reclaimed_fish', v_reclaim_fish);
    end if;

    select * into strict profile from public.user_profiles
    where id = target.user_id
    for update;

    select * into best from public.verified_store_purchases
    where user_id = target.user_id
      and product_id <> 'peelpage.pack.starter'
      and active
      and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, checked_at desc
    limit 1;

    if profile.is_pro and (profile.pro_expires_at is null or profile.pro_expires_at > now())
       and (profile.pro_source = 'admin_grant' or
            (profile.store_receipt_key is null and (profile.pro_expires_at is null
             or best.receipt_key is null or profile.pro_expires_at >= best.expires_at))) then
        return jsonb_build_object('status', 'protected');
    end if;

    if best.receipt_key is not null then
        update public.user_profiles
        set is_pro = true,
            pro_expires_at = best.expires_at,
            pro_source = case when best.expires_at is null then 'lifetime' else 'subscription' end,
            store_receipt_key = best.receipt_key
        where id = target.user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles
        set is_pro = false,
            pro_expires_at = null,
            pro_source = 'none',
            store_receipt_key = null
        where id = target.user_id;
    end if;

    return jsonb_build_object('status', 'deactivated');
end;
$$;
revoke all on function public.service_deactivate_store_receipt(text, timestamptz) from public, anon, authenticated;
grant execute on function public.service_deactivate_store_receipt(text, timestamptz) to service_role;

-- ============================================================
-- 6. RTDN Non-Swallowing Dedup & Apple ASSN V2 Dedup + Owner Lookup (NEW-02, P0-02)
-- ============================================================
create or replace function public.service_check_rtdn_event(
    p_message_id text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
    perform public.assert_service_role();
    if p_message_id is null or length(trim(p_message_id)) = 0 then
        raise exception 'INVALID_RTDN_EVENT';
    end if;
    if exists (
        select 1 from public.google_play_rtdn_events
        where message_id = trim(p_message_id)
    ) then
        return jsonb_build_object('status', 'duplicate');
    end if;
    return jsonb_build_object('status', 'new');
end;
$$;
revoke all on function public.service_check_rtdn_event(text) from public, anon, authenticated;
grant execute on function public.service_check_rtdn_event(text) to service_role;

create table if not exists public.apple_notification_events (
    notification_uuid text primary key,
    notification_type text not null,
    subtype text,
    receipt_key text,
    product_id text,
    environment text,
    status text not null,
    processed_at timestamptz not null default now()
);
create index if not exists idx_apple_notification_events_receipt
    on public.apple_notification_events(receipt_key);
alter table public.apple_notification_events enable row level security;
revoke all on public.apple_notification_events from public, anon, authenticated;

create or replace function public.service_check_apple_notification(
    p_notification_uuid text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
    perform public.assert_service_role();
    if p_notification_uuid is null or length(trim(p_notification_uuid)) = 0 then
        return jsonb_build_object('status', 'new');
    end if;
    if exists (
        select 1 from public.apple_notification_events
        where notification_uuid = trim(p_notification_uuid)
    ) then
        return jsonb_build_object('status', 'duplicate');
    end if;
    return jsonb_build_object('status', 'new');
end;
$$;
revoke all on function public.service_check_apple_notification(text) from public, anon, authenticated;
grant execute on function public.service_check_apple_notification(text) to service_role;

create or replace function public.service_record_apple_notification(
    p_notification_uuid text,
    p_notification_type text,
    p_subtype text,
    p_receipt_key text,
    p_product_id text,
    p_environment text,
    p_status text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
    perform public.assert_service_role();
    if p_notification_uuid is null or length(trim(p_notification_uuid)) = 0 then
        return jsonb_build_object('status', 'skipped');
    end if;
    insert into public.apple_notification_events (
        notification_uuid, notification_type, subtype, receipt_key, product_id, environment, status
    ) values (
        trim(p_notification_uuid),
        coalesce(nullif(trim(p_notification_type), ''), 'UNKNOWN'),
        nullif(trim(coalesce(p_subtype, '')), ''),
        nullif(trim(coalesce(p_receipt_key, '')), ''),
        nullif(trim(coalesce(p_product_id, '')), ''),
        nullif(trim(coalesce(p_environment, '')), ''),
        coalesce(nullif(trim(p_status), ''), 'processed')
    )
    on conflict (notification_uuid) do nothing;
    if not found then
        return jsonb_build_object('status', 'duplicate');
    end if;
    return jsonb_build_object('status', 'recorded');
end;
$$;
revoke all on function public.service_record_apple_notification(text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.service_record_apple_notification(text, text, text, text, text, text, text) to service_role;

create or replace function public.service_lookup_store_receipt_owner(
    p_receipt_key text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_user_id uuid;
begin
    perform public.assert_service_role();
    if p_receipt_key is null or trim(p_receipt_key) = '' then
        return jsonb_build_object('user_id', null);
    end if;
    select user_id into v_user_id
    from public.verified_store_purchases
    where receipt_key = trim(p_receipt_key);
    if v_user_id is not null then
        v_user_id := public.service_resolve_canonical_user(v_user_id);
    end if;
    return jsonb_build_object('user_id', v_user_id);
end;
$$;
revoke all on function public.service_lookup_store_receipt_owner(text) from public, anon, authenticated;
grant execute on function public.service_lookup_store_receipt_owner(text) to service_role;

-- ============================================================
-- 7. Moderation Columns (user_reports), Ad Reporting (ad_reports), & Apple Token Revoke Storage
-- ============================================================
alter table public.user_reports
    add column if not exists status text not null default 'open',
    add column if not exists handled_by text,
    add column if not exists handled_at timestamptz,
    add column if not exists resolution_note text;

do $$
begin
    if not exists (
        select 1 from pg_constraint
        where conrelid = 'public.user_reports'::regclass
          and conname = 'user_reports_status_check'
    ) then
        alter table public.user_reports
            add constraint user_reports_status_check
            check (status in ('open', 'resolved', 'dismissed'));
    end if;
end $$;

create index if not exists idx_user_reports_status
    on public.user_reports(status, created_at desc);

create table if not exists public.ad_reports (
    id uuid primary key default gen_random_uuid(),
    reporter_id uuid references public.user_profiles(id) on delete set null,
    platform text not null check (platform in ('ios', 'android')),
    network_name text,
    placement_id text,
    ad_format text,
    reason text not null default 'inappropriate_ad',
    details text,
    app_version text,
    status text not null default 'open' check (status in ('open', 'resolved', 'dismissed')),
    handled_by text,
    handled_at timestamptz,
    resolution_note text,
    created_at timestamptz not null default now()
);
create index if not exists idx_ad_reports_status
    on public.ad_reports(status, created_at desc);
create index if not exists idx_ad_reports_reporter
    on public.ad_reports(reporter_id, created_at desc);
alter table public.ad_reports enable row level security;
revoke all on public.ad_reports from public, anon, authenticated;

create or replace function public.report_inappropriate_ad(
    p_platform text,
    p_network_name text default null,
    p_placement_id text default null,
    p_ad_format text default null,
    p_reason text default 'inappropriate_ad',
    p_details text default null,
    p_app_version text default null
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_me uuid := auth.uid();
    v_platform text := lower(btrim(coalesce(p_platform, ''), E' \t\n\r\f\v'));
    v_reason text := left(coalesce(nullif(btrim(coalesce(p_reason, ''), E' \t\n\r\f\v'), ''), 'inappropriate_ad'), 64);
    v_recent_count integer := 0;
    v_report_id uuid;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if v_platform not in ('ios', 'android') then
        raise exception 'INVALID_PLATFORM';
    end if;

    select count(*)::integer into v_recent_count
    from public.ad_reports
    where reporter_id = v_me
      and created_at >= now() - interval '24 hours';

    if v_recent_count >= 10 then
        raise exception 'RATE_LIMITED';
    end if;

    insert into public.ad_reports (
        reporter_id, platform, network_name, placement_id, ad_format, reason, details, app_version
    ) values (
        v_me,
        v_platform,
        left(nullif(btrim(coalesce(p_network_name, '')), ''), 64),
        left(nullif(btrim(coalesce(p_placement_id, '')), ''), 64),
        left(nullif(btrim(coalesce(p_ad_format, '')), ''), 32),
        v_reason,
        left(nullif(btrim(coalesce(p_details, '')), ''), 500),
        left(nullif(btrim(coalesce(p_app_version, '')), ''), 32)
    )
    returning id into v_report_id;

    return jsonb_build_object('status', 'reported', 'report_id', v_report_id);
end;
$$;
revoke all on function public.report_inappropriate_ad(text, text, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.report_inappropriate_ad(text, text, text, text, text, text, text) to authenticated;

create table if not exists public.apple_auth_tokens (
    user_id uuid primary key references public.user_profiles(id) on delete cascade,
    refresh_token text not null,
    updated_at timestamptz not null default now()
);
alter table public.apple_auth_tokens enable row level security;
revoke all on public.apple_auth_tokens from public, anon, authenticated;

create or replace function public.service_store_apple_refresh_token(
    p_user_id uuid,
    p_refresh_token text
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
    perform public.assert_service_role();
    if p_user_id is null or p_refresh_token is null or length(trim(p_refresh_token)) < 8 then
        raise exception 'INVALID_APPLE_TOKEN';
    end if;
    insert into public.apple_auth_tokens (user_id, refresh_token, updated_at)
    values (p_user_id, trim(p_refresh_token), now())
    on conflict (user_id) do update
        set refresh_token = excluded.refresh_token,
            updated_at = now();
    return jsonb_build_object('status', 'stored');
end;
$$;
revoke all on function public.service_store_apple_refresh_token(uuid, text) from public, anon, authenticated;
grant execute on function public.service_store_apple_refresh_token(uuid, text) to service_role;

create or replace function public.service_consume_apple_refresh_token(
    p_user_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_token text;
begin
    perform public.assert_service_role();
    if p_user_id is null then
        return jsonb_build_object('refresh_token', null);
    end if;
    delete from public.apple_auth_tokens
    where user_id = p_user_id
    returning refresh_token into v_token;
    return jsonb_build_object('refresh_token', v_token);
end;
$$;
revoke all on function public.service_consume_apple_refresh_token(uuid) from public, anon, authenticated;
grant execute on function public.service_consume_apple_refresh_token(uuid) to service_role;

-- ============================================================
-- SEED: supabase/seed.sql
-- ============================================================
-- Catalog seed. Source of truth: shared/seed/seed-catalog.json
begin;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000001'::uuid, 'mood_basics', 'mood_set', '{"en": "Daily Moods", "ja": "きょうの気分", "ko": "오늘의 기분", "de": "Tageslaune", "fr": "Humeurs du jour", "es": "Ánimos del día", "zh": "今日心情"}'::jsonb, '{"en": "Everyday penguins and peelable paper stickers for your page.", "ja": "気分ジャーとページを彩る、毎日のペンギンとシール。", "ko": "기분 항아리와 일기장을 꾸미는 데일리 펭귄 스티커.", "de": "Alltags-Pinguine und Papiersticker fürs Stimmungsglas.", "fr": "Pingouins du quotidien et autocollants pour vos pages.", "es": "Pingüinos de diario y pegatinas de papel para tu página.", "zh": "投进心情罐、装饰手账页的日常小企鹅与卷边贴纸。"}'::jsonb, 'free', 0, 0, false, 'published', 10) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000001'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_calm', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000002'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_happy', true, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000003'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_sleepy', true, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000004'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_writing', true, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000005'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_fish', true, 4) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000006'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_rainy', true, 5) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000017'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_deco_gold_star', false, 6) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000018'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_deco_coral_heart', false, 7) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000002'::uuid, 'cozy_winter', 'sticker_pack', '{"en": "Cozy Winter", "ja": "こたつ冬", "ko": "포근한 겨울", "de": "Warmer Winter", "fr": "Hiver douillet", "es": "Invierno cálido", "zh": "暖冬物语"}'::jsonb, '{"en": "Knitted mittens, marshmallow cocoa, snowflakes, and warm scarves.", "ja": "ミトンとマシュマロココア、雪の結晶とマフラー。", "ko": "손뜨개 벙어리장갑, 마시멜로 코코아, 눈꽃과 목도리.", "de": "Fäustlinge, Kakao, Schneeflocken und warme Schals.", "fr": "Moufles tricotées, cacao, flocons et écharpes douces.", "es": "Manoplas, cacao, copos de nieve y bufandas cálidas.", "zh": "毛线连指手套、棉花糖热可可、冰晶雪花与暖围巾企鹅。"}'::jsonb, 'hot', 300, 150, false, 'published', 20) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000007'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cozy', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000008'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cocoa', true, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000009'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_shy', true, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000010'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_star', true, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000019'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_cocoa_mug', false, 4) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000020'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_mittens', false, 5) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000021'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_winter_snowflake', false, 6) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000003'::uuid, 'daily_life', 'sticker_pack', '{"en": "Daily Life", "ja": "日常カフェ", "ko": "일상 카페", "de": "Alltag & Café", "fr": "Quotidien", "es": "Día a día", "zh": "日常咖啡馆"}'::jsonb, '{"en": "Latte art, flaky croissants, pocket notebooks, and reading glasses.", "ja": "ラテアートとクロワッサン、革の手帳と丸メガネ。", "ko": "라떼 아트, 크루아상, 가죽 수첩과 안경.", "de": "Latte Art, Croissant, Notizbuch und Lesebrille.", "fr": "Latte art, croissant doré, carnet cuir et lunettes.", "es": "Café latte, croissant, libreta de cuero y gafas.", "zh": "拉花拿铁、酥脆牛角包、皮质随身本与复古圆框眼镜。"}'::jsonb, 'new', 300, 150, false, 'published', 30) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000011'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_coffee', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000012'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_cheer', true, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000022'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_latte', false, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000023'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_croissant', false, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000024'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_notebook', false, 4) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000025'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_life_glasses', false, 5) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000026'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_deco_compass', false, 6) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000004'::uuid, 'pro_scarf_club', 'sticker_pack', '{"en": "Scarf Club", "ja": "マフラー部", "ko": "목도리 클럽", "de": "Schalclub", "fr": "Club de l''écharpe", "es": "Club de la bufanda", "zh": "金围巾俱乐部"}'::jsonb, '{"en": "Members-only penguin in a butter-gold knitted scarf.", "ja": "会員だけの、金の編み込みマフラーペンギン。", "ko": "회원만 받는 버터골드 목도리 아기 펭귄.", "de": "Ein Pinguin mit Goldschal, nur für Mitglieder.", "fr": "Un pingouin à l''écharpe dorée, réservé aux membres.", "es": "Un pingüino con bufanda dorada, solo para miembros.", "zh": "会员专属的奶油金星章针织围巾小企鹅。"}'::jsonb, 'pro_gift', 0, 0, true, 'published', 40) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000013'::uuid, 'a1000000-0000-4000-8000-000000000004'::uuid, 'stk_pro_scarf', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000005'::uuid, 'sage_washi', 'washi_tape', '{"en": "Sage Tape", "ja": "セージのテープ", "ko": "세이지 테이프", "de": "Salbeiband", "fr": "Ruban sauge", "es": "Cinta salvia", "zh": "鼠尾草和纸胶带"}'::jsonb, '{"en": "Hand-torn plaid sage and lavender washi strips for photos.", "ja": "写真を留める、手ちぎりの格子柄マスキングテープ。", "ko": "사진과 메모를 붙이는 체크무늬 마스킹 테이프.", "de": "Handgerissene Washistreifen für Fotos und Notizen.", "fr": "Rubans washi quadrillés pour vos photos.", "es": "Tiras de cinta washi para tus fotos.", "zh": "手撕格纹鼠尾草绿与薰衣草紫和纸胶带。"}'::jsonb, null, 120, 60, false, 'published', 50) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000014'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_sage_grid', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000015'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_lavender', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000006'::uuid, 'cream_frames', 'polaroid_frame', '{"en": "Cream Frames", "ja": "クリームのフレーム", "ko": "크림 프레임", "de": "Rahmrahmen", "fr": "Cadres crème", "es": "Marcos crema", "zh": "奶油拍立得相框"}'::jsonb, '{"en": "Taped cream polaroid frames for treasured snapshots.", "ja": "大切な写真をページに留める、テープ付きフレーム。", "ko": "소중한 사진을 페이지에 붙이는 테이프 폴라로이드 프레임.", "de": "Abgeklebte Polaroid-Rahmen für Fotos auf der Seite.", "fr": "Cadres polaroid scotchés pour vos souvenirs.", "es": "Marcos polaroid con cinta para tus recuerdos.", "zh": "把珍藏照片贴在手账页上的奶油胶带拍立得相框。"}'::jsonb, null, 50, 25, false, 'published', 60) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000016'::uuid, 'a1000000-0000-4000-8000-000000000006'::uuid, 'frame_cream_tape', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
commit;

-- Keep seeded Pro prices aligned with the 25% member discount.
update public.sticker_packs
set pro_price_fish = greatest(1, round(regular_price_fish * 0.75)::int)
where regular_price_fish > 0 and pro_price_fish > 0 and not is_pro_exclusive;
update public.shop_items
set pro_price_fish = greatest(1, round(regular_price_fish * 0.75)::int)
where regular_price_fish > 0 and pro_price_fish > 0 and not is_pro_exclusive;

-- Explicit catalog assignments keep local contract parsers and SQL clients aligned.
update public.sticker_packs set pro_price_fish = 0 where slug = 'mood_basics';
update public.sticker_packs set pro_price_fish = 0 where slug = 'polar_bakery';
update public.sticker_packs set pro_price_fish = 225 where slug = 'cozy_winter';
update public.sticker_packs set pro_price_fish = 225 where slug = 'daily_life';
update public.sticker_packs set pro_price_fish = 180 where slug = 'starry_camp';
update public.sticker_packs set pro_price_fish = 195 where slug = 'pressed_botanicals';
update public.sticker_packs set pro_price_fish = 165 where slug = 'rainy_window';
update public.sticker_packs set pro_price_fish = 210 where slug = 'glacier_post';
update public.sticker_packs set pro_price_fish = 0 where slug = 'pro_scarf_club';
update public.sticker_packs set pro_price_fish = 195 where slug = 'ocean_friends';
update public.sticker_packs set pro_price_fish = 0 where slug = 'cozy_craft_desk';
update public.sticker_packs set pro_price_fish = 90 where slug = 'sage_washi';
update public.sticker_packs set pro_price_fish = 120 where slug = 'floral_washi_tapes';
update public.sticker_packs set pro_price_fish = 38 where slug = 'cream_frames';
update public.sticker_packs set pro_price_fish = 135 where slug = 'vintage_photo_frames';
update public.shop_items set pro_price_fish = 8 where id = 'food_dried_fish';
update public.shop_items set pro_price_fish = 15 where id = 'food_cocoa';
update public.shop_items set pro_price_fish = 23 where id = 'food_berry_tart';
update public.shop_items set pro_price_fish = 30 where id = 'food_salmon';
update public.shop_items set pro_price_fish = 19 where id = 'food_shrimp_tempura';
update public.shop_items set pro_price_fish = 17 where id = 'food_matcha_latte';
update public.shop_items set pro_price_fish = 24 where id = 'food_honey_pancake';
update public.shop_items set pro_price_fish = 14 where id = 'food_onigiri_salmon';
update public.shop_items set pro_price_fish = 26 where id = 'food_strawberry_cake';
update public.shop_items set pro_price_fish = 29 where id = 'food_clam_chowder';
update public.shop_items set pro_price_fish = 12 where id = 'food_taiyaki';
update public.shop_items set pro_price_fish = 15 where id = 'food_caramel_pudding';
update public.shop_items set pro_price_fish = 21 where id = 'food_sardine_toast';
update public.shop_items set pro_price_fish = 38 where id = 'outfit_head_bow';
update public.shop_items set pro_price_fish = 105 where id = 'outfit_head_beanie';
update public.shop_items set pro_price_fish = 98 where id = 'outfit_head_beret';
update public.shop_items set pro_price_fish = 90 where id = 'outfit_head_earmuffs';
update public.shop_items set pro_price_fish = 113 where id = 'outfit_head_flower_crown';
update public.shop_items set pro_price_fish = 0 where id = 'outfit_neck_sage';
update public.shop_items set pro_price_fish = 68 where id = 'outfit_neck_scarf';
update public.shop_items set pro_price_fish = 90 where id = 'outfit_neck_bell';
update public.shop_items set pro_price_fish = 71 where id = 'outfit_neck_bowtie';
update public.shop_items set pro_price_fish = 120 where id = 'outfit_neck_camera';
update public.shop_items set pro_price_fish = 135 where id = 'outfit_body_sweater';
update public.shop_items set pro_price_fish = 165 where id = 'outfit_body_raincoat';
update public.shop_items set pro_price_fish = 150 where id = 'outfit_body_cardigan';
update public.shop_items set pro_price_fish = 158 where id = 'outfit_body_overalls';
update public.shop_items set pro_price_fish = 83 where id = 'outfit_hand_pencil';
update public.shop_items set pro_price_fish = 120 where id = 'outfit_hand_lantern';
update public.shop_items set pro_price_fish = 94 where id = 'outfit_hand_teacup';
update public.shop_items set pro_price_fish = 150 where id = 'outfit_aura_star';
update public.shop_items set pro_price_fish = 180 where id = 'outfit_aura_snow';
update public.shop_items set pro_price_fish = 173 where id = 'outfit_aura_petals';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_seal';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_ice_tea';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_snow_globe';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_polaroid_aurora';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_knit_hat';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_star_lantern';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_crown_penguin';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_crystal_igloo';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_igloo_teapot';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_muffin';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_wooden_sled';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_message_bottle';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_sailor_collar';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_music_carousel';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_celestial_orrery';
update public.shop_items set pro_price_fish = 0 where id = 'gacha_aurora_wings';
update public.shop_items set pro_price_fish = 38 where id = 'item_streak_freeze';
update public.shop_items set pro_price_fish = 19 where id = 'item_adventure_compass';
update public.shop_items set pro_price_fish = 41 where id = 'item_energy_bento';
update public.shop_items set pro_price_fish = 36 where id = 'item_gacha_voucher';
update public.shop_items set pro_price_fish = 49 where id = 'item_affection_musicbox';
update public.shop_items set pro_price_fish = 45 where id = 'gacha_antarctic_box';
update public.shop_items set pro_price_fish = 0 where id = 'pro_monthly_gift_item';
update public.shop_items set pro_price_fish = 135 where id = 'item_aurora_snow_charm';
update public.shop_items set pro_price_fish = 259 where id = 'bundle_artist_pip';
update public.shop_items set pro_price_fish = 285 where id = 'bundle_explorer_pip';
update public.shop_items set pro_price_fish = 64 where id = 'bundle_afternoon_tea';
update public.shop_items set pro_price_fish = 180 where id = 'decor_wallpaper_aurora';
update public.shop_items set pro_price_fish = 135 where id = 'decor_wallpaper_cozy_wood';
update public.shop_items set pro_price_fish = 105 where id = 'decor_floor_ice';
update public.shop_items set pro_price_fish = 120 where id = 'decor_floor_oak';
update public.shop_items set pro_price_fish = 165 where id = 'decor_window_arch';
update public.shop_items set pro_price_fish = 195 where id = 'decor_window_porthole';
update public.shop_items set pro_price_fish = 68 where id = 'decor_rug_cream';
update public.shop_items set pro_price_fish = 150 where id = 'decor_desk_birch';
update public.shop_items set pro_price_fish = 90 where id = 'decor_lamp_warm';
update public.shop_items set pro_price_fish = 60 where id = 'decor_plant_fern';
update public.shop_items set pro_price_fish = 210 where id = 'decor_shelf_jar';
update public.shop_items set pro_price_fish = 165 where id = 'decor_wallpaper_sage';
update public.shop_items set pro_price_fish = 128 where id = 'decor_floor_terracotta';
update public.shop_items set pro_price_fish = 188 where id = 'decor_window_stained';
update public.shop_items set pro_price_fish = 98 where id = 'decor_rug_starry';
update public.shop_items set pro_price_fish = 173 where id = 'decor_desk_walnut';
update public.shop_items set pro_price_fish = 113 where id = 'decor_lamp_lantern';
update public.shop_items set pro_price_fish = 75 where id = 'decor_plant_lavender';
update public.shop_items set pro_price_fish = 158 where id = 'decor_keepsake_gramophone';
update public.shop_items set pro_price_fish = 210 where id = 'decor_shelf_books';
update public.shop_items set pro_price_fish = 585 where id = 'bundle_aurora_cottage';
update public.shop_items set pro_price_fish = 566 where id = 'bundle_woodland_hygge';
update public.shop_items set pro_price_fish = 645 where id = 'bundle_sage_conservatory';
update public.shop_items set pro_price_fish = 285 where id = 'bundle_starlight_nook';
