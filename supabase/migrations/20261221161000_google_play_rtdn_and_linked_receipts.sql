-- Google Play RTDN deduplication and linked/voided receipt deactivation.
create table if not exists public.google_play_rtdn_events (
    message_id text primary key,
    notification_type text not null,
    receipt_key text,
    product_id text,
    event_time_ms bigint,
    status text not null,
    processed_at timestamptz not null default now()
);
create index if not exists google_play_rtdn_receipt_idx
    on public.google_play_rtdn_events(receipt_key);
alter table public.google_play_rtdn_events enable row level security;
revoke all on public.google_play_rtdn_events from public, anon, authenticated;

create or replace function public.service_record_rtdn_event(
    p_message_id text,
    p_notification_type text,
    p_receipt_key text,
    p_product_id text,
    p_event_time_ms bigint,
    p_status text
) returns jsonb language plpgsql security definer set search_path = pg_catalog, public as $$
begin
    perform public.assert_service_role();
    if p_message_id is null or length(trim(p_message_id)) = 0
       or p_notification_type is null or length(trim(p_notification_type)) = 0
       or p_status is null or length(trim(p_status)) = 0 then
        raise exception 'INVALID_RTDN_EVENT';
    end if;

    insert into public.google_play_rtdn_events
        (message_id, notification_type, receipt_key, product_id, event_time_ms, status)
    values (
        trim(p_message_id),
        trim(p_notification_type),
        nullif(trim(coalesce(p_receipt_key, '')), ''),
        nullif(trim(coalesce(p_product_id, '')), ''),
        p_event_time_ms,
        trim(p_status)
    )
    on conflict (message_id) do nothing;

    if not found then
        return jsonb_build_object('status', 'duplicate');
    end if;
    return jsonb_build_object('status', 'recorded');
end;
$$;
revoke all on function public.service_record_rtdn_event(text,text,text,text,bigint,text) from public, anon, authenticated;
grant execute on function public.service_record_rtdn_event(text,text,text,text,bigint,text) to service_role;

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

    select * into strict profile from public.user_profiles
    where id = target.user_id
    for update;

    update public.verified_store_purchases
    set active = false,
        checked_at = p_checked_at
    where receipt_key = p_receipt_key;

    select * into best from public.verified_store_purchases
    where user_id = target.user_id and active and (expires_at is null or expires_at > now())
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
