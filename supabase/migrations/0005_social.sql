-- PeelPage Social (D1: Friends, Daily Greetings, Cottage Visits; D5: Gift Sticker Pack).
-- Strictly NO journal text, photos, or moods are stored or exposed here.
-- D3 (couple/partner) and D4 (public UGC gallery) are intentionally omitted.

-- ============================================================
-- 1. Tables: friendships, daily_greetings, sticker_pack_gifts
-- ============================================================
create table if not exists public.friendships (
    id uuid primary key default gen_random_uuid(),
    user_low uuid not null references public.user_profiles(id) on delete cascade,
    user_high uuid not null references public.user_profiles(id) on delete cascade,
    requester_id uuid not null references public.user_profiles(id) on delete cascade,
    status text not null check (status in ('pending', 'accepted', 'blocked')),
    blocked_by uuid references public.user_profiles(id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (user_low < user_high),
    unique (user_low, user_high)
);

create index if not exists idx_friendships_low on public.friendships(user_low, status);
create index if not exists idx_friendships_high on public.friendships(user_high, status);

drop trigger if exists friendships_touch on public.friendships;
create trigger friendships_touch before update on public.friendships
for each row execute function public.touch_updated_at();

create table if not exists public.daily_greetings (
    id uuid primary key default gen_random_uuid(),
    sender_id uuid not null references public.user_profiles(id) on delete cascade,
    recipient_id uuid not null references public.user_profiles(id) on delete cascade,
    day_key text not null,
    created_at timestamptz not null default now(),
    check (sender_id <> recipient_id),
    unique (sender_id, recipient_id, day_key)
);

create index if not exists idx_daily_greetings_sender_day on public.daily_greetings(sender_id, day_key);
create index if not exists idx_daily_greetings_recipient_day on public.daily_greetings(recipient_id, day_key);

create table if not exists public.sticker_pack_gifts (
    id uuid primary key default gen_random_uuid(),
    sender_id uuid not null references public.user_profiles(id) on delete cascade,
    recipient_id uuid not null references public.user_profiles(id) on delete cascade,
    pack_id uuid not null references public.sticker_packs(id) on delete restrict,
    paid_fish integer not null default 0 check (paid_fish >= 0),
    idempotency_key text unique not null,
    created_at timestamptz not null default now(),
    check (sender_id <> recipient_id)
);

create index if not exists idx_sticker_pack_gifts_recipient on public.sticker_pack_gifts(recipient_id, created_at desc);

-- ============================================================
-- 2. Public penguin subset helper (privacy-safe)
-- ============================================================
create or replace function public.public_penguin_subset(p_state jsonb)
returns jsonb
language sql
immutable
as $$
    select jsonb_build_object(
        'name', coalesce(nullif(p_state->>'name', ''), 'Pip'),
        'outfit', coalesce(case when jsonb_typeof(p_state->'outfit') = 'object' then p_state->'outfit' else '{}'::jsonb end, '{}'::jsonb),
        'mood', coalesce(nullif(p_state->>'mood', ''), 'calm'),
        'affectionXP', coalesce((p_state->>'affectionXP')::int, 0),
        'room', coalesce(case when jsonb_typeof(p_state->'room') = 'object' then p_state->'room' else '{}'::jsonb end, '{}'::jsonb)
    );
$$;

-- ============================================================
-- 3. Social RPCs
-- ============================================================
create or replace function public.friend_request(
    p_display_code text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_code text := upper(trim(coalesce(p_display_code, '')));
    v_target uuid;
    v_low uuid;
    v_high uuid;
    v_existing public.friendships%rowtype;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if v_code = '' then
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

    insert into public.friendships (user_low, user_high, requester_id, status)
    values (v_low, v_high, v_me, 'pending');

    return jsonb_build_object('status', 'pending', 'friend_id', v_target);
end;
$$;

create or replace function public.friend_respond(
    p_friend_id uuid,
    p_accept boolean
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

    if not found or v_existing.status <> 'pending' then
        raise exception 'REQUEST_NOT_FOUND';
    end if;

    if v_existing.requester_id = v_me then
        raise exception 'CANNOT_RESPOND_OWN_REQUEST';
    end if;

    if coalesce(p_accept, false) then
        update public.friendships
        set status = 'accepted'
        where id = v_existing.id;
        return jsonb_build_object('status', 'accepted', 'friend_id', p_friend_id);
    else
        delete from public.friendships where id = v_existing.id;
        return jsonb_build_object('status', 'declined', 'friend_id', p_friend_id);
    end if;
end;
$$;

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
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    delete from public.friendships
    where user_low = v_low
      and user_high = v_high
      and (status in ('pending', 'accepted') or blocked_by = v_me);

    return jsonb_build_object('status', 'removed', 'friend_id', p_friend_id);
end;
$$;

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
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if p_friend_id is null or p_friend_id = v_me then
        raise exception 'INVALID_FRIEND';
    end if;

    v_low := least(v_me, p_friend_id);
    v_high := greatest(v_me, p_friend_id);

    insert into public.friendships (user_low, user_high, requester_id, status, blocked_by)
    values (v_low, v_high, v_me, 'blocked', v_me)
    on conflict (user_low, user_high) do update
    set status = 'blocked',
        blocked_by = v_me;

    return jsonb_build_object('status', 'blocked', 'friend_id', p_friend_id);
end;
$$;

create or replace function public.list_friends()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid := auth.uid();
    v_day text := to_char(now() at time zone 'utc', 'YYYY-MM-DD');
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

    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'display_code', p.display_code,
        'penguin', public.public_penguin_subset(p.penguin_state),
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
    v_profile public.user_profiles%rowtype;
    v_low uuid;
    v_high uuid;
    v_day text := to_char(now() at time zone 'utc', 'YYYY-MM-DD');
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

    select * into v_profile from public.user_profiles where id = v_me for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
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

    select coalesce(sum(delta), 0) into v_earned
    from public.fish_ledger
    where user_id = v_me
      and reason_type = 'friend_greeting'
      and delta > 0
      and created_at >= date_trunc('day', now() at time zone 'utc');

    insert into public.daily_greetings (sender_id, recipient_id, day_key)
    values (v_me, p_friend_id, v_day);

    v_room := greatest(0, v_cap - v_earned);
    v_fish := least(v_amount, v_room);

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_me, v_fish, 'friend_greeting', p_idempotency_key, p_friend_id::text || ':' || v_day, null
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
    v_code text := upper(trim(coalesce(p_friend_display_code, '')));
    v_profile public.user_profiles%rowtype;
    v_recipient public.user_profiles%rowtype;
    v_pack public.sticker_packs%rowtype;
    v_low uuid;
    v_high uuid;
    v_is_pro_active boolean;
    v_final_price integer;
    v_new_balance integer;
begin
    if v_me is null then
        raise exception 'UNAUTHORIZED';
    end if;

    if v_code = '' then
        raise exception 'INVALID_DISPLAY_CODE';
    end if;

    select * into v_profile from public.user_profiles where id = v_me for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.sticker_pack_gifts where idempotency_key = p_idempotency_key)
       or exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_recipient
    from public.user_profiles
    where upper(display_code) = v_code;

    if not found then
        raise exception 'FRIEND_NOT_FOUND';
    end if;

    if v_recipient.id = v_me then
        raise exception 'CANNOT_GIFT_SELF';
    end if;

    v_low := least(v_me, v_recipient.id);
    v_high := greatest(v_me, v_recipient.id);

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

    v_final_price := case when v_is_pro_active then v_pack.pro_price_fish else v_pack.regular_price_fish end;

    if v_final_price > 0 then
        v_new_balance := public.apply_fish_delta(
            v_me, -v_final_price, 'gift_sticker_pack', p_idempotency_key, p_pack_id::text, 'gift:' || v_recipient.display_code
        );
    else
        v_new_balance := v_profile.fish_balance;
    end if;

    insert into public.user_inventory (user_id, pack_id, acquired_via, paid_fish)
    values (v_recipient.id, p_pack_id, 'friend_gift', v_final_price)
    on conflict (user_id, pack_id) do nothing;

    insert into public.sticker_pack_gifts (sender_id, recipient_id, pack_id, paid_fish, idempotency_key)
    values (v_me, v_recipient.id, p_pack_id, v_final_price, p_idempotency_key);

    return jsonb_build_object(
        'status', 'gifted',
        'paid_fish', v_final_price,
        'fish_balance', v_new_balance,
        'recipient_display_code', v_recipient.display_code
    );
end;
$$;

-- ============================================================
-- 4. RLS & Permissions
-- ============================================================
alter table public.friendships enable row level security;
alter table public.daily_greetings enable row level security;
alter table public.sticker_pack_gifts enable row level security;

drop policy if exists friendships_select_own on public.friendships;
create policy friendships_select_own on public.friendships
for select to authenticated
using (user_low = auth.uid() or user_high = auth.uid());

drop policy if exists daily_greetings_select_own on public.daily_greetings;
create policy daily_greetings_select_own on public.daily_greetings
for select to authenticated
using (sender_id = auth.uid() or recipient_id = auth.uid());

drop policy if exists sticker_pack_gifts_select_own on public.sticker_pack_gifts;
create policy sticker_pack_gifts_select_own on public.sticker_pack_gifts
for select to authenticated
using (sender_id = auth.uid() or recipient_id = auth.uid());

grant select on public.friendships, public.daily_greetings, public.sticker_pack_gifts to authenticated;

revoke all on function public.public_penguin_subset(jsonb) from public, anon, authenticated;
revoke all on function public.friend_request(text) from public, anon, authenticated;
revoke all on function public.friend_respond(uuid, boolean) from public, anon, authenticated;
revoke all on function public.friend_remove(uuid) from public, anon, authenticated;
revoke all on function public.friend_block(uuid) from public, anon, authenticated;
revoke all on function public.list_friends() from public, anon, authenticated;
revoke all on function public.friend_greet(uuid, text) from public, anon, authenticated;
revoke all on function public.gift_sticker_pack(text, uuid, text) from public, anon, authenticated;

grant execute on function public.friend_request(text) to authenticated;
grant execute on function public.friend_respond(uuid, boolean) to authenticated;
grant execute on function public.friend_remove(uuid) to authenticated;
grant execute on function public.friend_block(uuid) to authenticated;
grant execute on function public.list_friends() to authenticated;
grant execute on function public.friend_greet(uuid, text) to authenticated;
grant execute on function public.gift_sticker_pack(text, uuid, text) to authenticated;
