-- PeelPage Scheduled Availability Windows (templates & shop_items) + Sticker Asset URL Compatibility
-- 1. Exposes generated `sticker_items.asset_url` so existing Android v2.2.3 clients render remote R2 stickers without an app release.
-- 2. Adds optional `available_from` / `available_until` schedule windows + RLS/RPC guards to `templates` and `shop_items` for zero-touch seasonal launches.

-- ============================================================
-- 1. Backwards-compatible generated asset_url on sticker_items
-- ============================================================
alter table public.sticker_items
    add column if not exists asset_url text generated always as (
        coalesce(nullif(btrim(image_url), ''), nullif(btrim(thumbnail_url), ''))
    ) stored;

-- ============================================================
-- 2. Scheduled availability windows on templates
-- ============================================================
alter table public.templates
    add column if not exists available_from timestamptz,
    add column if not exists available_until timestamptz;

alter table public.templates
    drop constraint if exists templates_availability_window_check;
alter table public.templates
    add constraint templates_availability_window_check
    check (available_until is null or available_from is null or available_until > available_from);

drop policy if exists templates_read on public.templates;
create policy templates_read on public.templates
    for select to anon, authenticated
    using (
        is_active = true
        and (available_from is null or available_from <= now())
        and (available_until is null or available_until >= now())
    );

-- ============================================================
-- 3. Scheduled availability windows on shop_items + purchase_item guard
-- ============================================================
alter table public.shop_items
    add column if not exists available_from timestamptz,
    add column if not exists available_until timestamptz;

alter table public.shop_items
    drop constraint if exists shop_items_availability_window_check;
alter table public.shop_items
    add constraint shop_items_availability_window_check
    check (available_until is null or available_from is null or available_until > available_from);

drop policy if exists shop_items_read_available on public.shop_items;
create policy shop_items_read_available on public.shop_items
    for select to anon, authenticated
    using (
        (
            is_available = true
            and (available_from is null or available_from <= now())
            and (available_until is null or available_until >= now())
        )
        or left(id, 6) = 'gacha_'
        or id = 'pro_monthly_gift_item'
    );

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

notify pgrst, 'reload schema';
