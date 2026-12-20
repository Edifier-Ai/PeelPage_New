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
