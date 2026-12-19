-- PeelPage Migration 0013: Economy Calibration, Security Hardening, Gacha 16-Pool + Pity + Voucher Sync,
-- Seasonal Event Point Accrual, Stackable Bundle Fix & Owned-Item Deduction.
-- 100% idempotent.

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

-- Disable direct client-callable unverified Pro escalation.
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
begin
    raise exception 'DIRECT_PRO_SYNC_DISABLED';
end;
$$;

revoke all on function public.sync_client_pro_status(boolean, boolean, timestamptz, text) from public, anon, authenticated;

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
      "pro_daily_journal_fish_cap": 90,
      "quick_checkin_fish": 10,
      "streak_7_bonus_fish": 100,
      "pro_fish_multiplier": 1.5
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
    v_profile public.user_profiles%rowtype;
    v_rules jsonb;
    v_is_pro boolean;
    v_multiplier numeric;
    v_entry_kind text;
    v_key_prefix text;
    v_total_count integer;
    v_full_count integer;
    v_earned integer;
    v_base integer;
    v_scaled integer;
    v_daily_cap integer;
    v_room integer;
    v_fish integer;
    v_balance integer;
    v_grants jsonb := '[]'::jsonb;
    v_journal_key text;
    v_streak_key text;
    v_computed_streak integer := 0;
    v_cursor date;
    v_steps integer := 0;
    v_event_id text;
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
    v_entry_kind := case when coalesce(p_entry_kind, '') = 'quick_checkin' then 'quick_checkin' else 'full_journal' end;
    v_key_prefix := case when v_entry_kind = 'quick_checkin' then 'checkin' else 'journal' end;
    v_journal_key := v_key_prefix || ':' || p_date_key || ':' || p_entry_id;

    if not exists (select 1 from public.fish_ledger where idempotency_key = v_journal_key) then
        select
            count(*),
            count(*) filter (where idempotency_key like 'journal:%'),
            coalesce(sum(delta), 0)
          into v_total_count, v_full_count, v_earned
        from public.fish_ledger
        where user_id = v_user_id
          and reason_type = 'journal_reward'
          and ref_id = 'day:' || p_date_key;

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
                coalesce((v_rules->>'pro_daily_journal_fish_cap')::int, 90)
            )
            else coalesce((v_rules->>'daily_journal_fish_cap')::int, 60)
        end;
        v_room := greatest(0, v_daily_cap - v_earned);
        v_fish := least(greatest(v_scaled, 0), v_room);
        if v_fish > 0 then
            v_balance := public.apply_fish_delta(
                v_user_id, v_fish, 'journal_reward', v_journal_key, 'day:' || p_date_key, v_entry_kind
            );
            v_grants := v_grants || jsonb_build_array(jsonb_build_object(
                'delta', v_fish, 'reason_type', 'journal_reward', 'idempotency_key', v_journal_key, 'balance', v_balance
            ));
        end if;
    else
        v_grants := v_grants || jsonb_build_array(jsonb_build_object('status', 'replay', 'idempotency_key', v_journal_key));
    end if;

    -- Accrue +20 seasonal event points once per calendar day per active seasonal event.
    for v_event_id in
        select id from public.seasonal_events
        where is_active = true and now() between available_from and available_until
    loop
        insert into public.user_event_daily_points (user_id, event_id, day_key, points_awarded)
        values (v_user_id, v_event_id, p_date_key, 20)
        on conflict (user_id, event_id, day_key) do nothing;

        if found then
            insert into public.user_event_progress (user_id, event_id, points)
            values (v_user_id, v_event_id, 20)
            on conflict (user_id, event_id) do update
                set points = public.user_event_progress.points + 20,
                    updated_at = now();
        end if;
    end loop;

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

revoke all on function public.claim_journal_reward(text, text, integer, text) from public, anon, authenticated;
grant execute on function public.claim_journal_reward(text, text, integer, text) to authenticated;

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
    v_profile public.user_profiles%rowtype;
    v_is_pro_active boolean;
    v_cost integer;
    v_balance integer;
    v_voucher_qty integer := 0;
    v_consecutive_dups integer := 0;
    v_unowned_count integer := 0;
    v_pity_triggered boolean := false;
    v_total_weight integer := 0;
    v_roll integer := 0;
    v_item_id text;
    v_rarity text;
    v_is_dup boolean := false;
    v_refund integer := 0;
    v_child_stackable boolean := false;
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

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key)
       or exists (select 1 from public.item_consumption_log where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    v_is_pro_active := v_profile.is_pro and (v_profile.pro_expires_at is null or v_profile.pro_expires_at > now());

    if coalesce(p_use_voucher, false) then
        select coalesce(quantity, 0) into v_voucher_qty
        from public.user_items
        where user_id = v_user_id and item_id = 'item_gacha_voucher'
        for update;

        if coalesce(v_voucher_qty, 0) < 1 then
            raise exception 'INSUFFICIENT_VOUCHER';
        end if;

        update public.user_items
        set quantity = quantity - 1
        where user_id = v_user_id and item_id = 'item_gacha_voucher';

        insert into public.item_consumption_log (idempotency_key, user_id, item_id, quantity, remaining_quantity, ref_id)
        values (p_idempotency_key, v_user_id, 'item_gacha_voucher', 1, v_voucher_qty - 1, 'gacha_voucher_pull');

        v_cost := 0;
        v_balance := v_profile.fish_balance;
    else
        v_cost := case when v_is_pro_active then 45 else 60 end;
        v_balance := public.apply_fish_delta(
            v_user_id, -v_cost, 'gacha_pull', p_idempotency_key, 'gacha_antarctic_box',
            case when v_is_pro_active then 'fish_pro_discount' else 'gacha' end
        );
    end if;

    insert into public.user_gacha_pity (user_id, consecutive_duplicates)
    values (v_user_id, 0)
    on conflict (user_id) do nothing;

    select consecutive_duplicates into v_consecutive_dups
    from public.user_gacha_pity
    where user_id = v_user_id
    for update;

    -- Full 16-prize pool (total weight 272) matching GachaEngine.defaultPool.
    with pool(item_id, rarity, weight) as (
        values
            ('gacha_aurora_seal', 'common', 30),
            ('gacha_ice_tea', 'common', 30),
            ('gacha_snow_globe', 'common', 30),
            ('gacha_polaroid_aurora', 'rare', 15),
            ('gacha_knit_hat', 'rare', 15),
            ('gacha_star_lantern', 'rare', 15),
            ('gacha_crown_penguin', 'epic', 5),
            ('gacha_crystal_igloo', 'epic', 5),
            ('gacha_igloo_teapot', 'common', 25),
            ('gacha_aurora_muffin', 'common', 25),
            ('gacha_wooden_sled', 'common', 25),
            ('gacha_message_bottle', 'rare', 14),
            ('gacha_sailor_collar', 'rare', 14),
            ('gacha_music_carousel', 'rare', 14),
            ('gacha_celestial_orrery', 'epic', 5),
            ('gacha_aurora_wings', 'epic', 5)
    )
    select count(*) into v_unowned_count
    from pool p
    where not exists (
        select 1 from public.user_gacha_collection c
        where c.user_id = v_user_id and c.item_id = p.item_id
    );

    v_pity_triggered := (v_consecutive_dups >= 9 and v_unowned_count > 0);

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
        where not v_pity_triggered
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
    where w.cum_weight > floor(random() * w.total_weight)::integer
    order by w.cum_weight
    limit 1;

    if exists (
        select 1 from public.user_gacha_collection
        where user_id = v_user_id and item_id = v_item_id
    ) then
        v_is_dup := true;
        v_consecutive_dups := v_consecutive_dups + 1;
        v_refund := case v_rarity
            when 'common' then 15
            when 'rare' then 18
            else 20
        end;
        v_balance := public.apply_fish_delta(
            v_user_id, v_refund, 'gacha_refund', p_idempotency_key || ':refund', v_item_id, 'duplicate'
        );
    else
        v_is_dup := false;
        v_consecutive_dups := 0;
        insert into public.user_gacha_collection (user_id, item_id)
        values (v_user_id, v_item_id)
        on conflict (user_id, item_id) do nothing;

        select coalesce(stackable, false) into v_child_stackable
        from public.shop_items where id = v_item_id;

        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = case
                when v_child_stackable then public.user_items.quantity + 1
                else greatest(1, public.user_items.quantity)
            end;
    end if;

    update public.user_gacha_pity
    set consecutive_duplicates = v_consecutive_dups,
        updated_at = now()
    where user_id = v_user_id;

    return jsonb_build_object(
        'status', 'pulled',
        'item_id', v_item_id,
        'rarity', v_rarity,
        'is_duplicate', v_is_dup,
        'refund_fish', v_refund,
        'fish_balance', v_balance,
        'pity_triggered', v_pity_triggered,
        'consecutive_duplicates', v_consecutive_dups,
        'used_voucher', coalesce(p_use_voucher, false)
    );
end;
$$;

revoke all on function public.pull_gacha(text, boolean) from public, anon, authenticated;
grant execute on function public.pull_gacha(text, boolean) to authenticated;

-- ============================================================
-- 5. P0-6 & P1-5: Fix Stackable Bundle Child Unpacking + Owned-Item Deduction in purchase_item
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
    v_child_stackable boolean;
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
                select stackable into v_child_stackable
                from public.shop_items where id = v_child_id;

                if found then
                    insert into public.user_items (user_id, item_id, quantity)
                    values (v_user_id, v_child_id, case when v_child_stackable then p_quantity else 1 end)
                    on conflict (user_id, item_id) do update
                        set quantity = case
                            when v_child_stackable then public.user_items.quantity + p_quantity
                            else greatest(1, public.user_items.quantity)
                        end;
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
update public.sticker_packs set regular_price_fish = 300, pro_price_fish = 150 where slug = 'cozy_winter';
update public.sticker_packs set regular_price_fish = 300, pro_price_fish = 150 where slug = 'daily_life';
update public.sticker_packs set regular_price_fish = 240, pro_price_fish = 120 where slug = 'starry_camp';
update public.sticker_packs set regular_price_fish = 260, pro_price_fish = 130 where slug = 'pressed_botanicals';
update public.sticker_packs set regular_price_fish = 220, pro_price_fish = 110 where slug = 'rainy_window';
update public.sticker_packs set regular_price_fish = 280, pro_price_fish = 140 where slug = 'glacier_post';
update public.sticker_packs set regular_price_fish = 260, pro_price_fish = 130 where slug = 'ocean_friends';
update public.sticker_packs set regular_price_fish = 120, pro_price_fish = 60  where slug = 'sage_washi';
update public.sticker_packs set regular_price_fish = 160, pro_price_fish = 80  where slug = 'floral_washi_tapes';
update public.sticker_packs set regular_price_fish = 50,  pro_price_fish = 25  where slug = 'cream_frames';
update public.sticker_packs set regular_price_fish = 180, pro_price_fish = 90  where slug = 'vintage_photo_frames';

-- Starter outfit, decor outlier, consumables, gacha & bundles
update public.shop_items set regular_price_fish = 50,  pro_price_fish = 35  where id = 'outfit_head_bow';
update public.shop_items set regular_price_fish = 25,  pro_price_fish = 15  where id = 'item_adventure_compass';
update public.shop_items set is_available = false                           where id = 'item_gacha_voucher';
update public.shop_items set regular_price_fish = 60,  pro_price_fish = 45  where id = 'gacha_antarctic_box';
update public.shop_items set metadata_json = '{"slot":"keepsake","theme_tag":"starlight"}' where id = 'pro_monthly_gift_item';
update public.shop_items set metadata_json = '{"slot":"keepsake","theme_tag":"aurora"}'    where id = 'item_aurora_snow_charm';
update public.shop_items set regular_price_fish = 280, pro_price_fish = 190 where id = 'decor_shelf_jar';
update public.shop_items set regular_price_fish = 780, pro_price_fish = 520 where id = 'bundle_aurora_cottage';
update public.shop_items set regular_price_fish = 755, pro_price_fish = 515 where id = 'bundle_woodland_hygge';
update public.shop_items set regular_price_fish = 380, pro_price_fish = 260 where id = 'bundle_starlight_nook';
update public.shop_items set regular_price_fish = 345, pro_price_fish = 240 where id = 'bundle_artist_pip';
update public.shop_items set regular_price_fish = 380, pro_price_fish = 260 where id = 'bundle_explorer_pip';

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
