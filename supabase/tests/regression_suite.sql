-- PeelPage 0013 Comprehensive Security, Economy, RLS, Timezone & Analytics Regression Suite.
-- Executes against a freshly migrated (0001..0013 + seed.sql) OR double-bootstrapped database.

\set ON_ERROR_STOP on

-- Helper assertion function in pg_temp (session-scoped, never pollutes public schema)
create or replace function pg_temp.assert_true(p_cond boolean, p_msg text)
returns void
language plpgsql
as $$
begin
    if not coalesce(p_cond, false) then
        raise exception 'ASSERTION FAILED: %', p_msg;
    end if;
end;
$$;

create or replace function pg_temp.set_jwt(p_role text, p_user_id uuid default null)
returns void
language plpgsql
as $$
begin
    perform set_config('request.jwt.claim.role', coalesce(p_role, ''), true);
    perform set_config('request.jwt.claim.sub', coalesce(p_user_id::text, ''), true);
end;
$$;

-- ============================================================
-- Setup test users via auth.users (triggers handle_new_user)
-- ============================================================
insert into auth.users (id, raw_user_meta_data) values
    ('11111111-1111-4111-8111-111111111111'::uuid, '{"locale":"en"}'::jsonb),
    ('22222222-2222-4222-8222-222222222222'::uuid, '{"locale":"zh"}'::jsonb),
    ('33333333-3333-4333-8333-333333333333'::uuid, '{"locale":"ja"}'::jsonb)
on conflict (id) do nothing;

-- ============================================================
-- TEST 0: Schema / Overload / Catalog invariants
-- ============================================================
do $$
declare
    v_pull_gacha_overloads integer;
    v_rc_overloads integer;
    v_quest_count integer;
    v_quest_ids text[];
    v_gift_avail boolean;
    v_bad_tz_funcs integer;
begin
    select count(*) into v_pull_gacha_overloads
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'pull_gacha';
    perform pg_temp.assert_true(v_pull_gacha_overloads = 1, 'pull_gacha must have exactly 1 overload (got ' || v_pull_gacha_overloads || ')');

    select count(*) into v_rc_overloads
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'service_apply_revenuecat';
    perform pg_temp.assert_true(v_rc_overloads = 1, 'service_apply_revenuecat must have exactly 1 overload (got ' || v_rc_overloads || ')');

    select count(*) into v_bad_tz_funcs
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prosrc ilike '%date_trunc(''day'', now() at time zone%';
    perform pg_temp.assert_true(v_bad_tz_funcs = 0, 'zero active public functions may use timezone-naive date_trunc(day, now() at time zone ...)');

    select jsonb_array_length(config_value),
           array(select elem->>'id' from jsonb_array_elements(config_value) elem)
      into v_quest_count, v_quest_ids
    from public.app_remote_config
    where config_key = 'quest_definitions';
    perform pg_temp.assert_true(v_quest_count = 5, 'quest_definitions must contain 5 quests');
    perform pg_temp.assert_true(
        v_quest_ids @> array['write_journal','place_sticker','care_penguin','mood_checkin','extra_journal'],
        'quest_definitions must contain all 5 canonical quest IDs'
    );

    select is_available into v_gift_avail from public.shop_items where id = 'pro_monthly_gift_item';
    perform pg_temp.assert_true(v_gift_avail = false, 'pro_monthly_gift_item must have is_available = false');

    raise notice 'PASS: TEST 0 - Schema, overloads, 0 bad-TZ functions, 5-quest pool, pro_monthly_gift_item invariants';
end $$;

-- ============================================================
-- TEST 1: sync_client_pro_status refuses unverified lifetime / Pro self-elevation
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_res jsonb;
    v_prof public.user_profiles%rowtype;
begin
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- Attempt lifetime self-grant
    v_res := public.sync_client_pro_status(true, true, null, 'peelpage.pro.lifetime');
    perform pg_temp.assert_true(v_res->>'status' = 'server_verification_required', 'lifetime self-grant must return server_verification_required');
    perform pg_temp.assert_true((v_res->>'is_pro')::boolean = false, 'lifetime self-grant must keep is_pro=false');
    perform pg_temp.assert_true(v_res->>'pro_source' = 'none', 'lifetime self-grant must keep pro_source=none');

    -- Attempt arbitrary subscription self-grant
    v_res := public.sync_client_pro_status(true, false, now() + interval '365 days', 'peelpage.pro.annual');
    perform pg_temp.assert_true(v_res->>'status' = 'server_verification_required', 'subscription self-grant must return server_verification_required');
    perform pg_temp.assert_true((v_res->>'is_pro')::boolean = false, 'subscription self-grant must keep is_pro=false');

    reset role;
    select * into v_prof from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_prof.is_pro = false and v_prof.pro_source = 'none' and v_prof.pro_expires_at is null, 'DB must have zero Pro elevation for free user');

    -- Now grant temporary subscription server-side; verify user cannot upgrade to lifetime or extend expiry
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '10 days'
    where id = v_u1;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.sync_client_pro_status(true, true, null, 'peelpage.pro.lifetime');
    perform pg_temp.assert_true(v_res->>'status' = 'server_verification_required', 'sub user cannot self-upgrade to lifetime');
    perform pg_temp.assert_true(v_res->>'pro_source' = 'subscription', 'sub user pro_source must stay subscription');

    v_res := public.sync_client_pro_status(true, false, now() + interval '500 days', 'peelpage.pro.annual');
    perform pg_temp.assert_true(v_res->>'status' = 'server_verification_required', 'sub user cannot self-extend expiry');

    -- Verify existing lifetime remains protected
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'lifetime', pro_expires_at = null
    where id = v_u1;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.sync_client_pro_status(false, false, null, null);
    perform pg_temp.assert_true(v_res->>'status' = 'protected_lifetime', 'existing lifetime must stay protected');
    perform pg_temp.assert_true((v_res->>'is_pro')::boolean = true and v_res->>'pro_source' = 'lifetime', 'lifetime fields preserved');

    -- Item 9a: Indefinite admin_grant (pro_expires_at IS NULL) must NEVER be rewritten to 'lifetime'
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'admin_grant', pro_expires_at = null
    where id = v_u1;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.sync_client_pro_status(false, false, null, null);
    perform pg_temp.assert_true(v_res->>'status' = 'server_authoritative', 'indefinite admin_grant must return server_authoritative, got ' || v_res::text);
    perform pg_temp.assert_true((v_res->>'is_pro')::boolean = true and v_res->>'pro_source' = 'admin_grant', 'indefinite admin_grant must preserve pro_source=admin_grant');
    v_res := public.sync_client_pro_status(true, true, null, 'peelpage.pro.lifetime');
    perform pg_temp.assert_true(v_res->>'status' = 'server_verification_required' and v_res->>'pro_source' = 'admin_grant', 'indefinite admin_grant must refuse client lifetime rewrite');

    reset role;
    select * into v_prof from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_prof.is_pro = true and v_prof.pro_source = 'admin_grant' and v_prof.pro_expires_at is null, 'DB must preserve indefinite admin_grant intact');

    -- Item 9b: Manually revoked lifetime row (is_pro = false, pro_source = 'lifetime') must NEVER self-revive
    update public.user_profiles
    set is_pro = false, pro_source = 'lifetime', pro_expires_at = null
    where id = v_u1;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.sync_client_pro_status(false, false, null, null);
    perform pg_temp.assert_true((v_res->>'is_pro')::boolean = false, 'manually revoked lifetime must stay is_pro=false, got ' || v_res::text);
    v_res := public.sync_client_pro_status(true, true, null, 'peelpage.pro.lifetime');
    perform pg_temp.assert_true(v_res->>'status' = 'server_verification_required' and (v_res->>'is_pro')::boolean = false, 'manually revoked lifetime must not self-revive on client request');

    reset role;
    select * into v_prof from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_prof.is_pro = false, 'DB must keep manually revoked lifetime as is_pro=false');

    -- Reset u1 back to free for subsequent tests
    update public.user_profiles set is_pro = false, pro_source = 'none', pro_expires_at = null where id = v_u1;

    raise notice 'PASS: TEST 1 - sync_client_pro_status privilege escalation, indefinite admin_grant & revoked lifetime guards';
end $$;
commit;

-- ============================================================
-- TEST 2: claim_reward internal reason blocking, ref validation, alias dedup, UTC timezone
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_today_date date := (now() at time zone 'UTC')::date;
    v_today text := to_char((now() at time zone 'UTC')::date, 'YYYY-MM-DD');
    v_day_old text := to_char((now() at time zone 'UTC')::date - 15, 'YYYY-MM-DD');
    v_day_fut text := to_char((now() at time zone 'UTC')::date + 2, 'YYYY-MM-DD');
    v_reason text;
    v_bad_quest text;
    v_err text;
    v_res jsonb;
begin
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- 2a. Internal reward reasons (including uppercase & control-whitespace padded) MUST raise INTERNAL_REWARD_REASON
    foreach v_reason in array array[
        'gacha_refund', 'seasonal_event', 'friend_greeting',
        'GACHA_REFUND', 'SEASONAL_EVENT', E'  gacha_refund\t'
    ] loop
        v_err := '';
        begin
            perform public.claim_reward(v_reason, 'ref1', 'idem_internal_' || md5(v_reason));
        exception when others then
            v_err := sqlerrm;
        end;
        perform pg_temp.assert_true(v_err = 'INTERNAL_REWARD_REASON', 'reason ' || v_reason || ' must raise INTERNAL_REWARD_REASON, got: ' || v_err);
    end loop;

    -- 2b. Unknown reason raises UNKNOWN_REWARD_REASON
    v_err := '';
    begin
        perform public.claim_reward('totally_fake_reason', 'ref1', 'idem_fake_001');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'UNKNOWN_REWARD_REASON', 'unknown reason must raise UNKNOWN_REWARD_REASON, got: ' || v_err);

    -- 2c. Control-whitespace bypasses rejected on idempotency_key and ref_id (Item 6)
    v_err := '';
    begin
        perform public.claim_reward('ad_fish_topup', 'r1', E'\t\t\t\t');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_REWARD_INPUT', 'tab-only idempotency_key must raise BAD_REWARD_INPUT, got: ' || v_err);

    v_err := '';
    begin
        perform public.claim_reward('adventure_return', E'\t', 'idem_adv_tab_only');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_REWARD_INPUT', 'tab-only adventure ref must raise BAD_REWARD_INPUT, got: ' || v_err);

    v_err := '';
    begin
        perform public.claim_reward('adventure_reward', E'adv-1\n', 'idem_adv_newline');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_REWARD_INPUT', 'newline-suffixed adventure ref must raise BAD_REWARD_INPUT, got: ' || v_err);

    -- 2d. adventure_return / adventure_reward requires non-empty ref and deduplicates across aliases
    v_err := '';
    begin
        perform public.claim_reward('adventure_return', '', 'idem_adv_empty');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'BAD_REWARD_INPUT', 'empty adventure ref must fail, got: ' || v_err);

    v_res := public.claim_reward('adventure_return', 'adv_trip_01', 'idem_adv_01');
    perform pg_temp.assert_true((v_res->>'delta')::int = 30, 'first adventure_return grants 30');

    v_res := public.claim_reward('adventure_reward', 'adv_trip_01', 'idem_adv_02');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'adventure_reward alias with same ref must dedup as replay');

    -- Shared 90-fish daily cap across both aliases (30 + 30 + 30 = 90, 4th capped to 0)
    v_res := public.claim_reward('adventure_reward', 'adv_trip_02', 'idem_adv_03');
    perform pg_temp.assert_true((v_res->>'delta')::int = 30, 'second adventure trip grants 30');
    v_res := public.claim_reward('adventure_return', 'adv_trip_03', 'idem_adv_04');
    perform pg_temp.assert_true((v_res->>'delta')::int = 30, 'third adventure trip grants 30');
    v_res := public.claim_reward('adventure_reward', 'adv_trip_04', 'idem_adv_05');
    perform pg_temp.assert_true((v_res->>'delta')::int = 0, 'fourth adventure trip across aliases must hit shared 90-fish daily cap');

    -- 2e. mood_jar validates YYYY-MM (01..12), rejects control chars, and deduplicates
    foreach v_reason in array array['', '2026-00', '2026-13', '2026-1', 'bad', E'2026-01\n', E'\n2026-01'] loop
        v_err := '';
        begin
            perform public.claim_reward('mood_jar', v_reason, 'idem_mj_bad_' || md5(coalesce(v_reason, 'null')));
        exception when others then
            v_err := sqlerrm;
        end;
        perform pg_temp.assert_true(v_err = 'BAD_MONTH', 'invalid mood_jar ref ' || v_reason || ' must raise BAD_MONTH, got: ' || v_err);
    end loop;

    v_res := public.claim_reward('mood_jar', to_char(now() at time zone 'UTC', 'YYYY-MM'), 'idem_mj_ok_1');
    perform pg_temp.assert_true((v_res->>'delta')::int = 50, 'valid mood_jar grants 50');
    v_res := public.claim_reward('mood_jar', to_char(now() at time zone 'UTC', 'YYYY-MM'), 'idem_mj_ok_2');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'duplicate mood_jar month must replay');

    -- Backdated arbitrary mood_jar month must be rejected
    v_err := '';
    begin
        perform public.claim_reward('mood_jar', '1999-01', 'idem_mj_backdated');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'BAD_MONTH', 'backdated mood_jar must raise BAD_MONTH, got: ' || v_err);

    -- 2f. achievement validates active achievement_definitions, server progress, and deduplicates
    v_err := '';
    begin
        perform public.claim_reward('achievement', 'nonexistent_ach', 'idem_ach_bad_1');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'INVALID_ACHIEVEMENT', 'unknown achievement must raise INVALID_ACHIEVEMENT, got: ' || v_err);

    -- Zero-activity user cannot claim first_page before recording a journal entry
    v_err := '';
    begin
        perform public.claim_reward('achievement', 'first_page', 'idem_ach_unmet_1');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'ACHIEVEMENT_NOT_MET', 'zero-activity first_page must raise ACHIEVEMENT_NOT_MET, got: ' || v_err);

    perform public.claim_journal_reward(v_today, 'ach_prereq_entry_1', 1);
    v_res := public.claim_reward('achievement', 'first_page', 'idem_ach_ok_1');
    perform pg_temp.assert_true((v_res->>'delta')::int = 20, 'first_page achievement grants 20');
    v_res := public.claim_reward('achievement', 'first_page', 'idem_ach_ok_2');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'duplicate achievement must replay');

    -- 2g. quest validates strict format, real calendar date, UTC window, and bare<->prefixed dedup (Item 2)
    foreach v_bad_quest in array array[
        v_today || ':bogus_quest',
        v_today || ':write_journal:extra',
        'garbage_prefix:write_journal',
        '2026-02-31:write_journal',
        v_day_old || ':write_journal',
        v_day_fut || ':write_journal',
        E'write_journal\n'
    ] loop
        v_err := '';
        begin
            perform public.claim_reward('quest', v_bad_quest, 'idem_q_bad_' || md5(v_bad_quest));
        exception when others then
            v_err := sqlerrm;
        end;
        perform pg_temp.assert_true(v_err = 'INVALID_QUEST', 'invalid quest ref ' || v_bad_quest || ' must raise INVALID_QUEST, got: ' || v_err);
    end loop;

    -- Prefixed -> Prefixed dedup AND Prefixed -> Bare same-day dedup
    v_res := public.claim_reward('quest', v_today || ':mood_checkin', 'idem_q_ok_1');
    perform pg_temp.assert_true((v_res->>'delta')::int = 10, 'prefixed mood_checkin quest grants 10');
    v_res := public.claim_reward('quest', v_today || ':mood_checkin', 'idem_q_ok_2');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'duplicate prefixed quest ref must replay');
    v_res := public.claim_reward('quest', 'mood_checkin', 'idem_q_ok_3_bare');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'prefixed-then-bare same-day quest must replay');

    -- Bare -> Prefixed same-day dedup (reverse order)
    v_res := public.claim_reward('quest', 'place_sticker', 'idem_q_bare_1');
    perform pg_temp.assert_true((v_res->>'delta')::int = 10, 'bare place_sticker quest grants 10');
    v_res := public.claim_reward('quest', v_today || ':place_sticker', 'idem_q_bare_2_pref');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'bare-then-prefixed same-day quest must replay');

    -- Legacy pre-0013 bare fish_ledger row today UTC must also block prefixed claim
    reset role;
    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, created_at)
    values (v_u1, 15, 200, 'quest', 'extra_journal', 'legacy_bare_quest_01', date_trunc('day', now(), 'UTC') + interval '1 minute');
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.claim_reward('quest', v_today || ':extra_journal', 'idem_q_legacy_pref');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'legacy bare row must block prefixed same-day quest');

    -- Iter 3 regression guard: Legacy pre-0013 bare quest row from 3 days ago MUST NOT block today's bare quest claim
    reset role;
    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, created_at)
    values ('33333333-3333-4333-8333-333333333333'::uuid, 15, 65, 'quest', 'extra_journal', 'legacy_bare_quest_3d_ago', now() - interval '3 days');
    perform pg_temp.set_jwt('authenticated', '33333333-3333-4333-8333-333333333333'::uuid);
    set local role authenticated;
    v_res := public.claim_reward('quest', 'extra_journal', 'idem_q_hist_bare_1');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed' and (v_res->>'delta')::int > 0,
        'historical 3-day-old bare quest row must NOT block today bare claim, got ' || v_res::text);
    v_res := public.claim_reward('quest', 'extra_journal', 'idem_q_hist_bare_2');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0,
        'second bare claim today after claiming must replay, got ' || v_res::text);
    v_res := public.claim_reward('quest', v_today || ':extra_journal', 'idem_q_hist_pref_3');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0,
        'prefixed claim today after bare claim must replay, got ' || v_res::text);
    perform pg_temp.set_jwt('authenticated', v_u1);

    -- 2h. Cross-user idempotency key isolation (per-user scoping: User B succeeds independently)
    perform pg_temp.set_jwt('authenticated', v_u2);
    v_res := public.claim_reward('quest', v_today || ':write_journal', 'idem_q_ok_1');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed' and (v_res->>'delta')::int > 0,
        'User B using same deterministic idempotency key must succeed independently, got: ' || v_res::text);
    v_res := public.claim_reward('quest', v_today || ':write_journal', 'idem_q_ok_1');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0,
        'User B replaying own key must return replay, got: ' || v_res::text);

    reset role;
    raise notice 'PASS: TEST 2 - claim_reward hardening, quest dedup, control-whitespace guards & cross-user isolation';
end $$;
commit;

-- ============================================================
-- TEST 3: Non-UTC TimeZone tests (America/Los_Angeles & Asia/Tokyo) for claim_reward & friend_greet
-- ============================================================
begin;
do $$
declare
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_u3 uuid := '33333333-3333-4333-8333-333333333333'::uuid;
    v_res jsonb;
begin
    -- Insert a return_gift ledger entry at UTC midnight + 2 hours (TODAY in UTC,
    -- which the old `date_trunc('day', now() at time zone 'utc')` missed under America/Los_Angeles!).
    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, created_at)
    values (v_u2, 30, 80, 'return_gift', 'tz_test_today', 'tz_today_return_gift', date_trunc('day', now(), 'UTC') + interval '2 hours');

    -- Also insert a penguin_energized_bonus entry at UTC midnight - 2 hours (YESTERDAY in UTC,
    -- which must NOT count toward today's cap even in Asia/Tokyo UTC+9!).
    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, created_at)
    values (v_u2, 15, 95, 'penguin_energized_bonus', 'tz_test_yest', 'tz_yest_energized', date_trunc('day', now(), 'UTC') - interval '2 hours');

    -- Set up friendship u2 <-> u3 and a friend_greeting cap entry at UTC midnight + 2 hours
    insert into public.friendships (user_low, user_high, requester_id, status)
    values (least(v_u2, v_u3), greatest(v_u2, v_u3), v_u2, 'accepted')
    on conflict (user_low, user_high) do update set status = 'accepted';

    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, created_at)
    values (v_u2, 15, 110, 'friend_greeting', 'tz_greet_today', 'tz_today_greet_cap', date_trunc('day', now(), 'UTC') + interval '2 hours');

    perform pg_temp.set_jwt('authenticated', v_u2);
    set local role authenticated;

    -- Under America/Los_Angeles (UTC-8), today's +2h UTC entries MUST still enforce daily caps!
    set local time zone 'America/Los_Angeles';
    v_res := public.claim_reward('return_gift', 'tz_today_attempt', 'idem_tz_la_return');
    perform pg_temp.assert_true((v_res->>'delta')::int = 0, 'America/Los_Angeles: return_gift cap (30) at UTC+2h must cap to 0, got ' || v_res::text);

    v_res := public.friend_greet(v_u3, 'idem_tz_la_greet');
    perform pg_temp.assert_true((v_res->>'delta')::int = 0, 'America/Los_Angeles: friend_greet cap (15) at UTC+2h must cap to 0, got ' || v_res::text);

    -- Under Asia/Tokyo (UTC+9), yesterday's -2h UTC entry MUST NOT block today's claim!
    set local time zone 'Asia/Tokyo';
    v_res := public.claim_reward('penguin_energized_bonus', 'tz_tokyo_today', 'idem_tz_tokyo_bonus');
    perform pg_temp.assert_true((v_res->>'delta')::int = 10, 'Asia/Tokyo: yesterday UTC-2h entry must not block today claim, got ' || v_res::text);

    reset time zone;
    reset role;
    raise notice 'PASS: TEST 3 - Non-UTC timezone (America/Los_Angeles & Asia/Tokyo) UTC date_trunc verified';
end $$;
commit;

-- ============================================================
-- TEST 4: pull_gacha (16 items, weight 272, 1-arg compat, voucher consumption, user-scoped replay)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_res jsonb;
    v_res2 jsonb;
    v_err text;
    v_vouchers integer;
    v_bal_before integer;
    v_bal_after integer;
    v_i integer;
    v_drawn_0012 integer := 0;
    v_all_16 text[] := array[
        'gacha_aurora_seal','gacha_ice_tea','gacha_snow_globe','gacha_polaroid_aurora',
        'gacha_knit_hat','gacha_star_lantern','gacha_crown_penguin','gacha_crystal_igloo',
        'gacha_igloo_teapot','gacha_aurora_muffin','gacha_wooden_sled','gacha_message_bottle',
        'gacha_sailor_collar','gacha_music_carousel','gacha_celestial_orrery','gacha_aurora_wings'
    ];
    v_new_8 text[] := array[
        'gacha_igloo_teapot','gacha_aurora_muffin','gacha_wooden_sled','gacha_message_bottle',
        'gacha_sailor_collar','gacha_music_carousel','gacha_celestial_orrery','gacha_aurora_wings'
    ];
begin
    -- Give u1 plenty of fish and 2 vouchers
    update public.user_profiles set fish_balance = 30000 where id = v_u1;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_u1, 'item_gacha_voucher', 2)
    on conflict (user_id, item_id) do update set quantity = 2;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- 4a. 1-arg call compatibility (default p_use_voucher = false)
    v_res := public.pull_gacha('gacha_1arg_key_001');
    perform pg_temp.assert_true(v_res->>'status' = 'pulled', '1-arg pull_gacha must succeed');
    perform pg_temp.assert_true((v_res->>'used_voucher')::boolean = false, '1-arg pull_gacha used_voucher must be false');
    perform pg_temp.assert_true((v_res->>'item_id') = any(v_all_16), 'drawn item must be in 16-item pool');

    -- 4b. Voucher pull consumes 1 voucher, 0 fish deducted (unless dup refund adds fish), logs in both tables
    select fish_balance into v_bal_before from public.user_profiles where id = v_u1;
    v_res := public.pull_gacha('gacha_voucher_key_001', true);
    perform pg_temp.assert_true(v_res->>'status' = 'pulled' and (v_res->>'used_voucher')::boolean = true, 'voucher pull must succeed');
    select fish_balance into v_bal_after from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_bal_after = v_bal_before + (v_res->>'refund_fish')::int, 'voucher pull must cost 0 fish');

    select quantity into v_vouchers from public.user_items where user_id = v_u1 and item_id = 'item_gacha_voucher';
    perform pg_temp.assert_true(v_vouchers = 1, 'voucher count must decrement from 2 to 1');

    -- 4c. Replay voucher pull as SAME user -> replay, no second voucher consumed!
    v_res2 := public.pull_gacha('gacha_voucher_key_001', true);
    perform pg_temp.assert_true(v_res2->>'status' = 'replay' and v_res2->>'item_id' = v_res->>'item_id', 'voucher pull replay must return original item');
    select quantity into v_vouchers from public.user_items where user_id = v_u1 and item_id = 'item_gacha_voucher';
    perform pg_temp.assert_true(v_vouchers = 1, 'voucher replay must not consume another voucher');

    -- 4d. User B using User A's replay key -> isolated per user (no cross-user leak!)
    perform pg_temp.set_jwt('authenticated', v_u2);
    v_err := '';
    begin
        perform public.pull_gacha('gacha_voucher_key_001', true);
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'INSUFFICIENT_ITEMS', 'User B with 0 vouchers using User A gacha key must not leak User A replay, got: ' || v_err);

    -- 4e. Voucher pull with 0 vouchers raises INSUFFICIENT_ITEMS
    v_err := '';
    begin
        perform public.pull_gacha('gacha_u2_no_voucher', true);
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'INSUFFICIENT_ITEMS', 'voucher pull without voucher must raise INSUFFICIENT_ITEMS, got: ' || v_err);

    -- 4f. Control-whitespace idempotency key rejected
    perform pg_temp.set_jwt('authenticated', v_u1);
    v_err := '';
    begin
        perform public.pull_gacha(E'\t\t\t\t', false);
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'tab-only gacha key must raise BAD_IDEMPOTENCY_KEY, got: ' || v_err);

    -- 4g. 200 draws verify 0012 items are in active rotation & all draws valid
    for v_i in 1..200 loop
        v_res := public.pull_gacha('gacha_dist_' || v_i::text, false);
        perform pg_temp.assert_true((v_res->>'item_id') = any(v_all_16), 'draw must be in canonical 16-item pool');
        if (v_res->>'item_id') = any(v_new_8) then
            v_drawn_0012 := v_drawn_0012 + 1;
        end if;
    end loop;
    perform pg_temp.assert_true(v_drawn_0012 > 20, 'expected substantial draws from 8 new 0012 prizes, got ' || v_drawn_0012);

    -- 4h. Item 3: Cross-user ':refund' collision must NOT leak User B's balance or drop User A's duplicate refund
    reset role;
    -- Ensure User A owns all 16 gacha prizes so next pull is guaranteed duplicate, and has 1 voucher + balance 50000
    insert into public.user_items (user_id, item_id, quantity)
    select v_u1, unnest(v_all_16), 1
    on conflict (user_id, item_id) do update set quantity = greatest(1, public.user_items.quantity);
    update public.user_profiles set fish_balance = 50000 where id = v_u1;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_u1, 'item_gacha_voucher', 1)
    on conflict (user_id, item_id) do update set quantity = 1;

    -- User B pre-claims '<k>:refund' with distinctive private balance 77777
    update public.user_profiles set fish_balance = 77777 where id = v_u2;
    perform pg_temp.set_jwt('authenticated', v_u2);
    set local role authenticated;
    perform public.claim_reward('ad_fish_topup', 'ad_collide', 'gacha_collide_probe:refund');

    -- User A pulls with key 'gacha_collide_probe' -> must receive true refund and true balance (50000 + refund), NEVER User B's 77797
    perform pg_temp.set_jwt('authenticated', v_u1);
    v_res := public.pull_gacha('gacha_collide_probe', true);
    perform pg_temp.assert_true((v_res->>'is_duplicate')::boolean = true and (v_res->>'refund_fish')::int > 0,
        'duplicate pull must credit refund_fish > 0, got ' || v_res::text);
    perform pg_temp.assert_true((v_res->>'fish_balance')::int = 50000 + (v_res->>'refund_fish')::int,
        'pull_gacha must return User A true balance (not User B balance), got ' || v_res::text);

    reset role;
    select fish_balance into v_bal_after from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_bal_after = 50000 + (v_res->>'refund_fish')::int,
        'User A DB balance must include duplicate refund, got ' || v_bal_after);

    -- 4i. Item 3b: apply_fish_delta isolates idempotency keys per user (User B succeeds without affecting User A)
    perform public.apply_fish_delta(v_u1, 10, 'admin_adjust', 'afd_cross_user_probe', null, 'probe');
    select fish_balance into v_bal_before from public.user_profiles where id = v_u2;
    v_bal_after := public.apply_fish_delta(v_u2, 10, 'admin_adjust', 'afd_cross_user_probe', null, 'probe');
    perform pg_temp.assert_true(v_bal_after = v_bal_before + 10, 'apply_fish_delta must isolate keys per user and credit User B');
    perform pg_temp.assert_true(
        public.apply_fish_delta(v_u2, 10, 'admin_adjust', 'afd_cross_user_probe', null, 'probe') = v_bal_after,
        'apply_fish_delta replay for User B must return existing balance without double-credit'
    );

    raise notice 'PASS: TEST 4 - pull_gacha 16-item pool (0012 hits=%/200), voucher consumption, refund collision & apply_fish_delta isolation', v_drawn_0012;
end $$;
commit;

-- ============================================================
-- TEST 5: Seasonal event point progression (claim_journal_reward + claim_event_tier) & stackable cap fix
-- ============================================================
begin;
do $$
declare
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_u3 uuid := '33333333-3333-4333-8333-333333333333'::uuid;
    v_today text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD');
    v_pts integer;
    v_res jsonb;
    v_err text;
    v_qty integer;
    v_freeze_qty integer;
    v_u2_bal_before integer;
    v_u2_bal_after integer;
begin
    -- Create active test seasonal event with Pro rewards on tier 1 + stackables (food_cocoa, item_streak_freeze max_owned=2)
    insert into public.seasonal_events (
        id, slug, title_i18n, description_i18n, available_from, available_until, tiers, is_active
    ) values (
        'evt_test_hardening', 'test-hardening',
        '{"en":"Test Event"}'::jsonb, '{"en":"Test"}'::jsonb,
        now() - interval '2 days', now() + interval '5 days',
        '[
          {"tier":1,"points_required":20,"free_reward_fish":15,"free_reward_item_id":"food_cocoa","pro_reward_fish":250,"pro_reward_item_id":"decor_wallpaper_aurora"},
          {"tier":2,"points_required":40,"free_reward_fish":20,"free_reward_item_id":"item_streak_freeze"}
        ]'::jsonb,
        true
    ) on conflict (id) do update set
        is_active = true,
        available_from = excluded.available_from,
        available_until = excluded.available_until,
        tiers = excluded.tiers;

    -- Seed u2 as FREE user with existing food_cocoa qty=2 and item_streak_freeze qty=2
    update public.user_profiles set is_pro = false, pro_source = 'none', pro_expires_at = null where id = v_u2;
    delete from public.user_items where user_id = v_u2 and item_id = 'decor_wallpaper_aurora';
    insert into public.user_items (user_id, item_id, quantity) values
        (v_u2, 'food_cocoa', 2),
        (v_u2, 'item_streak_freeze', 2)
    on conflict (user_id, item_id) do update set quantity = excluded.quantity;

    perform pg_temp.set_jwt('authenticated', v_u2);
    set local role authenticated;

    -- 5a. claim_journal_reward adds +20 points for active event (and replay does NOT double-add)
    perform public.claim_journal_reward(v_today, 'evt_entry_001', 1);
    perform public.claim_journal_reward(v_today, 'evt_entry_001', 1); -- replay
    select points into v_pts from public.user_event_progress where user_id = v_u2 and event_id = 'evt_test_hardening';
    perform pg_temp.assert_true(v_pts = 20, 'journal claim + replay must yield exactly 20 event points, got ' || coalesce(v_pts::text, 'null'));

    -- 5b. Item 1 (CRITICAL): NULL p_track / p_tier / p_event_id MUST raise INVALID_EVENT_CLAIM (never bypass Pro!)
    select fish_balance into v_u2_bal_before from public.user_profiles where id = v_u2;
    v_err := '';
    begin
        perform public.claim_event_tier('evt_test_hardening', 1, 'pro', 'idem_evt_pro_free_user');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'PRO_REQUIRED', 'free user claiming pro track must raise PRO_REQUIRED, got: ' || v_err);

    v_err := '';
    begin
        perform public.claim_event_tier('evt_test_hardening', 1, null, 'idem_evt_null_track_bypass');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'INVALID_EVENT_CLAIM', 'NULL p_track must raise INVALID_EVENT_CLAIM (no Pro bypass!), got: ' || v_err);

    v_err := '';
    begin
        perform public.claim_event_tier('evt_test_hardening', null, 'free', 'idem_evt_null_tier');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'INVALID_EVENT_CLAIM', 'NULL p_tier must raise INVALID_EVENT_CLAIM, got: ' || v_err);

    v_err := '';
    begin
        perform public.claim_event_tier(null, 1, 'free', 'idem_evt_null_event');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'INVALID_EVENT_CLAIM', 'NULL p_event_id must raise INVALID_EVENT_CLAIM, got: ' || v_err);

    select fish_balance into v_u2_bal_after from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_u2_bal_after = v_u2_bal_before, 'rejected NULL p_track must not alter balance');
    perform pg_temp.assert_true(
        not exists (select 1 from public.user_items where user_id = v_u2 and item_id = 'decor_wallpaper_aurora'),
        'rejected NULL p_track must not grant pro item'
    );

    -- 5c. Claim tier 1 -> food_cocoa must increment from 2 to 3 (NOT get reduced to 1!)
    v_res := public.claim_event_tier('evt_test_hardening', 1, 'free', 'idem_evt_t1');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed', 'tier 1 claim must succeed');
    select quantity into v_qty from public.user_items where user_id = v_u2 and item_id = 'food_cocoa';
    perform pg_temp.assert_true(v_qty = 3, 'stackable reward food_cocoa must increment 2 -> 3, got ' || v_qty);

    -- 5d. Second day adds another +20 (total 40) -> claim tier 2 -> item_streak_freeze stays capped at max_owned=2!
    perform public.claim_journal_reward((v_today::date - 1)::text, 'evt_entry_002', 1);
    v_res := public.claim_event_tier('evt_test_hardening', 2, 'free', 'idem_evt_t2');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed', 'tier 2 claim must succeed');
    select quantity into v_freeze_qty from public.user_items where user_id = v_u2 and item_id = 'item_streak_freeze';
    perform pg_temp.assert_true(v_freeze_qty = 2, 'capped stackable item_streak_freeze must stay at max_owned=2, got ' || v_freeze_qty);

    -- 5e. Retroactive reconciliation + Item 8 over-cap preservation: u3 starts with item_streak_freeze qty=5 (max_owned=2)
    reset role;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_u3, 'item_streak_freeze', 5)
    on conflict (user_id, item_id) do update set quantity = 5;
    insert into public.fish_ledger (user_id, delta, balance_after, reason_type, ref_id, idempotency_key, created_at) values
        (v_u3, 30, 80, 'journal_reward', 'day:' || to_char(v_today::date - 1, 'YYYY-MM-DD'), 'retro_j_1', now() - interval '1 day'),
        (v_u3, 30, 110, 'journal_reward', 'day:' || v_today, 'retro_j_2', now() - interval '12 hours');

    perform pg_temp.set_jwt('authenticated', v_u3);
    set local role authenticated;
    v_res := public.claim_event_tier('evt_test_hardening', 2, 'free', 'idem_evt_u3_t2');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed', 'retroactive ledger reconciliation must allow claiming tier 2 (40 pts)');
    perform pg_temp.assert_true((v_res->>'points')::int >= 40, 'reconciled points must be >= 40');
    select quantity into v_freeze_qty from public.user_items where user_id = v_u3 and item_id = 'item_streak_freeze';
    perform pg_temp.assert_true(v_freeze_qty = 5, 'over-cap item_streak_freeze qty=5 must stay 5 (never shrink to max_owned=2!), got ' || v_freeze_qty);

    reset role;
    raise notice 'PASS: TEST 5 - claim_journal_reward event points, NULL track guard, reconciliation & over-cap stackable preservation';
end $$;
commit;

-- ============================================================
-- TEST 6: purchase_item (bundle_afternoon_tea stackable unpacking, 0-fish idempotency, pro_monthly_gift_item blocked)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_res jsonb;
    v_err text;
    v_q_matcha integer;
    v_q_cake integer;
    v_q_pancake integer;
    v_q_pudding integer;
    v_q_free integer;
begin
    update public.user_profiles set fish_balance = 5000 where id = v_u1;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_u1, 'food_matcha_latte', 2)
    on conflict (user_id, item_id) do update set quantity = 2;
    delete from public.user_items where user_id = v_u1 and item_id in ('bundle_afternoon_tea','food_strawberry_cake','food_honey_pancake','food_caramel_pudding');

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- 6a. Short/empty & tab-only idempotency key rejected
    v_err := '';
    begin
        perform public.purchase_item('food_dried_fish', 1, '  ');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'empty purchase_item key must raise BAD_IDEMPOTENCY_KEY, got: ' || v_err);

    v_err := '';
    begin
        perform public.purchase_item('food_dried_fish', 1, E'\t\t\t\t');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'tab-only purchase_item key must raise BAD_IDEMPOTENCY_KEY, got: ' || v_err);

    -- 6b. pro_monthly_gift_item blocked from direct purchase
    v_err := '';
    begin
        perform public.purchase_item('pro_monthly_gift_item', 1, 'idem_bypass_monthly');
    exception when others then
        v_err := sqlerrm;
    end;
    perform pg_temp.assert_true(v_err = 'ITEM_UNAVAILABLE', 'pro_monthly_gift_item must raise ITEM_UNAVAILABLE, got: ' || v_err);

    -- 6c. bundle_afternoon_tea qty=2 increments all 4 stackable food children by +2!
    v_res := public.purchase_item('bundle_afternoon_tea', 2, 'idem_tea_bundle_01');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased' and (v_res->>'quantity')::int = 2, 'bundle_afternoon_tea purchase must succeed');
    select quantity into v_q_matcha from public.user_items where user_id = v_u1 and item_id = 'food_matcha_latte';
    select quantity into v_q_cake from public.user_items where user_id = v_u1 and item_id = 'food_strawberry_cake';
    select quantity into v_q_pancake from public.user_items where user_id = v_u1 and item_id = 'food_honey_pancake';
    select quantity into v_q_pudding from public.user_items where user_id = v_u1 and item_id = 'food_caramel_pudding';
    perform pg_temp.assert_true(v_q_matcha = 4, 'food_matcha_latte must increment 2 + 2 = 4, got ' || v_q_matcha);
    perform pg_temp.assert_true(v_q_cake = 2 and v_q_pancake = 2 and v_q_pudding = 2, 'other 3 tea foods must be 2 each');

    -- 6c2. Item 8: Over-cap stackable child (qty=12 > max_owned=10) must NOT shrink on bundle_afternoon_tea purchase!
    reset role;
    update public.shop_items set max_owned = 10 where id = 'food_strawberry_cake';
    update public.user_items set quantity = 12 where user_id = v_u1 and item_id = 'food_strawberry_cake';
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.purchase_item('bundle_afternoon_tea', 1, 'idem_tea_bundle_overcap');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased', 'over-cap bundle purchase must succeed');
    select quantity into v_q_cake from public.user_items where user_id = v_u1 and item_id = 'food_strawberry_cake';
    perform pg_temp.assert_true(v_q_cake = 12, 'over-cap food_strawberry_cake qty=12 must stay 12 (never shrink to max_owned=10!), got ' || v_q_cake);
    reset role;
    update public.shop_items set max_owned = null where id = 'food_strawberry_cake';

    -- 6d. 0-fish stackable purchase idempotency (item_purchase_log) + cross-user isolation
    reset role;
    update public.shop_items set sale_price_fish = 0, sale_until = now() + interval '1 day' where id = 'food_dried_fish';
    delete from public.user_items where user_id = v_u1 and item_id = 'food_dried_fish';

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_res := public.purchase_item('food_dried_fish', 3, 'idem_zero_fish_stack');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased' and (v_res->>'paid_fish')::int = 0, '0-fish sale purchase must succeed');

    -- Replay same key (including space-padded) -> MUST NOT grant another 3!
    v_res := public.purchase_item('food_dried_fish', 3, '  idem_zero_fish_stack  ');
    perform pg_temp.assert_true(v_res->>'status' = 'replay', '0-fish replay must return replay');
    select quantity into v_q_free from public.user_items where user_id = v_u1 and item_id = 'food_dried_fish';
    perform pg_temp.assert_true(v_q_free = 3, '0-fish replay must keep qty=3, got ' || v_q_free);

    -- Cross-user isolation: User B succeeds independently with same key
    perform pg_temp.set_jwt('authenticated', v_u2);
    v_res := public.purchase_item('food_dried_fish', 1, 'idem_zero_fish_stack');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased' and (v_res->>'quantity')::int >= 1,
        'User B using same item purchase key must succeed independently, got: ' || v_res::text);

    reset role;
    update public.shop_items set sale_price_fish = null, sale_until = null where id = 'food_dried_fish';
    raise notice 'PASS: TEST 6 - purchase_item bundle unpacking, over-cap preservation, 0-fish idempotency & pro_monthly_gift_item guard';
end $$;
commit;

-- ============================================================
-- TEST 7: purchase_sticker_pack & gift_sticker_pack (timed sales, idempotency, 0-fish log)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_pack_paid uuid := 'a1000000-0000-4000-8000-000000000002'::uuid; -- regular 300
    v_pack_exp  uuid := 'a1000000-0000-4000-8000-000000000003'::uuid; -- regular 300
    v_pack_free uuid := 'a1000000-0000-4000-8000-000000000005'::uuid; -- regular 120 -> put on 0-fish sale
    v_u2_code text;
    v_res jsonb;
    v_err text;
begin
    select display_code into v_u2_code from public.user_profiles where id = v_u2;
    update public.user_profiles set fish_balance = 2000, is_pro = false, pro_source = 'none' where id in (v_u1, v_u2);
    delete from public.user_inventory where user_id in (v_u1, v_u2) and pack_id in (v_pack_paid, v_pack_exp, v_pack_free);

    insert into public.friendships (user_low, user_high, requester_id, status)
    values (least(v_u1, v_u2), greatest(v_u1, v_u2), v_u1, 'accepted')
    on conflict (user_low, user_high) do update set status = 'accepted';

    -- Active sale on pack_paid (50 fish), expired sale on pack_exp, 0-fish sale on pack_free
    update public.sticker_packs set sale_price_fish = 50, sale_until = now() + interval '1 day' where id = v_pack_paid;
    update public.sticker_packs set sale_price_fish = 50, sale_until = now() - interval '1 hour' where id = v_pack_exp;
    update public.sticker_packs set sale_price_fish = 0, sale_until = now() + interval '1 day' where id = v_pack_free;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- Empty keys rejected
    v_err := '';
    begin
        perform public.purchase_sticker_pack(v_pack_paid, '');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'purchase_sticker_pack must reject empty key');

    v_err := '';
    begin
        perform public.gift_sticker_pack(v_u2_code, v_pack_paid, 'ab');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'gift_sticker_pack must reject short key');

    -- Active timed sale honored by purchase_sticker_pack
    v_res := public.purchase_sticker_pack(v_pack_paid, 'idem_pack_sale_01');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased' and (v_res->>'paid_fish')::int = 50 and v_res->>'acquired_via' = 'sale',
        'purchase_sticker_pack must honor active sale price 50, got ' || v_res::text);

    -- Expired sale ignored -> regular price 300
    v_res := public.purchase_sticker_pack(v_pack_exp, 'idem_pack_exp_01');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased' and (v_res->>'paid_fish')::int = 300,
        'expired sale must fall back to regular price 300, got ' || v_res::text);

    -- Active timed sale honored by gift_sticker_pack
    v_res := public.gift_sticker_pack(v_u2_code, v_pack_paid, 'idem_gift_sale_01');
    perform pg_temp.assert_true(v_res->>'status' = 'gifted' and (v_res->>'paid_fish')::int = 50,
        'gift_sticker_pack must honor active sale price 50, got ' || v_res::text);

    -- 0-fish pack purchase idempotency & cross-user conflict
    v_res := public.purchase_sticker_pack(v_pack_free, 'idem_pack_zero_01');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased' and (v_res->>'paid_fish')::int = 0, '0-fish pack purchase succeeds');
    v_res := public.purchase_sticker_pack(v_pack_free, 'idem_pack_zero_01');
    perform pg_temp.assert_true(v_res->>'status' = 'replay', '0-fish pack replay returns replay');

    perform pg_temp.set_jwt('authenticated', v_u2);
    v_res := public.purchase_sticker_pack(v_pack_free, 'idem_pack_zero_01');
    perform pg_temp.assert_true(v_res->>'status' = 'purchased',
        'User B using same 0-fish pack key must succeed independently, got: ' || v_res::text);

    reset role;
    update public.sticker_packs set sale_price_fish = null, sale_until = null where id in (v_pack_paid, v_pack_exp, v_pack_free);
    raise notice 'PASS: TEST 7 - purchase_sticker_pack & gift_sticker_pack timed sales and 0-fish idempotency';
end $$;
commit;

-- ============================================================
-- TEST 8: claim_pro_monthly_perks (UTC month window + idempotency)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_u3 uuid := '33333333-3333-4333-8333-333333333333'::uuid;
    v_cur_month text := to_char(now() at time zone 'UTC', 'YYYY-MM');
    v_res jsonb;
    v_err text;
    v_bad text;
begin
    update public.user_profiles set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '30 days' where id in (v_u1, v_u2, v_u3);
    delete from public.pro_monthly_claims where user_id in (v_u1, v_u2, v_u3);

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- Invalid & out-of-window months rejected
    foreach v_bad in array array['2020-01', '2099-01', '2026-00', '2026-13', 'bad'] loop
        v_err := '';
        begin
            perform public.claim_pro_monthly_perks(v_bad, 'idem_pmp_bad_' || v_bad);
        exception when others then v_err := sqlerrm; end;
        perform pg_temp.assert_true(v_err = 'BAD_MONTH', 'month ' || v_bad || ' must raise BAD_MONTH, got: ' || v_err);
    end loop;

    -- Short key rejected
    v_err := '';
    begin
        perform public.claim_pro_monthly_perks(v_cur_month, 'ab');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'short key must raise BAD_IDEMPOTENCY_KEY');

    -- Valid claim
    v_res := public.claim_pro_monthly_perks(v_cur_month, 'idem_pmp_u1_001');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed', 'valid pro monthly perks claim must succeed');

    -- Same key -> replay
    v_res := public.claim_pro_monthly_perks(v_cur_month, 'idem_pmp_u1_001');
    perform pg_temp.assert_true(v_res->>'status' = 'replay', 'same idempotency key must return replay');

    -- Different key same month -> already_claimed
    v_res := public.claim_pro_monthly_perks(v_cur_month, 'idem_pmp_u1_002');
    perform pg_temp.assert_true(v_res->>'status' = 'already_claimed', 'second key same month must return already_claimed');

    -- Different user same key -> succeeds independently (per-user idempotency)
    perform pg_temp.set_jwt('authenticated', v_u2);
    v_res := public.claim_pro_monthly_perks(v_cur_month, 'idem_pmp_u1_001');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed', 'User B using same monthly perks key must succeed independently, got: ' || v_res::text);

    -- 1-arg caller (NULL p_idempotency_key) returns already_claimed for u2 and succeeds for u3
    v_res := public.claim_pro_monthly_perks(v_cur_month);
    perform pg_temp.assert_true(v_res->>'status' = 'already_claimed', 'u2 second 1-arg NULL-key claim same month must return already_claimed');

    perform pg_temp.set_jwt('authenticated', v_u3);
    v_res := public.claim_pro_monthly_perks(v_cur_month);
    perform pg_temp.assert_true(v_res->>'status' = 'claimed', 'u3 1-arg NULL-key monthly perks claim in same month must succeed (partial unique index allows multiple NULLs), got ' || v_res::text);

    reset role;
    update public.user_profiles set is_pro = false, pro_source = 'none', pro_expires_at = null where id in (v_u1, v_u2, v_u3);
    raise notice 'PASS: TEST 8 - claim_pro_monthly_perks UTC month window, idempotency & NULL-key compatibility';
end $$;
commit;

-- ============================================================
-- TEST 9: apply_streak_freeze (calendar date validation, UTC window, idempotency)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_today date := (now() at time zone 'UTC')::date;
    v_day_ok text := to_char(v_today - 1, 'YYYY-MM-DD');
    v_day_old text := to_char(v_today - 15, 'YYYY-MM-DD');
    v_day_fut text := to_char(v_today + 2, 'YYYY-MM-DD');
    v_bad text;
    v_err text;
    v_res jsonb;
    v_rem integer;
begin
    insert into public.user_items (user_id, item_id, quantity)
    values (v_u1, 'item_streak_freeze', 2), (v_u2, 'item_streak_freeze', 2)
    on conflict (user_id, item_id) do update set quantity = 2;
    delete from public.streak_freezes where user_id in (v_u1, v_u2);

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- Invalid calendar dates & out-of-window dates strictly rejected
    foreach v_bad in array array['2026-02-31', '2026-04-31', '2026-02-29', '2026-13-01', v_day_old, v_day_fut] loop
        v_err := '';
        begin
            perform public.apply_streak_freeze(v_bad, 'idem_sf_bad_' || v_bad);
        exception when others then v_err := sqlerrm; end;
        perform pg_temp.assert_true(v_err = 'BAD_DATE', 'invalid/out-of-window date ' || v_bad || ' must raise BAD_DATE, got: ' || v_err);
    end loop;

    -- Short & tab-only keys rejected
    v_err := '';
    begin
        perform public.apply_streak_freeze(v_day_ok, 'x');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'short freeze key must raise BAD_IDEMPOTENCY_KEY');

    v_err := '';
    begin
        perform public.apply_streak_freeze(v_day_ok, E'\t\t\t\t');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'BAD_IDEMPOTENCY_KEY', 'tab-only freeze key must raise BAD_IDEMPOTENCY_KEY, got: ' || v_err);

    -- Valid freeze
    v_res := public.apply_streak_freeze(v_day_ok, 'idem_sf_u1_001');
    perform pg_temp.assert_true(v_res->>'status' = 'frozen' and (v_res->>'remaining')::int = 1, 'valid freeze must succeed with remaining=1');

    -- Same key replay
    v_res := public.apply_streak_freeze(v_day_ok, 'idem_sf_u1_001');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'remaining')::int = 1, 'same key must replay with remaining=1');

    -- Different key same day -> already_frozen
    v_res := public.apply_streak_freeze(v_day_ok, 'idem_sf_u1_002');
    perform pg_temp.assert_true(v_res->>'status' = 'already_frozen' and (v_res->>'remaining')::int = 1, 'different key same day must return already_frozen');

    -- Cross-user isolation: User B succeeds independently with same freeze key
    perform pg_temp.set_jwt('authenticated', v_u2);
    v_res := public.apply_streak_freeze(v_day_ok, 'idem_sf_u1_001');
    perform pg_temp.assert_true(v_res->>'status' = 'frozen' and (v_res->>'remaining')::int = 1,
        'User B using same freeze key must succeed independently, got: ' || v_res::text);

    select quantity into v_rem from public.user_items where user_id = v_u1 and item_id = 'item_streak_freeze';
    -- (u1 rows aren't visible as u2 due to RLS; reset role to verify)
    reset role;
    select quantity into v_rem from public.user_items where user_id = v_u1 and item_id = 'item_streak_freeze';
    perform pg_temp.assert_true(v_rem = 1, 'u1 freeze count must remain 1');
    raise notice 'PASS: TEST 9 - apply_streak_freeze calendar validation, UTC window & idempotency';
end $$;
commit;

-- ============================================================
-- TEST 10: analytics_events & record_analytics_events (android, created_at clamp, 4096B cap)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_cnt integer;
    v_err text;
    v_big text := repeat('a', 6000);
    v_row public.analytics_events%rowtype;
begin
    delete from public.analytics_events where user_id = v_u1;

    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;

    -- Item 7: Direct INSERT on public.analytics_events must be denied to authenticated
    v_err := '';
    begin
        insert into public.analytics_events (user_id, event_name, properties, platform, created_at)
        values (v_u1, 'ts_spoof_direct', '{"diary":"secret_bypass"}'::jsonb, 'android', '2099-01-01T00:00:00Z'::timestamptz);
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err <> '', 'authenticated direct INSERT on analytics_events must be blocked');

    v_cnt := public.record_analytics_events(jsonb_build_array(
        jsonb_build_object(
            'event_name', 'android_launch',
            'platform', 'android',
            'app_version', '2.2.0',
            'properties', jsonb_build_object('screen', 'home', 'diary', 'secret_should_strip'),
            'created_at', 'not-a-valid-timestamp'
        ),
        jsonb_build_object(
            'event_name', 'future_clamped',
            'platform', 'android',
            'created_at', '2099-01-01T00:00:00Z'
        ),
        jsonb_build_object(
            'event_name', 'past_clamped',
            'platform', 'ios',
            'created_at', '2000-01-01T00:00:00Z'
        ),
        jsonb_build_object(
            'event_name', 'oversized_props',
            'platform', 'android',
            'properties', jsonb_build_object('blob', v_big)
        ),
        to_jsonb('non_object_should_skip'::text)
    ));

    perform pg_temp.assert_true(v_cnt = 4, 'expected 4 inserted analytics events, got ' || v_cnt);

    reset role;
    perform pg_temp.assert_true(
        not exists (select 1 from public.analytics_events where event_name = 'ts_spoof_direct'),
        'no spoofed direct analytics_events row may exist'
    );

    select * into v_row from public.analytics_events where user_id = v_u1 and event_name = 'android_launch';
    perform pg_temp.assert_true(v_row.platform = 'android', 'android platform must be preserved, got ' || v_row.platform);
    perform pg_temp.assert_true(not (v_row.properties ? 'diary'), 'forbidden diary key must be stripped');
    perform pg_temp.assert_true(v_row.created_at between now() - interval '1 minute' and now() + interval '1 minute', 'malformed created_at must default to now()');

    select * into v_row from public.analytics_events where user_id = v_u1 and event_name = 'future_clamped';
    perform pg_temp.assert_true(v_row.created_at <= now() + interval '6 minutes', 'future created_at must be clamped to <= now()+5m');

    select * into v_row from public.analytics_events where user_id = v_u1 and event_name = 'past_clamped';
    perform pg_temp.assert_true(v_row.created_at >= now() - interval '31 days', 'ancient created_at must be clamped to >= now()-30d');

    select * into v_row from public.analytics_events where user_id = v_u1 and event_name = 'oversized_props';
    perform pg_temp.assert_true(octet_length(v_row.properties::text) <= 4096, 'properties must be bounded <= 4096 bytes');
    perform pg_temp.assert_true((v_row.properties->>'_truncated')::boolean = true, 'oversized properties should mark _truncated=true');

    raise notice 'PASS: TEST 10 - analytics_events direct INSERT blocked, Android platform, timestamp clamping & 4096B bound';
end $$;
commit;

-- ============================================================
-- TEST 11: friend_block self-unblock exploit fix & public_penguin_subset safe int casting
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_u1_code text;
    v_err text;
    v_f public.friendships%rowtype;
    v_list jsonb;
    v_sub jsonb;
begin
    select display_code into v_u1_code from public.user_profiles where id = v_u1;
    delete from public.friendships where user_low = least(v_u1, v_u2) and user_high = greatest(v_u1, v_u2);

    -- 11a. Self-unblock exploit blocked
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    perform public.friend_block(v_u2);

    -- Attacker (u2) tries direct friend_remove(u1) -> must NOT remove u1's block
    perform pg_temp.set_jwt('authenticated', v_u2);
    perform public.friend_remove(v_u1);
    v_err := '';
    begin
        perform public.friend_request(v_u1_code);
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'FRIEND_BLOCKED', 'u2 direct remove must not clear u1 block');

    -- Attacker (u2) tries old exploit: friend_block(u1) then friend_remove(u1)!
    perform public.friend_block(v_u1);
    perform public.friend_remove(v_u1);

    v_err := '';
    begin
        perform public.friend_request(v_u1_code);
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'FRIEND_BLOCKED', 'u2 block+remove self-unblock exploit must fail with FRIEND_BLOCKED, got: ' || v_err);

    reset role;
    select * into v_f from public.friendships where user_low = least(v_u1, v_u2) and user_high = greatest(v_u1, v_u2);
    perform pg_temp.assert_true(v_f.status = 'blocked' and v_f.blocked_by_low = true and v_f.blocked_by_high = false and v_f.blocked_by = v_u1,
        'u1 block flag must remain intact after u2 block+remove');

    -- Now original blocker (u1) unblocks u2 -> row deleted cleanly
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    perform public.friend_remove(v_u2);

    reset role;
    perform pg_temp.assert_true(
        not exists (select 1 from public.friendships where user_low = least(v_u1, v_u2) and user_high = greatest(v_u1, v_u2)),
        'row must be deleted once neither side blocks'
    );

    -- 11b. public_penguin_subset safe integer parsing & list_friends DoS immunity
    v_sub := public.public_penguin_subset('{"name":"Pip","affectionXP":"not_int"}'::jsonb);
    perform pg_temp.assert_true((v_sub->>'affectionXP')::int = 0, 'non-int affectionXP must parse as 0');
    v_sub := public.public_penguin_subset('{"affectionXP":12.5}'::jsonb);
    perform pg_temp.assert_true((v_sub->>'affectionXP')::int = 0, 'float affectionXP must parse as 0');
    v_sub := public.public_penguin_subset('{"affectionXP":"99999999999"}'::jsonb);
    perform pg_temp.assert_true((v_sub->>'affectionXP')::int = 0, 'overflow affectionXP must parse as 0');
    v_sub := public.public_penguin_subset('{"affectionXP":-50}'::jsonb);
    perform pg_temp.assert_true((v_sub->>'affectionXP')::int = 0, 'negative affectionXP must parse as 0');
    v_sub := public.public_penguin_subset('{"affectionXP":345}'::jsonb);
    perform pg_temp.assert_true((v_sub->>'affectionXP')::int = 345, 'valid affectionXP must parse as 345');

    -- End-to-end via save_penguin_state + list_friends
    insert into public.friendships (user_low, user_high, requester_id, status)
    values (least(v_u1, v_u2), greatest(v_u1, v_u2), v_u1, 'accepted');

    perform pg_temp.set_jwt('authenticated', v_u2);
    set local role authenticated;
    perform public.save_penguin_state('{"name":"ChaosPip","affectionXP":"999999999999999","mood":"happy"}'::jsonb);

    perform pg_temp.set_jwt('authenticated', v_u1);
    v_list := public.list_friends();
    perform pg_temp.assert_true(jsonb_array_length(v_list->'friends') >= 1, 'list_friends must not crash on malformed friend affectionXP');
    perform pg_temp.assert_true((v_list->'friends'->0->'penguin'->>'affectionXP')::int = 0, 'malformed friend affectionXP must be sanitized to 0');

    reset role;
    raise notice 'PASS: TEST 11 - friend_block self-unblock exploit closed & public_penguin_subset DoS fixed';
end $$;
commit;

-- ============================================================
-- TEST 12: anon RLS on announcements, seasonal_events & pro_monthly_gift_item
-- ============================================================
begin;
do $$
declare
    v_ann_active uuid := 'b1000000-0000-4000-8000-000000000001'::uuid;
    v_ann_future uuid := 'b1000000-0000-4000-8000-000000000002'::uuid;
    v_ann_expired uuid := 'b1000000-0000-4000-8000-000000000003'::uuid;
    v_cnt integer;
begin
    insert into public.announcements (id, kind, title_i18n, body_i18n, starts_at, ends_at, is_active) values
        (v_ann_active, 'announcement', '{"en":"Active"}'::jsonb, '{"en":"Now"}'::jsonb, now() - interval '1 hour', now() + interval '1 hour', true),
        (v_ann_future, 'announcement', '{"en":"Future"}'::jsonb, '{"en":"Later"}'::jsonb, now() + interval '1 day', now() + interval '2 days', true),
        (v_ann_expired, 'announcement', '{"en":"Past"}'::jsonb, '{"en":"Old"}'::jsonb, now() - interval '2 days', now() - interval '1 hour', true)
    on conflict (id) do update set starts_at = excluded.starts_at, ends_at = excluded.ends_at, is_active = excluded.is_active;

    insert into public.seasonal_events (id, slug, title_i18n, description_i18n, available_from, available_until, tiers, is_active) values
        ('evt_anon_future', 'anon-future', '{"en":"F"}'::jsonb, '{"en":"F"}'::jsonb, now() + interval '2 days', now() + interval '10 days', '[]'::jsonb, true)
    on conflict (id) do update set available_from = excluded.available_from, available_until = excluded.available_until, is_active = true;

    perform pg_temp.set_jwt('anon', null);
    set local role anon;

    -- anon reads active in-window announcement only
    select count(*) into v_cnt from public.announcements where id in (v_ann_active, v_ann_future, v_ann_expired);
    perform pg_temp.assert_true(v_cnt = 1, 'anon must see exactly 1 active in-window announcement, saw ' || v_cnt);

    -- anon reads active in-window seasonal_event only (evt_test_hardening active, evt_anon_future excluded)
    select count(*) into v_cnt from public.seasonal_events where id in ('evt_test_hardening', 'evt_anon_future');
    perform pg_temp.assert_true(v_cnt = 1, 'anon must see active seasonal event and exclude future event, saw ' || v_cnt);

    -- anon can read pro_monthly_gift_item metadata even though is_available = false
    select count(*) into v_cnt from public.shop_items where id = 'pro_monthly_gift_item';
    perform pg_temp.assert_true(v_cnt = 1, 'anon must be able to read pro_monthly_gift_item metadata');

    reset role;
    raise notice 'PASS: TEST 12 - anon RLS restored with time-window filters & pro_monthly_gift_item readable';
end $$;
commit;

-- ============================================================
-- TEST 13: service_analytics_overview() M3 Contract Verification
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_overview jsonb;
    v_err text;
    v_key text;
    v_item_row jsonb;
    v_expected_prizes bigint;
    v_expected_spent bigint;
begin
    -- Authenticated role MUST NOT be able to execute service_analytics_overview()
    perform pg_temp.set_jwt('authenticated', v_u1);
    set local role authenticated;
    v_err := '';
    begin
        perform public.service_analytics_overview();
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err <> '', 'authenticated must be blocked from service_analytics_overview()');

    -- Ensure gacha_antarctic_box AND a non-gacha_ 'gachaX_probe' item are owned to verify literal 'gacha_' prefix (Item 11)
    reset role;
    insert into public.shop_items (id, kind, title_i18n, description_i18n, asset_key, regular_price_fish, pro_price_fish, is_pro_exclusive, is_available, stackable, max_owned, sort_order, metadata_json)
    values ('gachaX_wildcard_probe', 'decor', '{"en":"Probe"}'::jsonb, '{"en":"Probe"}'::jsonb, 'stk_probe', 100, 100, false, false, false, 1, 999, '{}')
    on conflict (id) do update set is_available = false;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_u1, 'gacha_antarctic_box', 5), (v_u1, 'gachaX_wildcard_probe', 7)
    on conflict (user_id, item_id) do update set quantity = excluded.quantity;

    -- anon must NOT see unavailable 'gachaX_wildcard_probe' via unescaped '_' wildcard
    perform pg_temp.set_jwt('anon', null);
    set local role anon;
    perform pg_temp.assert_true(
        not exists (select 1 from public.shop_items where id = 'gachaX_wildcard_probe'),
        'shop_items_read_available must match literal gacha_ prefix, not gachaX_'
    );
    reset role;

    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_overview := public.service_analytics_overview();

    -- Verify all 13 keys present (11 original + 2 new)
    foreach v_key in array array[
        'total_users', 'pro_users', 'total_fish_circulation',
        'total_pack_purchases', 'total_item_purchases', 'total_item_fish_spent',
        'total_gacha_pulls', 'total_gacha_prizes_issued', 'total_events_7d',
        'event_counts', 'ledger_by_reason', 'pack_sales', 'item_sales'
    ] loop
        perform pg_temp.assert_true(v_overview ? v_key, 'service_analytics_overview missing key: ' || v_key);
    end loop;

    -- Verify item_sales contains owned_users & total_quantity
    select elem into v_item_row
    from jsonb_array_elements(v_overview->'item_sales') elem
    where elem->>'item_id' = 'bundle_afternoon_tea'
    limit 1;
    perform pg_temp.assert_true(v_item_row is not null, 'item_sales must include bundle_afternoon_tea');
    perform pg_temp.assert_true((v_item_row->>'owned_users')::bigint >= 1, 'bundle_afternoon_tea owned_users must be >= 1');
    perform pg_temp.assert_true((v_item_row->>'total_quantity')::bigint >= 2, 'bundle_afternoon_tea total_quantity must be >= 2');
    perform pg_temp.assert_true((v_item_row->>'total_fish')::bigint > 0, 'bundle_afternoon_tea total_fish must be > 0');

    -- Verify non-purchased owned items (e.g. gacha prize) also appear in item_sales via FULL OUTER JOIN
    select elem into v_item_row
    from jsonb_array_elements(v_overview->'item_sales') elem
    where left(elem->>'item_id', 6) = 'gacha_' and elem->>'item_id' <> 'gacha_antarctic_box'
    limit 1;
    perform pg_temp.assert_true(v_item_row is not null and (v_item_row->>'owned_users')::bigint >= 1,
        'item_sales FULL OUTER JOIN must include owned gacha prizes even with 0 item_purchase ledger rows');

    -- Verify exact total_gacha_prizes_issued excludes BOTH gacha_antarctic_box AND gachaX_wildcard_probe
    reset role;
    select coalesce(sum(ui.quantity), 0) into v_expected_prizes
    from public.user_items ui
    join public.shop_items si on si.id = ui.item_id
    where ui.quantity > 0 and left(ui.item_id, 6) = 'gacha_' and si.kind <> 'gacha';
    perform pg_temp.assert_true((v_overview->>'total_gacha_prizes_issued')::bigint = v_expected_prizes,
        'total_gacha_prizes_issued mismatch: got ' || (v_overview->>'total_gacha_prizes_issued') || ', expected ' || v_expected_prizes);

    delete from public.user_items where item_id = 'gachaX_wildcard_probe';
    delete from public.shop_items where id = 'gachaX_wildcard_probe';

    select coalesce(sum(abs(delta)), 0) into v_expected_spent
    from public.fish_ledger where reason_type = 'item_purchase';
    perform pg_temp.assert_true((v_overview->>'total_item_fish_spent')::bigint = v_expected_spent,
        'total_item_fish_spent mismatch');

    -- Verify voucher pull is included in total_gacha_pulls (201 fish pulls + 2 voucher pulls = 203)
    perform pg_temp.assert_true((v_overview->>'total_gacha_pulls')::bigint >= 202,
        'total_gacha_pulls must include both fish pulls and voucher pulls, got ' || (v_overview->>'total_gacha_pulls'));

    raise notice 'PASS: TEST 13 - service_analytics_overview() M3 contract & literal gacha_ prefix verified';
end $$;
commit;

-- ============================================================
-- TEST 14: service_apply_revenuecat (dedup, timestamp ordering, aliases, full lifecycle, transfer, protection)
-- ============================================================
begin;
do $$
declare
    v_u1 uuid := '11111111-1111-4111-8111-111111111111'::uuid;
    v_u2 uuid := '22222222-2222-4222-8222-222222222222'::uuid;
    v_u3 uuid := '33333333-3333-4333-8333-333333333333'::uuid;
    v_res jsonb;
    v_p public.user_profiles%rowtype;
    v_p2 public.user_profiles%rowtype;
begin
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id in (v_u1, v_u2, v_u3);
    delete from public.revenuecat_webhook_events;

    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;

    -- 14a. Backward-compatible 4-arg call
    v_res := public.service_apply_revenuecat(v_u1::text, 'INITIAL_PURCHASE', now() + interval '30 days', 'peelpage.pro.monthly');
    perform pg_temp.assert_true(v_res->>'status' = 'applied', '4-arg service_apply_revenuecat must work');

    -- 14b. Event ID deduplication
    v_res := public.service_apply_revenuecat(v_u1::text, 'RENEWAL', now() + interval '60 days', 'peelpage.pro.monthly', 'rc_evt_001', 2000);
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'first rc_evt_001 must apply');
    v_res := public.service_apply_revenuecat(v_u1::text, 'RENEWAL', now() + interval '90 days', 'peelpage.pro.monthly', 'rc_evt_001', 2000);
    perform pg_temp.assert_true(v_res->>'status' = 'duplicate', 'duplicate rc_evt_001 must return duplicate');

    -- 14c. Out-of-order event timestamp guard (older EXPIRATION at ts=1500 after ts=2000 MUST be ignored as stale!)
    v_res := public.service_apply_revenuecat(v_u1::text, 'EXPIRATION', now() - interval '1 day', 'peelpage.pro.monthly', 'rc_evt_002_old', 1500);
    perform pg_temp.assert_true(v_res->>'status' = 'stale', 'older timestamp event must return stale, got ' || v_res::text);
    select * into v_p from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'subscription', 'stale EXPIRATION must not revoke Pro');

    -- 14d. Alias resolution (unknown primary app_user_id resolved via p_aliases)
    v_res := public.service_apply_revenuecat(
        '$RCAnonymousID:abc123', 'CANCELLATION', now() + interval '15 days', 'peelpage.pro.monthly',
        'rc_evt_003_cancel_future', 2500, array[v_u1::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'alias-resolved CANCELLATION must apply');
    select * into v_p from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_p.is_pro = true, 'CANCELLATION with future expiry must retain Pro until expiry');

    -- 14e. BILLING_ISSUE with future grace expiry preserves Pro
    v_res := public.service_apply_revenuecat(
        v_u1::text, 'BILLING_ISSUE', now() + interval '5 days', 'peelpage.pro.monthly',
        'rc_evt_004_billing', 2600
    );
    select * into v_p from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_p.is_pro = true, 'BILLING_ISSUE with future grace period preserves Pro');

    -- 14f. TRANSFER moves subscription from u1 to u2 (without falsely turning subscription into lifetime!)
    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', null, '',
        'rc_evt_005_transfer', 3000, null, array[v_u1::text], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'TRANSFER must succeed');
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = false and v_p.pro_source = 'none', 'TRANSFER must revoke source subscription');
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'subscription' and v_p2.pro_expires_at is not null,
        'TRANSFER must grant subscription (NOT lifetime) to target user');

    -- 14g. SUBSCRIPTION_PAUSED with null/past expiry revokes u2
    v_res := public.service_apply_revenuecat(
        v_u2::text, 'SUBSCRIPTION_PAUSED', now() - interval '1 minute', 'peelpage.pro.monthly',
        'rc_evt_006_paused', 3100
    );
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'SUBSCRIPTION_PAUSED with past expiry revokes Pro');

    -- 14h. Lifetime & active admin_grant protection
    perform public.service_apply_revenuecat(v_u3::text, 'NON_RENEWING_PURCHASE', null, 'peelpage.pro.lifetime', 'rc_evt_007_life', 4000);
    v_res := public.service_apply_revenuecat(v_u3::text, 'EXPIRATION', now() - interval '1 hour', 'peelpage.pro.monthly', 'rc_evt_008_exp', 4100);
    perform pg_temp.assert_true(v_res->>'status' = 'protected_lifetime', 'lifetime must be protected from EXPIRATION');
    select * into v_p from public.user_profiles where id = v_u3;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'lifetime', 'u3 remains lifetime Pro');

    perform public.service_grant_pro(v_u2, 30, 'VIP support grant', 'admin@peelpage.app');
    v_res := public.service_apply_revenuecat(v_u2::text, 'CANCELLATION', now() - interval '1 hour', 'peelpage.pro.monthly', 'rc_evt_009_cancel_admin', 4200);
    perform pg_temp.assert_true(v_res->>'status' = 'protected_admin_grant', 'active admin_grant must be protected from immediate CANCELLATION');
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'admin_grant', 'u2 retains active admin_grant');

    -- 14i. Item 4A: Source-only TRANSFER (transferred_to = NULL) MUST revoke source even if p_app_user_id = '' or = source!
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '20 days', last_rc_event_ms = 0
    where id = v_u1;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat('', 'TRANSFER', null, '', 'rc_evt_4a_src_only', 5000, null, array[v_u1::text], null);
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'source-only TRANSFER (empty app_user_id) must apply, got ' || v_res::text);
    select * into v_p from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_p.is_pro = false and v_p.pro_source = 'none', 'source-only TRANSFER must revoke u1');

    -- Belt-and-suspenders: even if caller passed p_app_user_id = source with p_transferred_to = NULL, still revokes u1!
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '20 days', last_rc_event_ms = 0
    where id = v_u1;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(v_u1::text, 'TRANSFER', null, '', 'rc_evt_4a_src_only_2', 5100, null, array[v_u1::text], null);
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'source-only TRANSFER (p_app_user_id=source) must apply');
    select * into v_p from public.user_profiles where id = v_u1;
    perform pg_temp.assert_true(v_p.is_pro = false and v_p.pro_source = 'none', 'source-only TRANSFER with p_app_user_id=source must revoke u1');

    -- 14j. Item 4B: Stale TRANSFER MUST NOT clone Pro to target user
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '60 days', last_rc_event_ms = 9000
    where id = v_u1;
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u2;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(v_u2::text, 'TRANSFER', null, '', 'rc_evt_4b_stale_transfer', 8000, null, array[v_u1::text], array[v_u2::text]);
    perform pg_temp.assert_true(v_res->>'status' = 'no_change', 'stale TRANSFER must return no_change, got ' || v_res::text);
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p2.is_pro = false, 'stale TRANSFER must keep u1 Pro and u2 free');

    -- 14k. Item 4C: TRANSFER from admin_grant or lifetime MUST NOT clone entitlement to target
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'admin_grant', pro_expires_at = now() + interval '60 days', last_rc_event_ms = 0
    where id = v_u1;
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u2;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(v_u2::text, 'TRANSFER', null, '', 'rc_evt_4c_admin_tr', 9100, null, array[v_u1::text], array[v_u2::text]);
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'admin_grant', 'TRANSFER must preserve u1 admin_grant');
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'TRANSFER must NOT clone u1 admin_grant to u2');

    -- TRANSFER from protected lifetime (no lifetime product_id) must NOT clone lifetime to u2
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'lifetime', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u1;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(v_u2::text, 'TRANSFER', null, '', 'rc_evt_4c_life_tr', 9200, null, array[v_u1::text], array[v_u2::text]);
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'lifetime', 'TRANSFER must preserve u1 lifetime');
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'TRANSFER must NOT clone unrevoked u1 lifetime to u2');

    -- 14l. Item 4D: PRODUCT_CHANGE / RENEWAL / UNCANCELLATION with p_expires_at IS NULL must NEVER promote monthly to lifetime
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '30 days', last_rc_event_ms = 0
    where id = v_u2;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(v_u2::text, 'PRODUCT_CHANGE', null, 'peelpage.pro.monthly', 'rc_evt_4d_pc_null', 9300);
    perform pg_temp.assert_true(v_res->>'status' = 'no_expiry_preserved', 'PRODUCT_CHANGE with NULL expiry must return no_expiry_preserved, got ' || v_res::text);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'subscription' and v_p2.pro_expires_at is not null,
        'PRODUCT_CHANGE with NULL expiry must NOT promote monthly subscription to lifetime');

    v_res := public.service_apply_revenuecat(v_u2::text, 'RENEWAL', null, 'peelpage.pro.monthly', 'rc_evt_4d_ren_null', 9350);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.pro_source = 'subscription' and v_p2.pro_expires_at is not null, 'RENEWAL with NULL expiry must NOT promote to lifetime');

    v_res := public.service_apply_revenuecat(v_u2::text, 'UNCANCELLATION', null, 'peelpage.pro.monthly', 'rc_evt_4d_unc_null', 9360);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.pro_source = 'subscription' and v_p2.pro_expires_at is not null, 'UNCANCELLATION with NULL expiry must NOT promote to lifetime');

    -- 14m. Item 4E: INITIAL_PURCHASE / RENEWAL with shorter expiry must preserve active longer admin_grant so EXPIRATION cannot wipe it
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'admin_grant', pro_expires_at = now() + interval '60 days', last_rc_event_ms = 0
    where id = v_u2;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(v_u2::text, 'INITIAL_PURCHASE', now() + interval '7 days', 'peelpage.pro.weekly', 'rc_evt_4e_init', 9400);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'admin_grant' and v_p2.pro_expires_at > now() + interval '50 days',
        'shorter INITIAL_PURCHASE must keep pro_source=admin_grant and 60d expiry');

    v_res := public.service_apply_revenuecat(v_u2::text, 'EXPIRATION', now() - interval '1 hour', 'peelpage.pro.weekly', 'rc_evt_4e_exp', 9500);
    perform pg_temp.assert_true(v_res->>'status' = 'protected_admin_grant', 'EXPIRATION after shorter sub must protect remaining admin_grant, got ' || v_res::text);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'admin_grant', 'remaining admin_grant must survive sub EXPIRATION');

    -- 14n. Iter 3: TRANSFER from lifetime source with p_product_id='peelpage.pro.lifetime' MUST NOT clone lifetime
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'lifetime', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u1;
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u2;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', null, 'peelpage.pro.lifetime',
        'rc_evt_14n_life_prod', 9600, null, array[v_u1::text], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'no_change', 'lifetime source + lifetime product_id TRANSFER must return no_change, got ' || v_res::text);
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'lifetime', 'u1 lifetime must be preserved');
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'u2 must NOT receive cloned lifetime');

    -- 14o. Iter 3: TRANSFER from lifetime source with future p_expires_at MUST NOT clone subscription
    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', now() + interval '30 days', 'peelpage.pro.monthly',
        'rc_evt_14o_life_exp', 9700, null, array[v_u1::text], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'no_change', 'lifetime source + future expiry TRANSFER must return no_change, got ' || v_res::text);
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'lifetime', 'u1 lifetime must stay preserved');
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'u2 must NOT receive cloned subscription from lifetime source');

    -- 14p. Iter 3: TRANSFER from admin_grant source with lifetime product_id AND with future p_expires_at MUST NOT clone
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'admin_grant', pro_expires_at = now() + interval '60 days', last_rc_event_ms = 0
    where id = v_u1;
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u2;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;

    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', null, 'peelpage.pro.lifetime',
        'rc_evt_14p_admin_life', 9800, null, array[v_u1::text], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'no_change', 'admin_grant source + lifetime product_id TRANSFER must return no_change, got ' || v_res::text);
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'admin_grant', 'u1 admin_grant must stay preserved');
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'u2 must NOT receive cloned lifetime from admin_grant source');

    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', now() + interval '30 days', 'peelpage.pro.monthly',
        'rc_evt_14p_admin_exp', 9850, null, array[v_u1::text], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'no_change', 'admin_grant source + future expiry TRANSFER must return no_change, got ' || v_res::text);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'u2 must NOT receive cloned subscription from admin_grant source');

    -- 14q. Iter 3: Multi-source [u_lifetime, u_sub] + peelpage.pro.lifetime -> u_lifetime kept, u_sub revoked, target NOT granted lifetime
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'lifetime', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u1;
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u2;
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '25 days', last_rc_event_ms = 0
    where id = v_u3;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;

    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', null, 'peelpage.pro.lifetime',
        'rc_evt_14q_multi_life_sub', 9900, null, array[v_u1::text, v_u3::text], array[v_u2::text]
    );
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'lifetime', 'multi-source TRANSFER must preserve u1 lifetime');
    perform pg_temp.assert_true(v_p2.is_pro = false and v_p2.pro_source = 'none', 'multi-source TRANSFER with protected lifetime source must NOT grant target lifetime');
    select * into v_p from public.user_profiles where id = v_u3;
    perform pg_temp.assert_true(v_p.is_pro = false and v_p.pro_source = 'none', 'multi-source TRANSFER must still revoke u3 subscription');

    -- 14r. Iter 3: Anonymous-source ('$RCAnonymousID:anon_life_1') + peelpage.pro.lifetime MUST grant target lifetime cleanly
    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', null, 'peelpage.pro.lifetime',
        'rc_evt_14r_anon_life', 9950, null, array['$RCAnonymousID:anon_life_1'], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'anonymous->registered lifetime TRANSFER must return applied, got ' || v_res::text);
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'lifetime' and v_p2.pro_expires_at is null,
        'anonymous->registered lifetime TRANSFER must grant u2 lifetime Pro');

    -- 14s. Iter 3: Multi-source [u_admin, u_sub] + subscription transfer -> u_admin preserved, u_sub revoked, target receives sub
    reset role;
    update public.user_profiles
    set is_pro = true, pro_source = 'admin_grant', pro_expires_at = now() + interval '60 days', last_rc_event_ms = 0
    where id = v_u1;
    update public.user_profiles
    set is_pro = false, pro_source = 'none', pro_expires_at = null, last_rc_event_ms = 0
    where id = v_u2;
    update public.user_profiles
    set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '25 days', last_rc_event_ms = 0
    where id = v_u3;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;

    v_res := public.service_apply_revenuecat(
        v_u2::text, 'TRANSFER', null, '',
        'rc_evt_14s_multi_admin_sub', 9980, null, array[v_u1::text, v_u3::text], array[v_u2::text]
    );
    perform pg_temp.assert_true(v_res->>'status' = 'applied', 'multi-source [admin_grant, sub] TRANSFER must apply');
    select * into v_p from public.user_profiles where id = v_u1;
    select * into v_p2 from public.user_profiles where id = v_u2;
    perform pg_temp.assert_true(v_p.is_pro = true and v_p.pro_source = 'admin_grant', 'multi-source TRANSFER must preserve u1 admin_grant');
    perform pg_temp.assert_true(v_p2.is_pro = true and v_p2.pro_source = 'subscription' and v_p2.pro_expires_at is not null,
        'multi-source [admin_grant, sub] TRANSFER must transfer revoked u3 subscription to u2');
    select * into v_p from public.user_profiles where id = v_u3;
    perform pg_temp.assert_true(v_p.is_pro = false and v_p.pro_source = 'none', 'multi-source TRANSFER must revoke u3 subscription');

    reset role;
    raise notice 'PASS: TEST 14 - service_apply_revenuecat dedup, timestamp guard, aliases, transfer & billing integrity (4A-4E + 14n-14s)';
end $$;
commit;

-- 0014 integration: both app clients use the same quota, voucher and pity state.
begin;
do $$
declare
    uid uuid := '77777777-7777-4777-8777-777777777777';
    today text := to_char(now() at time zone 'UTC','YYYY-MM-DD');
    res jsonb;
    before_pull int;
begin
    insert into auth.users (id, raw_user_meta_data) values (uid, '{}'::jsonb);
    update public.user_profiles set is_pro=true, pro_source='subscription',
        pro_expires_at=now()+interval '3 days', fish_balance=100 where id=uid;
    insert into public.user_gacha_pity(user_id,consecutive_duplicates) values(uid,9);
    insert into public.user_items(user_id,item_id,quantity) values(uid,'item_gacha_voucher',1);
    perform pg_temp.set_jwt('authenticated',uid);
    set local role authenticated;
    res := public.claim_journal_reward(today,'entry_first',0,'quick_checkin');
    perform pg_temp.assert_true((res->>'fish_balance')::int = 113,'Pro 1.25x check-in grants 13, got ' || (res->>'fish_balance'));
    res := public.claim_journal_reward(today,'entry_full',0,'full_journal');
    perform pg_temp.assert_true((res->>'fish_balance')::int = 138,'full entry tops up Pro check-in by 25 to 138, got ' || (res->>'fish_balance'));
    for i in 1..6 loop
        res := public.claim_journal_reward(today,'extra_' || i,0);
    end loop;
    before_pull := (res->>'fish_balance')::int;
    perform pg_temp.assert_true(before_pull = 175,'combined daily Pro cap is 75, got ' || before_pull);
    reset role;
    perform pg_temp.assert_true(
        (select count(*) from public.fish_ledger where user_id = uid and reason_type = 'journal_reward' and note = 'capped') >= 1,
        'capped full_journal entries must record a 0-delta ledger row for total_entries achievements'
    );
    perform pg_temp.set_jwt('authenticated',uid);
    set local role authenticated;
    res := public.pull_gacha('test_0014_pro');
    perform pg_temp.assert_true((res->>'pity_triggered')::boolean and not (res->>'is_duplicate')::boolean,
        'tenth pull grants an unowned prize');
    perform pg_temp.assert_true((res->>'fish_balance')::int = before_pull-45,'Pro roll costs 45');
    res := public.pull_gacha('test_0014_voucher',true);
    perform pg_temp.assert_true((res->>'used_voucher')::boolean,'voucher used');
    res := public.pull_gacha('test_0014_voucher',true);
    perform pg_temp.assert_true(res->>'status' = 'replay','voucher replay succeeds without charging again');
    reset role;
    raise notice 'PASS: TEST 15 - Shared daily quota, Pro pricing, pity and voucher replay';
end $$;
rollback;

begin;
do $$
declare
    u uuid := '11111111-1111-4111-8111-111111111111';
    u2 uuid := '22222222-2222-4222-8222-222222222222';
    a text := 'android:' || repeat('a',64);
    b text := 'ios:' || repeat('b',64);
    expiry timestamptz := now() + interval '7 days';
begin
    perform pg_temp.assert_true(not has_function_privilege('authenticated',
      'public.service_record_store_purchase(uuid,text,text,boolean,timestamptz,timestamptz)', 'execute'), 'store writer is privileged');
    update public.user_profiles set is_pro=false,pro_source='none',pro_expires_at=null where id=u;
    perform pg_temp.set_jwt('service_role',null);
    set local role service_role;
    perform public.service_record_store_purchase(u,a,'peelpage.pro.weekly',true,expiry,now());
    perform public.service_record_store_purchase(u,b,'peelpage.pro.lifetime',true,null,now());
    perform pg_temp.assert_true((select pro_source='lifetime' from public.user_profiles where id=u),'lifetime takes priority');
    begin
        perform public.service_record_store_purchase(u2,b,'peelpage.pro.lifetime',true,null,now());
        raise exception 'receipt assigned twice';
    exception when raise_exception then
        if sqlerrm <> 'RECEIPT_MISMATCH' then raise; end if;
    end;
    perform public.service_record_store_purchase(u,b,'peelpage.pro.lifetime',false,null,now()+interval '1 second');
    perform public.service_record_store_purchase(u,b,'peelpage.pro.lifetime',true,null,now());
    perform pg_temp.assert_true((select pro_source='subscription' and pro_expires_at=expiry from public.user_profiles where id=u),'refund keeps other subscription, stale replay ignored');
    perform public.service_record_store_purchase(u,a,'peelpage.pro.weekly',false,null,now()+interval '2 seconds');
    perform pg_temp.assert_true((select not is_pro from public.user_profiles where id=u),'refund last order');
    reset role;
    update public.user_profiles set is_pro=true,pro_source='admin_grant',pro_expires_at=null where id=u;
    perform public.service_record_store_purchase(u,a,'peelpage.pro.weekly',false,null,now()+interval '3 seconds');
    perform pg_temp.assert_true((select is_pro and pro_source='admin_grant' from public.user_profiles where id=u),'preserve gift');
    raise notice 'PASS: TEST 16 - Store ownership, refund, replay and grants';
end $$;
rollback;

-- ============================================================
-- TEST 17: Pre-release P0/P1 Fixes (level gifts, aliases/merge, starter clawback, RTDN/ASSN, ad_reports, Apple tokens)
-- ============================================================
begin;
do $$
declare
    v_anon uuid := '88888888-8888-4888-8888-888888888881'::uuid;
    v_primary uuid := '88888888-8888-4888-8888-888888888882'::uuid;
    v_other uuid := '88888888-8888-4888-8888-888888888883'::uuid;
    v_today text := to_char(now() at time zone 'UTC', 'YYYY-MM-DD');
    v_r_pro text := 'android:' || repeat('1', 64);
    v_r_starter1 text := 'android:' || repeat('2', 64);
    v_r_starter2 text := 'ios:' || repeat('3', 64);
    v_r_del text := 'ios:' || repeat('4', 64);
    v_res jsonb;
    v_err text;
    v_bal integer;
    v_qty integer;
    v_i integer;
    v_pack_id uuid := 'a1000000-0000-4000-8000-000000000002'::uuid;
begin
    insert into auth.users (id, raw_user_meta_data) values
        (v_anon, '{"locale":"en"}'::jsonb),
        (v_primary, '{"locale":"en"}'::jsonb),
        (v_other, '{"locale":"en"}'::jsonb)
    on conflict (id) do nothing;

    -- 17a. Penguin level gift XP verification + mutual exclusion between RPCs
    perform pg_temp.set_jwt('authenticated', v_anon);
    set local role authenticated;
    v_err := '';
    begin
        perform public.claim_penguin_level_gift(2, false, 'lvl_gift_2');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'LEVEL_NOT_REACHED', 'claim_penguin_level_gift must reject level > server XP level, got ' || v_err);

    v_err := '';
    begin
        perform public.claim_reward('penguin_level_gift_double', 'lv_2', 'lvl_gift_2_dbl');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'LEVEL_NOT_REACHED', 'claim_reward(penguin_level_gift_double) must reject level > server XP level, got ' || v_err);

    -- Save XP=65 (level 3: 25 for lv2, +40 for lv3)
    perform public.save_penguin_state('{"name":"Pip","affectionXP":65,"adoptedAt":"2026-12-01T00:00:00Z"}'::jsonb);
    v_res := public.claim_penguin_level_gift(2, true, 'lvl_gift_2_ok');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed' and (v_res->>'delta')::int = 30, 'lv2 doubled gift must grant 30, got ' || v_res::text);

    -- Same level via claim_reward must replay (mutual exclusion)
    v_res := public.claim_reward('penguin_level_gift', 'lv_2', 'lvl_gift_2_via_claim_reward');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'lv2 via claim_reward must replay after claim_penguin_level_gift');

    -- Level 3 via claim_reward succeeds and blocks claim_penguin_level_gift
    v_res := public.claim_reward('penguin_level_gift', 'lv_3', 'lvl_gift_3_via_claim_reward');
    perform pg_temp.assert_true(v_res->>'status' = 'claimed' and (v_res->>'delta')::int = 15, 'lv3 standard gift must grant 15, got ' || v_res::text);
    v_res := public.claim_penguin_level_gift(3, true, 'lvl_gift_3_double_retry');
    perform pg_temp.assert_true(v_res->>'status' = 'replay' and (v_res->>'delta')::int = 0, 'lv3 double must replay after standard claim');

    -- 17b. Adventure return seed parity (free: 10..20, Pro: 20..30)
    v_res := public.claim_reward('adventure_return', 'trip_a:seed:0', 'adv_seed_free_0');
    perform pg_temp.assert_true((v_res->>'delta')::int = 10, 'free adventure seed 0 must grant 10, got ' || v_res::text);
    v_res := public.claim_reward('adventure_return', 'trip_b:seed:10', 'adv_seed_free_10');
    perform pg_temp.assert_true((v_res->>'delta')::int = 20, 'free adventure seed 10 must grant 20, got ' || v_res::text);

    -- 17c. Guest -> Linked account merge & alias resolution
    reset role;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    perform public.service_record_store_purchase(v_anon, v_r_pro, 'peelpage.pro.annual', true, now() + interval '30 days', now());
    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_anon, v_pack_id, 'fish_regular', 300) on conflict do nothing;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_anon, 'food_cocoa', 3), (v_anon, 'item_streak_freeze', 2)
    on conflict (user_id, item_id) do update set quantity = excluded.quantity;
    insert into public.user_items (user_id, item_id, quantity)
    values (v_primary, 'food_cocoa', 2), (v_primary, 'item_streak_freeze', 1)
    on conflict (user_id, item_id) do update set quantity = excluded.quantity;

    v_res := public.service_link_anonymous_account(v_anon, v_primary);
    perform pg_temp.assert_true(v_res->>'status' = 'linked' and (v_res->>'moved_receipts')::int = 1,
        'service_link_anonymous_account must move receipt, got ' || v_res::text);
    perform pg_temp.assert_true(public.service_resolve_canonical_user(v_anon) = v_primary, 'canonical user of alias must resolve to primary');
    perform pg_temp.assert_true((select is_pro and pro_source = 'subscription' from public.user_profiles where id = v_primary), 'primary must receive Pro from merged receipt');
    perform pg_temp.assert_true((select fish_balance from public.user_profiles where id = v_anon) = 0, 'alias fish balance must be zeroed after merge');
    -- Primary balance should equal anon pre-merge balance (50 welcome + 30 + 15 + 10 + 20 = 125), NOT double-welcome 175
    select fish_balance into v_bal from public.user_profiles where id = v_primary;
    perform pg_temp.assert_true(v_bal = 125, 'primary fish after fresh merge must be 125 (no double welcome bonus), got ' || v_bal);
    select quantity into v_qty from public.user_items where user_id = v_primary and item_id = 'food_cocoa';
    perform pg_temp.assert_true(v_qty = 5, 'stackable food_cocoa must sum 2 + 3 = 5, got ' || v_qty);
    select quantity into v_qty from public.user_items where user_id = v_primary and item_id = 'item_streak_freeze';
    perform pg_temp.assert_true(v_qty = 2, 'capped item_streak_freeze must respect max_owned=2, got ' || v_qty);

    -- Alias-based receipt update resolves to primary cleanly
    v_res := public.service_record_store_purchase(v_anon, v_r_pro, 'peelpage.pro.annual', true, now() + interval '60 days', now() + interval '1 second');
    perform pg_temp.assert_true(v_res->>'status' = 'synced', 'renewal under alias uid must resolve to primary');

    -- RLS: primary can read own linked aliases; other user cannot
    reset role;
    perform pg_temp.set_jwt('authenticated', v_primary);
    set local role authenticated;
    perform pg_temp.assert_true((select count(*) from public.user_linked_account_aliases) = 1, 'primary must see 1 linked alias via RLS');
    perform pg_temp.set_jwt('authenticated', v_other);
    perform pg_temp.assert_true((select count(*) from public.user_linked_account_aliases) = 0, 'unrelated user must see 0 aliases via RLS');

    -- 17d. Starter pack grant + refund clawback (case 1: beret NOT independently bought -> removed)
    reset role;
    perform pg_temp.set_jwt('service_role', null);
    set local role service_role;
    update public.user_profiles set fish_balance = 100 where id = v_other;
    v_res := public.service_record_starter_pack_purchase(v_other, v_r_starter1, true, now());
    perform pg_temp.assert_true(v_res->>'status' = 'synced' and (v_res->>'fish_balance')::int = 250, 'starter pack grants +150 fish');
    perform pg_temp.assert_true(exists (select 1 from public.user_items where user_id = v_other and item_id = 'outfit_head_beret'), 'starter pack grants beret');
    v_res := public.service_record_starter_pack_purchase(v_other, v_r_starter1, false, now() + interval '1 second');
    perform pg_temp.assert_true(v_res->>'status' = 'deactivated' and (v_res->>'reclaimed_fish')::int = 150 and (v_res->>'fish_balance')::int = 100,
        'starter pack refund via record RPC must reclaim 150 fish, got ' || v_res::text);
    perform pg_temp.assert_true(not exists (select 1 from public.user_items where user_id = v_other and item_id = 'outfit_head_beret'),
        'starter pack refund must remove beret when not independently purchased');

    -- Case 2: beret independently bought in item_purchase_log -> preserved on refund via service_deactivate_store_receipt!
    update public.user_profiles set fish_balance = 200 where id = v_primary;
    insert into public.item_purchase_log (idempotency_key, user_id, item_id, quantity, paid_fish, acquired_via)
    values ('bought_beret_independently', v_primary, 'outfit_head_beret', 1, 80, 'fish_regular');
    insert into public.user_items (user_id, item_id, quantity)
    values (v_primary, 'outfit_head_beret', 1) on conflict do nothing;
    v_res := public.service_record_starter_pack_purchase(v_primary, v_r_starter2, true, now());
    perform pg_temp.assert_true(v_res->>'status' = 'synced' and (v_res->>'fish_balance')::int = 350, 'primary starter pack synced');
    v_res := public.service_deactivate_store_receipt(v_r_starter2, now() + interval '2 seconds');
    perform pg_temp.assert_true(v_res->>'status' = 'deactivated' and (v_res->>'reclaimed_fish')::int = 150, 'deactivate starter receipt reclaims 150 fish');
    perform pg_temp.assert_true(exists (select 1 from public.user_items where user_id = v_primary and item_id = 'outfit_head_beret'),
        'starter pack refund must preserve independently purchased beret');

    -- 17e. Non-swallowing RTDN & Apple ASSN V2 dedup + owner lookup
    perform pg_temp.assert_true((public.service_check_rtdn_event('rtdn_msg_1')->>'status') = 'new', 'new RTDN msg is new');
    perform public.service_record_rtdn_event('rtdn_msg_1', 'SUB', v_r_pro, 'peelpage.pro.annual', 1735459200000::bigint, 'synced');
    perform pg_temp.assert_true((public.service_check_rtdn_event('rtdn_msg_1')->>'status') = 'duplicate', 'recorded RTDN msg is duplicate');
    perform pg_temp.assert_true((public.service_check_apple_notification('apple_uuid_1')->>'status') = 'new', 'new Apple notif is new');
    perform public.service_record_apple_notification('apple_uuid_1', 'DID_RENEW', null, v_r_pro, 'peelpage.pro.annual', 'Production', 'synced');
    perform pg_temp.assert_true((public.service_check_apple_notification('apple_uuid_1')->>'status') = 'duplicate', 'recorded Apple notif is duplicate');
    perform pg_temp.assert_true((public.service_lookup_store_receipt_owner(v_r_pro)->>'user_id')::uuid = v_primary, 'receipt owner lookup resolves canonical primary');

    -- 17f. Post-deletion re-bind of unlinked receipt
    perform public.service_record_store_purchase(v_other, v_r_del, 'peelpage.pro.lifetime', true, null, now());
    perform public.service_prepare_account_deletion(v_other);
    perform pg_temp.assert_true((select user_id is null and not active from public.verified_store_purchases where receipt_key = v_r_del), 'deletion unlinks receipt');
    v_res := public.service_record_store_purchase(v_primary, v_r_del, 'peelpage.pro.lifetime', true, null, now() + interval '5 seconds');
    perform pg_temp.assert_true(v_res->>'status' = 'synced', 'active re-bind after account deletion must succeed, got ' || v_res::text);

    -- 17g. Apple token store & one-time consume
    perform public.service_store_apple_refresh_token(v_primary, 'apple_refresh_token_secret_123');
    perform pg_temp.assert_true((public.service_consume_apple_refresh_token(v_primary)->>'refresh_token') = 'apple_refresh_token_secret_123', 'first consume returns token');
    perform pg_temp.assert_true((public.service_consume_apple_refresh_token(v_primary)->>'refresh_token') is null, 'second consume returns null');

    -- 17h. report_inappropriate_ad & 10/day rate limit
    reset role;
    perform pg_temp.set_jwt('authenticated', v_primary);
    set local role authenticated;
    for v_i in 1..10 loop
        v_res := public.report_inappropriate_ad('android', 'AdMob', 'b123', 'interstitial', 'misleading', 'detail ' || v_i, '2.2.3');
        perform pg_temp.assert_true(v_res->>'status' = 'reported', 'ad report ' || v_i || ' must succeed');
    end loop;
    v_err := '';
    begin
        perform public.report_inappropriate_ad('android', 'AdMob', 'b123', 'interstitial', 'misleading', 'detail 11', '2.2.3');
    exception when others then v_err := sqlerrm; end;
    perform pg_temp.assert_true(v_err = 'RATE_LIMITED', '11th ad report within 24h must raise RATE_LIMITED, got ' || v_err);

    reset role;
    raise notice 'PASS: TEST 17 - P0/P1 fixes (level gifts, aliases/merge, starter clawback, RTDN/ASSN, deletion re-bind, ad_reports, Apple revoke)';
end $$;
rollback;
