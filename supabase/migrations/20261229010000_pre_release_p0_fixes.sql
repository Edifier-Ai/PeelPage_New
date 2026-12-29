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
