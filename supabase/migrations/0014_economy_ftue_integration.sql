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
