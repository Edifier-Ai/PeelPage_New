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
