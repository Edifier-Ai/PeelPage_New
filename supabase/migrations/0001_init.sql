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
