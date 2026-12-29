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
