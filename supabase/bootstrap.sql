-- PeelPage Complete Production Bootstrap (Migrations 0001..0010 + Catalog Seed)
-- Safe to run in Supabase SQL Editor on a fresh or existing project.

-- ============================================================
-- MIGRATION: 0001_init.sql
-- ============================================================
-- PeelPage P0 schema.
-- Diary text never lands here. This database stores shop catalog, fish ledger, and membership.

create extension if not exists pgcrypto;

-- ============================================================
-- 1. Profiles
-- ============================================================
create table public.user_profiles (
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

create index idx_user_profiles_display_code on public.user_profiles(display_code);
create index idx_user_profiles_rc_id on public.user_profiles(revenuecat_app_user_id);

-- ============================================================
-- 2. Sticker packs and items
-- ============================================================
create table public.sticker_packs (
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

create index idx_sticker_packs_active on public.sticker_packs(status, category, sort_order);

create table public.sticker_items (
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

create index idx_sticker_items_pack on public.sticker_items(pack_id, sort_order);

-- ============================================================
-- 3. Inventory, ledger, config, audit
-- ============================================================
create table public.user_inventory (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    pack_id uuid not null references public.sticker_packs(id) on delete restrict,
    acquired_via text not null,
    paid_fish integer not null default 0,
    acquired_at timestamptz not null default now(),
    unique(user_id, pack_id)
);

create index idx_user_inventory_user on public.user_inventory(user_id);

create table public.fish_ledger (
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

create index idx_fish_ledger_user_time on public.fish_ledger(user_id, created_at desc);
create index idx_fish_ledger_user_ref on public.fish_ledger(user_id, reason_type, ref_id);

create table public.app_remote_config (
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
  "pro_fish_multiplier": 1.5
}'::jsonb, 'Fish rewards and the daily journal cap'),
('paywall_config', '{
  "default_trial_days": 7,
  "highlight_plan": "annual",
  "show_lifetime_option": true,
  "annual_display": "$29.99",
  "monthly_display": "$4.99",
  "weekly_display": "$1.99",
  "lifetime_display": "$79.99"
}'::jsonb, 'Paywall display when StoreKit products are unavailable');

create table public.admin_audit_logs (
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

create trigger user_profiles_touch before update on public.user_profiles
for each row execute function public.touch_updated_at();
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
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.5) else 1 end;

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

create policy profile_select_own on public.user_profiles
for select to authenticated using (id = auth.uid());

create policy profile_update_own on public.user_profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

revoke update on public.user_profiles from authenticated;
grant update (locale, app_mode, last_active_at, apple_sub) on public.user_profiles to authenticated;

create policy packs_read_published on public.sticker_packs
for select to authenticated
using (
    status = 'published'
    and (available_from is null or available_from <= now())
    and (available_until is null or available_until >= now())
);

create policy items_read_published on public.sticker_items
for select to authenticated
using (exists (
    select 1 from public.sticker_packs p
    where p.id = pack_id and p.status = 'published'
));

create policy inventory_read_own on public.user_inventory
for select to authenticated using (user_id = auth.uid());

create policy ledger_read_own on public.fish_ledger
for select to authenticated using (user_id = auth.uid());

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
create table public.shop_items (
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

create index idx_shop_items_kind_active on public.shop_items(is_available, kind, sort_order);

create trigger shop_items_touch before update on public.shop_items
for each row execute function public.touch_updated_at();

create table public.user_items (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    item_id text not null references public.shop_items(id) on delete restrict,
    quantity integer not null default 0 check (quantity >= 0),
    updated_at timestamptz not null default now(),
    unique(user_id, item_id)
);

create index idx_user_items_user on public.user_items(user_id);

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

create policy shop_items_read_available on public.shop_items
for select to authenticated using (is_available = true);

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
    v_multiplier := case when v_is_pro then coalesce((v_rules->>'pro_fish_multiplier')::numeric, 1.5) else 1 end;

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

create policy seasonal_events_read_active on public.seasonal_events
for select to authenticated using (is_active = true);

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
    '{"en":"Pull a limited sticker, outfit, or decor. Duplicates refund 15–20 fish.","ja":"限定アイテムをランダムで1つ獲得。重複時は15〜20魚を返還。","ko":"한정 아이템을 랜덤으로 뽑습니다. 중복 시 15~20 물고기 환급.","de":"Ziehe ein limitiertes Item. Duplikate erstatten 15–20 Fische.","fr":"Tire un objet limité. Les doublons remboursent 15–20 poissons.","es":"Consigue un artículo limitado. Duplicados devuelven 15–20 peces.","zh":"随机抽取限定贴纸、装扮或装饰。重复抽取返还 15–20 小鱼干。"}'::jsonb,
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
    '{"en":"Limited-time seasonal charm for your penguin''s shelf.","ja":"期間限定セールの季節チャーム。","ko":"기간 한정 세일 시즌 장식.","de":"Zeitlich begrenzter Saison-Schmuck im Angebot.","fr":"Décoration saisonnière en promotion limitée.","es":"Adorno de temporada en oferta por tiempo limitado.","zh":"限时鱼干特惠的季节小屋挂件。"}'::jsonb,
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
-- SEED: sticker_packs & sticker_items (supabase/seed.sql)
-- ============================================================
-- Catalog seed. Source of truth: shared/seed-catalog.json
begin;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000001'::uuid, 'mood_basics', 'mood_set', '{"en": "Daily Moods", "ja": "きょうの気分", "ko": "오늘의 기분", "de": "Tageslaune", "fr": "Humeurs du jour", "es": "Ánimos del día", "zh": "今日心情"}'::jsonb, '{"en": "Six everyday penguins for the mood jar.", "ja": "気分ジャーに入れる、ふだんのペンギン6枚。", "ko": "기분 항아리에 넣는 일상 펭귄 여섯 장.", "de": "Sechs Alltags-Pinguine fürs Stimmungsglas.", "fr": "Six pingouins du quotidien pour le bocal.", "es": "Seis pingüinos de diario para el frasco.", "zh": "六只日常小企鹅，用来投入心情罐。"}'::jsonb, 'free', 0, 0, false, 'published', 10) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000001'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_calm', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000002'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_happy', true, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000003'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_sleepy', true, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000004'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_writing', true, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000005'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_fish', true, 4) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000006'::uuid, 'a1000000-0000-4000-8000-000000000001'::uuid, 'stk_mood_rainy', true, 5) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000002'::uuid, 'cozy_winter', 'sticker_pack', '{"en": "Cozy Winter", "ja": "こたつ冬", "ko": "포근한 겨울", "de": "Warmer Winter", "fr": "Hiver douillet", "es": "Invierno cálido", "zh": "暖冬"}'::jsonb, '{"en": "Scarves, cocoa, and a quiet blanket.", "ja": "マフラーとココアと、静かな毛布。", "ko": "목도리, 코코아, 조용한 담요.", "de": "Schal, Kakao und eine ruhige Decke.", "fr": "Écharpe, cacao et couverture tranquille.", "es": "Bufanda, cacao y una manta quieta.", "zh": "围巾、可可，和一条安静的毯子。"}'::jsonb, 'hot', 300, 0, false, 'published', 20) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000007'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cozy', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000008'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_cocoa', true, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000009'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_shy', true, 2) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000010'::uuid, 'a1000000-0000-4000-8000-000000000002'::uuid, 'stk_mood_star', true, 3) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000003'::uuid, 'daily_life', 'sticker_pack', '{"en": "Daily Life", "ja": "日常", "ko": "일상", "de": "Alltag", "fr": "Quotidien", "es": "Día a día", "zh": "日常"}'::jsonb, '{"en": "Coffee and a lucky star.", "ja": "コーヒーと、ラッキーな星。", "ko": "커피와 행운의 별.", "de": "Kaffee und ein Glücksstern.", "fr": "Un café et une étoile porte-bonheur.", "es": "Café y una estrella de la suerte.", "zh": "一杯咖啡，和一颗幸运星。"}'::jsonb, 'new', 300, 100, false, 'published', 30) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000011'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_coffee', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000012'::uuid, 'a1000000-0000-4000-8000-000000000003'::uuid, 'stk_mood_cheer', true, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000004'::uuid, 'pro_scarf_club', 'sticker_pack', '{"en": "Scarf Club", "ja": "マフラー部", "ko": "목도리 클럽", "de": "Schalclub", "fr": "Club de l''écharpe", "es": "Club de la bufanda", "zh": "围巾俱乐部"}'::jsonb, '{"en": "A members-only penguin in a gold scarf.", "ja": "会員だけの、金のマフラーペンギン。", "ko": "회원만 받는 금색 목도리 펭귄.", "de": "Ein Pinguin mit Goldschal, nur für Mitglieder.", "fr": "Un pingouin à l''écharpe dorée, réservé aux membres.", "es": "Un pingüino con bufanda dorada, solo para miembros.", "zh": "会员专属的金围巾企鹅。"}'::jsonb, 'pro_gift', 0, 0, true, 'published', 40) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000013'::uuid, 'a1000000-0000-4000-8000-000000000004'::uuid, 'stk_pro_scarf', true, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000005'::uuid, 'sage_washi', 'washi_tape', '{"en": "Sage Tape", "ja": "セージのテープ", "ko": "세이지 테이프", "de": "Salbeiband", "fr": "Ruban sauge", "es": "Cinta salvia", "zh": "鼠尾草胶带"}'::jsonb, '{"en": "Two short strips of washi for the page.", "ja": "ページに貼る短いマスキングテープ。", "ko": "페이지에 붙이는 짧은 마스킹 테이프.", "de": "Zwei kurze Washistreifen für die Seite.", "fr": "Deux courts rubans pour la page.", "es": "Dos tiras cortas para la página.", "zh": "贴在页面上的两段短胶带。"}'::jsonb, null, 80, 0, false, 'published', 50) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000014'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_sage_grid', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000015'::uuid, 'a1000000-0000-4000-8000-000000000005'::uuid, 'tape_lavender', false, 1) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
insert into public.sticker_packs (id, slug, category, title_i18n, description_i18n, badge_tag, regular_price_fish, pro_price_fish, is_pro_exclusive, status, sort_order) values ('a1000000-0000-4000-8000-000000000006'::uuid, 'cream_frames', 'polaroid_frame', '{"en": "Cream Frames", "ja": "クリームのフレーム", "ko": "크림 프레임", "de": "Rahmrahmen", "fr": "Cadres crème", "es": "Marcos crema", "zh": "奶油相框"}'::jsonb, '{"en": "A taped polaroid frame for photos on the page.", "ja": "写真をページに留める、テープ付きフレーム。", "ko": "사진을 페이지에 붙이는 테이프 프레임.", "de": "Ein abgeklebter Rahmen für Fotos auf der Seite.", "fr": "Un cadre scotché pour les photos de la page.", "es": "Un marco con cinta para las fotos de la página.", "zh": "用来把照片固定在页面上的胶带相框。"}'::jsonb, null, 120, 40, false, 'published', 60) on conflict (id) do update set slug = excluded.slug, category = excluded.category, title_i18n = excluded.title_i18n, description_i18n = excluded.description_i18n, badge_tag = excluded.badge_tag, regular_price_fish = excluded.regular_price_fish, pro_price_fish = excluded.pro_price_fish, is_pro_exclusive = excluded.is_pro_exclusive, status = excluded.status, sort_order = excluded.sort_order;
insert into public.sticker_items (id, pack_id, item_key, is_mood_eligible, sort_order) values ('a2000000-0000-4000-8000-000000000016'::uuid, 'a1000000-0000-4000-8000-000000000006'::uuid, 'frame_cream_tape', false, 0) on conflict (item_key) do update set pack_id = excluded.pack_id, is_mood_eligible = excluded.is_mood_eligible, sort_order = excluded.sort_order;
commit;
