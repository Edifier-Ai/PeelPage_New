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
