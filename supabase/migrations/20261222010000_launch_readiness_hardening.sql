-- Google Play launch readiness: account deletion FK safety, starter pack server grant,
-- remote client ops controls, and friend content reporting.

-- 1. Preserve compliance audit logs and pseudonymized store receipt hashes upon account deletion.
alter table public.admin_audit_logs
    drop constraint if exists admin_audit_logs_target_user_id_fkey;
alter table public.admin_audit_logs
    add constraint admin_audit_logs_target_user_id_fkey
    foreign key (target_user_id) references public.user_profiles(id) on delete set null;

alter table public.verified_store_purchases
    alter column user_id drop not null;
alter table public.verified_store_purchases
    drop constraint if exists verified_store_purchases_user_id_fkey;
alter table public.verified_store_purchases
    add constraint verified_store_purchases_user_id_fkey
    foreign key (user_id) references public.user_profiles(id) on delete set null;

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

-- 2. Exclude non-Pro starter pack receipts from Pro entitlement projections and add atomic starter pack grant.
create or replace function public.service_record_store_purchase(
    p_user_id uuid, p_receipt_key text, p_product_id text, p_active boolean,
    p_expires_at timestamptz, p_checked_at timestamptz
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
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
    select * into strict profile from public.user_profiles where id = p_user_id for update;
    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, p_user_id, p_product_id, p_expires_at, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        expires_at = excluded.expires_at, active = excluded.active, checked_at = excluded.checked_at
    where previous.user_id = excluded.user_id and previous.product_id = excluded.product_id
        and previous.checked_at < excluded.checked_at;
    if not found then
        if exists (select 1 from public.verified_store_purchases
                   where receipt_key = p_receipt_key and (user_id is distinct from p_user_id or product_id <> p_product_id)) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object('status','stale');
    end if;

    select * into best from public.verified_store_purchases
    where user_id = p_user_id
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
        where id = p_user_id;
    elsif profile.store_receipt_key is not null then
        update public.user_profiles set is_pro = false, pro_expires_at = null, pro_source = 'none',
            store_receipt_key = null where id = p_user_id;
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
    profile public.user_profiles%rowtype;
    v_idem_key text := 'starter_pack:' || p_user_id::text;
    v_already_granted boolean := false;
    v_new_balance integer;
begin
    perform public.assert_service_role();
    if p_user_id is null
       or p_receipt_key is null or p_receipt_key !~ '^(ios|android|rc):[a-f0-9]{64}$'
       or p_active is null
       or p_checked_at is null or p_checked_at > clock_timestamp() + interval '1 minute' then
        raise exception 'INVALID_STORE_RESPONSE';
    end if;

    select * into strict profile from public.user_profiles where id = p_user_id for update;

    insert into public.verified_store_purchases as previous
        (receipt_key, user_id, product_id, expires_at, active, checked_at)
    values (p_receipt_key, p_user_id, 'peelpage.pack.starter', null, p_active, p_checked_at)
    on conflict (receipt_key) do update set
        active = excluded.active,
        checked_at = excluded.checked_at
    where previous.user_id = excluded.user_id
      and previous.product_id = 'peelpage.pack.starter'
      and previous.checked_at < excluded.checked_at;

    if not found then
        if exists (
            select 1 from public.verified_store_purchases
            where receipt_key = p_receipt_key
              and (user_id is distinct from p_user_id or product_id <> 'peelpage.pack.starter')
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
        return jsonb_build_object(
            'status', 'deactivated',
            'granted', false,
            'fish_balance', profile.fish_balance,
            'product_id', 'peelpage.pack.starter'
        );
    end if;

    select exists(
        select 1 from public.fish_ledger where idempotency_key = v_idem_key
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
        p_user_id,
        150,
        'starter_pack',
        v_idem_key,
        'peelpage.pack.starter',
        'starter_pack'
    );

    insert into public.user_items (user_id, item_id, quantity)
    values (p_user_id, 'outfit_head_beret', 1)
    on conflict (user_id, item_id) do nothing;

    insert into public.user_items (user_id, item_id, quantity)
    values (p_user_id, 'item_gacha_voucher', 1)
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

    if target.user_id is null or target.product_id = 'peelpage.pack.starter' then
        return jsonb_build_object('status', 'deactivated');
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
revoke all on function public.service_deactivate_store_receipt(text,timestamptz) from public, anon, authenticated;
grant execute on function public.service_deactivate_store_receipt(text,timestamptz) to service_role;

-- 3. Remote client ops kill switches, ad frequency caps, version gate, and maintenance controls.
insert into public.app_remote_config (config_key, config_value, description)
values (
    'client_ops_config',
    '{
      "ads_enabled": true,
      "splash_ads_enabled": true,
      "interstitial_ads_enabled": true,
      "rewarded_ads_enabled": true,
      "intro_ad_free_sessions": 3,
      "hot_start_splash_cooldown_seconds": 60,
      "interstitial_cooldown_seconds": 60,
      "interstitial_daily_cap": 12,
      "min_supported_android_version_code": 1,
      "min_supported_ios_build": 1,
      "maintenance_mode": false,
      "maintenance_message_i18n": {
        "en": "PeelPage is undergoing brief maintenance. Your local journal remains safely available on this device.",
        "ja": "PeelPageは現在メンテナンス中です。端末内の日記はそのままご利用いただけます。",
        "ko": "PeelPage가 잠시 점검 중입니다. 기기에 저장된 일기는 안전하게 보관되어 있습니다.",
        "de": "PeelPage wird kurz gewartet. Dein lokales Tagebuch bleibt sicher auf diesem Gerät verfügbar.",
        "fr": "PeelPage est en courte maintenance. Votre journal local reste disponible sur cet appareil.",
        "es": "PeelPage está en breve mantenimiento. Tu diario local sigue disponible de forma segura en este dispositivo.",
        "zh": "PeelPage 正在进行短暂维护，本机手账内容不受影响。"
      }
    }'::jsonb,
    'Remote ad switches, frequency controls, minimum version gate, and maintenance notice'
)
on conflict (config_key) do nothing;

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to anon, authenticated
using (
    config_key in (
        'economy_rules',
        'paywall_config',
        'reward_rules',
        'quest_definitions',
        'achievement_definitions',
        'client_ops_config'
    )
);

-- 4. Lightweight social abuse reporting for friend penguin nicknames.
create table if not exists public.user_reports (
    id uuid primary key default gen_random_uuid(),
    reporter_id uuid references public.user_profiles(id) on delete set null,
    target_user_id uuid references public.user_profiles(id) on delete set null,
    reason text not null default 'inappropriate_name',
    reported_name text,
    created_at timestamptz not null default now()
);
create index if not exists idx_user_reports_target on public.user_reports(target_user_id, created_at desc);
create index if not exists idx_user_reports_reporter on public.user_reports(reporter_id, created_at desc);
alter table public.user_reports enable row level security;
revoke all on public.user_reports from public, anon, authenticated;

create or replace function public.friend_report(
    p_friend_id uuid,
    p_reason text default 'inappropriate_name'
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
declare
    v_me uuid := auth.uid();
    v_reason text := left(coalesce(nullif(trim(p_reason), ''), 'inappropriate_name'), 64);
    v_target_name text;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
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
revoke all on function public.friend_report(uuid,text) from public, anon, authenticated;
grant execute on function public.friend_report(uuid,text) to authenticated;
