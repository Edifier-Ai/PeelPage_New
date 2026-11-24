-- PeelPage World: Cottage Decor, Bundles, Adventures, and Seasonal Events.

-- ============================================================
-- 1. Seed world decor & bundle items into shop_items
-- ============================================================
insert into public.shop_items (
    id, kind, title_i18n, description_i18n, asset_key,
    regular_price_fish, pro_price_fish, is_pro_exclusive, is_available,
    stackable, max_owned, sort_order, metadata_json
) values
(
    'decor_wallpaper_aurora', 'decor',
    '{"en":"Aurora Night Wallpaper","zh":"极光夜色壁纸"}'::jsonb,
    '{"en":"Soft pastel ribbons drifting across the cottage walls.","zh":"温柔的粉紫极光流动在小屋墙面上。"}'::jsonb,
    'stk_decor_wallpaper_aurora', 240, 160, false, true, false, 1, 301,
    '{"slot":"wallpaper","theme_tag":"aurora"}'
),
(
    'decor_wallpaper_cozy_wood', 'decor',
    '{"en":"Cozy Cream Paneling","zh":"暖奶油木饰墙"}'::jsonb,
    '{"en":"Warm cream and sage wainscoting for quiet journaling.","zh":"温暖奶油与鼠尾草绿的木质护墙板。"}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 180, 120, false, true, false, 1, 302,
    '{"slot":"wallpaper","theme_tag":"hygge"}'
),
(
    'decor_floor_ice', 'decor',
    '{"en":"Glacier Tile Floor","zh":"冰川浅蓝地板"}'::jsonb,
    '{"en":"Smooth pale glacier tiles that shimmer gently.","zh":"泛着柔光的浅蓝冰川方砖。"}'::jsonb,
    'stk_decor_floor_ice', 140, 90, false, true, false, 1, 303,
    '{"slot":"floor","theme_tag":"aurora"}'
),
(
    'decor_floor_oak', 'decor',
    '{"en":"Honey Oak Floor","zh":"蜂蜜橡木地板"}'::jsonb,
    '{"en":"Toasty oak planks that warm up snowy evenings.","zh":"让雪夜小屋瞬间暖融融的橡木地板。"}'::jsonb,
    'stk_decor_floor_oak', 160, 110, false, true, false, 1, 304,
    '{"slot":"floor","theme_tag":"hygge"}'
),
(
    'decor_window_arch', 'decor',
    '{"en":"Arched Sky Window","zh":"拱形观景窗"}'::jsonb,
    '{"en":"Frames the live sky, aurora, and snowfall outside.","zh":"把窗外的昼夜天光与雪景框成一幅画。"}'::jsonb,
    'stk_decor_window_arch', 220, 150, false, true, false, 1, 305,
    '{"slot":"window","theme_tag":"aurora"}'
),
(
    'decor_window_porthole', 'decor',
    '{"en":"Brass Porthole Window","zh":"黄铜舷窗"}'::jsonb,
    '{"en":"A cozy explorer porthole overlooking Antarctica.","zh":"像极地探险船一样的圆圆黄铜舷窗。"}'::jsonb,
    'stk_decor_window_porthole', 260, 170, false, true, false, 1, 306,
    '{"slot":"window","theme_tag":"hygge"}'
),
(
    'decor_rug_cream', 'decor',
    '{"en":"Woven Cream Rug","zh":"奶油编织地毯"}'::jsonb,
    '{"en":"Soft oval rug right under your penguin''s feet.","zh":"踩上去软绵绵的椭圆编织地毯。"}'::jsonb,
    'stk_decor_rug_cream', 90, 60, false, true, false, 1, 307,
    '{"slot":"rug","theme_tag":"hygge"}'
),
(
    'decor_desk_birch', 'decor',
    '{"en":"Birch Writing Desk","zh":"白桦手账书桌"}'::jsonb,
    '{"en":"A tidy little desk for fountain pens and postcards.","zh":"摆满钢笔和明信片的小巧白桦书桌。"}'::jsonb,
    'stk_decor_desk_birch', 200, 140, false, true, false, 1, 308,
    '{"slot":"desk","theme_tag":"hygge"}'
),
(
    'decor_lamp_warm', 'decor',
    '{"en":"Warm Table Lamp","zh":"暖光小台灯"}'::jsonb,
    '{"en":"Casts a gentle honey glow after sunset.","zh":"天黑后自动点亮温柔的琥珀光晕。"}'::jsonb,
    'stk_decor_lamp_warm', 120, 80, false, true, false, 1, 309,
    '{"slot":"lamp","theme_tag":"aurora"}'
),
(
    'decor_plant_fern', 'decor',
    '{"en":"Potted Frost Fern","zh":"霜叶小蕨盆栽"}'::jsonb,
    '{"en":"A cheerful touch of sage green in the corner.","zh":"给角落增添一抹清新鼠尾草绿。"}'::jsonb,
    'stk_decor_plant_fern', 80, 60, false, true, false, 1, 310,
    '{"slot":"plant","theme_tag":"hygge"}'
),
(
    'decor_shelf_jar', 'decor',
    '{"en":"Mood Jar Display Shelf","zh":"心情罐陈列架"}'::jsonb,
    '{"en":"Showcases miniature mood jars and travel keepsakes.","zh":"把迷你心情罐和南极纪念品摆在墙上。"}'::jsonb,
    'stk_decor_shelf_jar', 520, 360, false, true, false, 1, 311,
    '{"slot":"shelf","theme_tag":"aurora"}'
),
(
    'bundle_aurora_cottage', 'bundle',
    '{"en":"Aurora Cottage Set","zh":"极光小屋主题套装"}'::jsonb,
    '{"en":"Complete set: Aurora Wallpaper, Glacier Floor, Arched Window, Warm Lamp & Shelf.","zh":"整套包含极光壁纸、冰川地板、拱形窗、暖光台灯与陈列架。"}'::jsonb,
    'stk_decor_wallpaper_aurora', 980, 800, false, true, false, 1, 320,
    '{"item_ids":["decor_wallpaper_aurora","decor_floor_ice","decor_window_arch","decor_lamp_warm","decor_shelf_jar"],"theme_tag":"aurora"}'
),
(
    'bundle_woodland_hygge', 'bundle',
    '{"en":"Hygge Cabin Set","zh":"暖木小屋主题套装"}'::jsonb,
    '{"en":"Complete set: Cream Paneling, Honey Oak Floor, Porthole, Cream Rug, Birch Desk & Fern.","zh":"整套包含木饰墙、橡木地板、黄铜舷窗、编织地毯、白桦书桌与小蕨盆栽。"}'::jsonb,
    'stk_decor_wallpaper_cozy_wood', 880, 800, false, true, false, 1, 321,
    '{"item_ids":["decor_wallpaper_cozy_wood","decor_floor_oak","decor_window_porthole","decor_rug_cream","decor_desk_birch","decor_plant_fern"],"theme_tag":"hygge"}'
)
on conflict (id) do update set
    kind = excluded.kind,
    title_i18n = excluded.title_i18n,
    description_i18n = excluded.description_i18n,
    asset_key = excluded.asset_key,
    regular_price_fish = excluded.regular_price_fish,
    pro_price_fish = excluded.pro_price_fish,
    is_pro_exclusive = excluded.is_pro_exclusive,
    is_available = excluded.is_available,
    stackable = excluded.stackable,
    max_owned = excluded.max_owned,
    sort_order = excluded.sort_order,
    metadata_json = excluded.metadata_json;

-- Ensure reward_rules includes adventure_reward alias and seasonal_event
update public.app_remote_config
set config_value = config_value || '{
  "adventure_reward": {"amount": 20, "daily_cap": 60},
  "seasonal_event": {"amount": 20, "daily_cap": 100}
}'::jsonb
where config_key = 'reward_rules';

-- ============================================================
-- 2. Seasonal Events (B9)
-- ============================================================
create table if not exists public.seasonal_events (
    id text primary key,
    slug text not null unique,
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    available_from timestamptz not null,
    available_until timestamptz not null,
    tiers jsonb not null default '[]'::jsonb,
    badge_asset_key text not null default 'stk_ui_event_lantern',
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (available_until > available_from)
);

create index if not exists idx_seasonal_events_window
    on public.seasonal_events(is_active, available_from, available_until);

create trigger seasonal_events_touch before update on public.seasonal_events
for each row execute function public.touch_updated_at();

create table if not exists public.user_event_progress (
    user_id uuid not null references public.user_profiles(id) on delete cascade,
    event_id text not null references public.seasonal_events(id) on delete cascade,
    points integer not null default 0 check (points >= 0),
    claimed_free_tiers integer[] not null default '{}',
    claimed_pro_tiers integer[] not null default '{}',
    updated_at timestamptz not null default now(),
    primary key (user_id, event_id)
);

create trigger user_event_progress_touch before update on public.user_event_progress
for each row execute function public.touch_updated_at();

insert into public.seasonal_events (
    id, slug, title_i18n, description_i18n, available_from, available_until, tiers, badge_asset_key, is_active
) values (
    'evt_aurora_lantern_s1',
    'aurora-lantern',
    '{"en":"Aurora Lantern Festival","zh":"极光灯笼节","ja":"オーロラランタン祭"}'::jsonb,
    '{"en":"Journal daily during the 14-day festival to earn lantern points and cozy cottage rewards.","zh":"在14天极光节期间写手账攒积分，解锁免费与 Pro 专属小屋好礼。"}'::jsonb,
    now() - interval '3 days',
    now() + interval '11 days',
    '[
      {"tier":1,"points_required":20,"free_reward_fish":15,"pro_reward_fish":25},
      {"tier":2,"points_required":50,"free_reward_fish":20,"free_reward_item_id":"decor_lamp_warm","pro_reward_fish":30},
      {"tier":3,"points_required":90,"free_reward_fish":25,"pro_reward_fish":35,"pro_reward_item_id":"decor_window_arch"},
      {"tier":4,"points_required":140,"free_reward_fish":30,"free_reward_item_id":"decor_plant_fern","pro_reward_fish":45},
      {"tier":5,"points_required":200,"free_reward_fish":40,"pro_reward_fish":60,"pro_reward_item_id":"decor_wallpaper_aurora"},
      {"tier":6,"points_required":280,"free_reward_fish":50,"pro_reward_fish":80}
    ]'::jsonb,
    'stk_ui_event_lantern',
    true
)
on conflict (id) do nothing;

-- ============================================================
-- 3. RPC: claim_event_tier
-- ============================================================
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
    v_profile public.user_profiles%rowtype;
    v_event public.seasonal_events%rowtype;
    v_progress public.user_event_progress%rowtype;
    v_tier_obj jsonb;
    v_points_req integer;
    v_fish integer := 0;
    v_item_id text;
    v_is_pro boolean;
    v_balance integer;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_track not in ('free', 'pro') or p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'INVALID_EVENT_CLAIM';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    if exists (select 1 from public.fish_ledger where idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_event from public.seasonal_events
    where id = p_event_id and is_active = true and now() between available_from and available_until;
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

    insert into public.user_event_progress (user_id, event_id, points)
    values (v_user_id, p_event_id, 0)
    on conflict (user_id, event_id) do nothing;

    select * into v_progress
    from public.user_event_progress
    where user_id = v_user_id and event_id = p_event_id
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
        where user_id = v_user_id and event_id = p_event_id;
    else
        if p_tier = any(v_progress.claimed_pro_tiers) then
            return jsonb_build_object('status', 'already_claimed', 'fish_balance', v_profile.fish_balance);
        end if;
        v_fish := coalesce((v_tier_obj->>'pro_reward_fish')::integer, 0);
        v_item_id := v_tier_obj->>'pro_reward_item_id';
        update public.user_event_progress
        set claimed_pro_tiers = array_append(claimed_pro_tiers, p_tier)
        where user_id = v_user_id and event_id = p_event_id;
    end if;

    if v_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_fish, 'seasonal_event', p_idempotency_key, p_event_id || ':' || p_track || ':' || p_tier, null
        );
    else
        v_balance := v_profile.fish_balance;
    end if;

    if v_item_id is not null and v_item_id <> '' then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_item_id, 1)
        on conflict (user_id, item_id) do update
        set quantity = least(1, public.user_items.quantity + 1);
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'delta', v_fish,
        'item_id', v_item_id,
        'fish_balance', v_balance
    );
end;
$$;

-- ============================================================
-- 4. RLS & Permissions
-- ============================================================
alter table public.seasonal_events enable row level security;
alter table public.user_event_progress enable row level security;

create policy seasonal_events_read_active on public.seasonal_events
for select to authenticated using (is_active = true);

create policy user_event_progress_own on public.user_event_progress
for select to authenticated using (user_id = auth.uid());

grant select on public.seasonal_events, public.user_event_progress to authenticated;

revoke all on function public.claim_event_tier(text, integer, text, text) from public, anon, authenticated;
grant execute on function public.claim_event_tier(text, integer, text, text) to authenticated;
