-- Only the verifier may record a store response. Do not persist raw receipts.
alter function public.generate_display_code() set search_path = pg_catalog, public;
alter function public.touch_updated_at() set search_path = pg_catalog, public;
alter function public.economy_rules() set search_path = pg_catalog, public;
alter function public.assert_service_role() set search_path = pg_catalog, public;
alter function public.public_penguin_subset(jsonb) set search_path = pg_catalog, public;

create table if not exists public.verified_store_purchases (
    receipt_key text primary key,
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    product_id text not null,
    expires_at timestamptz,
    active boolean not null,
    checked_at timestamptz not null
);
create index if not exists verified_store_user on public.verified_store_purchases(user_id);
alter table public.verified_store_purchases enable row level security;
revoke all on public.verified_store_purchases from public, anon, authenticated;

-- Track which receipt produced the projection so refunds cannot erase unrelated grants.
alter table public.user_profiles add column if not exists store_receipt_key text;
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
        ('peelpage.pro.weekly','peelpage.pro.monthly','peelpage.pro.annual','peelpage.pro.yearly','peelpage.pro.lifetime')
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
                   where receipt_key = p_receipt_key and (user_id <> p_user_id or product_id <> p_product_id)) then
            raise exception 'RECEIPT_MISMATCH';
        end if;
        return jsonb_build_object('status','stale');
    end if;

    select * into best from public.verified_store_purchases
    where user_id = p_user_id and active and (expires_at is null or expires_at > now())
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
-- Retire the unbound status writer. Keep older migrations replayable.
revoke execute on function public.service_sync_pro_status(uuid,boolean,boolean,timestamptz,text) from service_role;
