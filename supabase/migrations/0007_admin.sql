-- PeelPage Admin, Creator Attribution, Events, Announcements, Curated Templates, and Privacy-Safe Analytics.
-- Diary text, photos, and moods NEVER land in this database.

-- ============================================================
-- 1. E5: Creator fields on sticker_packs
-- ============================================================
alter table public.sticker_packs
    add column if not exists author_name text not null default '',
    add column if not exists author_url text not null default '';

-- ============================================================
-- 2. E4: Seasonal events
-- ============================================================
create table if not exists public.seasonal_events (
    id text primary key,
    slug text unique not null,
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    theme_color text not null default '#9b8cc4',
    banner_asset_key text not null default '',
    starts_at timestamptz not null,
    ends_at timestamptz not null,
    is_active boolean not null default true,
    reward_tiers jsonb not null default '[]'::jsonb,
    pro_reward_tiers jsonb not null default '[]'::jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (ends_at > starts_at)
);

create index if not exists idx_seasonal_events_active on public.seasonal_events(is_active, starts_at, ends_at);

drop trigger if exists seasonal_events_touch on public.seasonal_events;
create trigger seasonal_events_touch before update on public.seasonal_events
for each row execute function public.touch_updated_at();

-- ============================================================
-- 3. E4: Announcements & Penguin Letters
-- ============================================================
create table if not exists public.announcements (
    id uuid primary key default gen_random_uuid(),
    kind text not null default 'announcement' check (kind in ('announcement', 'penguin_letter', 'compensation')),
    title_i18n jsonb not null default '{}'::jsonb,
    body_i18n jsonb not null default '{}'::jsonb,
    gift_fish integer not null default 0 check (gift_fish >= 0),
    gift_item_id text references public.shop_items(id) on delete set null,
    min_app_version text,
    starts_at timestamptz not null default now(),
    ends_at timestamptz,
    is_active boolean not null default true,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_announcements_active on public.announcements(is_active, starts_at desc);

drop trigger if exists announcements_touch on public.announcements;
create trigger announcements_touch before update on public.announcements
for each row execute function public.touch_updated_at();

create or replace function public.claim_announcement_gift(
    p_announcement_id uuid,
    p_idempotency_key text
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    v_user_id uuid := auth.uid();
    v_profile public.user_profiles%rowtype;
    v_ann public.announcements%rowtype;
    v_balance integer;
    v_key text;
begin
    if v_user_id is null then
        raise exception 'UNAUTHORIZED';
    end if;
    if p_idempotency_key is null or length(trim(p_idempotency_key)) < 4 then
        raise exception 'BAD_IDEMPOTENCY_KEY';
    end if;

    select * into v_profile from public.user_profiles where id = v_user_id for update;
    if not found then
        raise exception 'USER_NOT_FOUND';
    end if;

    v_key := 'ann:' || p_announcement_id::text || ':' || v_user_id::text;
    if exists (select 1 from public.fish_ledger where idempotency_key = v_key or idempotency_key = p_idempotency_key) then
        return jsonb_build_object('status', 'replay', 'fish_balance', v_profile.fish_balance);
    end if;

    select * into v_ann from public.announcements
    where id = p_announcement_id
      and is_active = true
      and starts_at <= now()
      and (ends_at is null or ends_at > now());
    if not found then
        raise exception 'ANNOUNCEMENT_UNAVAILABLE';
    end if;

    v_balance := v_profile.fish_balance;
    if v_ann.gift_fish > 0 then
        v_balance := public.apply_fish_delta(
            v_user_id, v_ann.gift_fish, 'announcement_gift', v_key, p_announcement_id::text, v_ann.kind
        );
    end if;

    if v_ann.gift_item_id is not null then
        insert into public.user_items (user_id, item_id, quantity)
        values (v_user_id, v_ann.gift_item_id, 1)
        on conflict (user_id, item_id) do update
            set quantity = public.user_items.quantity + 1;
    end if;

    return jsonb_build_object(
        'status', 'claimed',
        'gift_fish', v_ann.gift_fish,
        'gift_item_id', v_ann.gift_item_id,
        'fish_balance', v_balance
    );
end;
$$;

-- ============================================================
-- 4. E4: Admin-curated Templates (replaces D4)
-- ============================================================
create table if not exists public.templates (
    id text primary key,
    category text not null default 'daily',
    title_i18n jsonb not null default '{}'::jsonb,
    description_i18n jsonb not null default '{}'::jsonb,
    preview_asset_key text not null default '',
    prompt_i18n jsonb not null default '{}'::jsonb,
    canvas_json jsonb not null default '{}'::jsonb,
    is_pro_only boolean not null default false,
    is_active boolean not null default true,
    sort_order integer not null default 100,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_templates_active on public.templates(is_active, sort_order);

drop trigger if exists templates_touch on public.templates;
create trigger templates_touch before update on public.templates
for each row execute function public.touch_updated_at();

-- ============================================================
-- 5. E4: Privacy-Safe Analytics Events (no diary content)
-- ============================================================
create table if not exists public.analytics_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid references public.user_profiles(id) on delete set null,
    event_name text not null check (length(trim(event_name)) between 1 and 80),
    props jsonb not null default '{}'::jsonb,
    app_version text,
    platform text not null default 'ios',
    created_at timestamptz not null default now()
);

create index if not exists idx_analytics_events_name_time on public.analytics_events(event_name, created_at desc);
create index if not exists idx_analytics_events_time on public.analytics_events(created_at desc);

-- ============================================================
-- 6. Quest & Achievement remote config seeds
-- ============================================================
insert into public.app_remote_config (config_key, config_value, description) values
('quest_definitions', '[
  {"id": "q_write_today", "title_i18n": {"en": "Write today''s page", "zh": "写下今天的一页"}, "description_i18n": {"en": "Save a journal entry or quick check-in", "zh": "保存一篇手账或快速心情打卡"}, "trigger_type": "journal_save", "target_count": 1, "reward_fish": 15, "is_active": true},
  {"id": "q_place_sticker", "title_i18n": {"en": "Peel & place a sticker", "zh": "贴上一枚贴纸"}, "description_i18n": {"en": "Decorate any page with a sticker", "zh": "在手账页上贴一枚贴纸"}, "trigger_type": "sticker_place", "target_count": 1, "reward_fish": 10, "is_active": true},
  {"id": "q_care_penguin", "title_i18n": {"en": "Care for your penguin", "zh": "照顾小企鹅"}, "description_i18n": {"en": "Pet or feed your penguin today", "zh": "今天摸摸或喂食一次小企鹅"}, "trigger_type": "penguin_care", "target_count": 1, "reward_fish": 10, "is_active": true}
]'::jsonb, 'Daily quest definitions'),
('achievement_definitions', '[
  {"id": "ach_entries_10", "title_i18n": {"en": "First Ten Pages", "zh": "最初的十页"}, "description_i18n": {"en": "Write 10 journal entries", "zh": "累计写下 10 篇手账"}, "badge_asset_key": "stk_ach_entries_10", "threshold": 10, "reward_fish": 40, "is_active": true},
  {"id": "ach_entries_50", "title_i18n": {"en": "Cozy Chronicler", "zh": "温暖记录者"}, "description_i18n": {"en": "Write 50 journal entries", "zh": "累计写下 50 篇手账"}, "badge_asset_key": "stk_ach_entries_50", "threshold": 50, "reward_fish": 120, "is_active": true},
  {"id": "ach_moods_5", "title_i18n": {"en": "Mood Explorer", "zh": "情绪收集家"}, "description_i18n": {"en": "Collect 5 distinct mood stickers", "zh": "收集 5 种不同的心情贴纸"}, "badge_asset_key": "stk_ach_moods_5", "threshold": 5, "reward_fish": 30, "is_active": true}
]'::jsonb, 'Milestone achievement definitions')
on conflict (config_key) do nothing;

-- ============================================================
-- 7. RLS & Permissions
-- ============================================================
alter table public.seasonal_events enable row level security;
alter table public.announcements enable row level security;
alter table public.templates enable row level security;
alter table public.analytics_events enable row level security;

drop policy if exists seasonal_events_read on public.seasonal_events;
create policy seasonal_events_read on public.seasonal_events
for select to authenticated using (is_active = true);

drop policy if exists announcements_read on public.announcements;
create policy announcements_read on public.announcements
for select to authenticated using (is_active = true);

drop policy if exists templates_read on public.templates;
create policy templates_read on public.templates
for select to authenticated using (is_active = true);

drop policy if exists analytics_events_insert on public.analytics_events;
create policy analytics_events_insert on public.analytics_events
for insert to authenticated with check (user_id is null or user_id = auth.uid());

drop policy if exists config_read on public.app_remote_config;
create policy config_read on public.app_remote_config
for select to authenticated using (
    config_key in ('economy_rules', 'paywall_config', 'reward_rules', 'quest_definitions', 'achievement_definitions')
);

grant select on public.seasonal_events, public.announcements, public.templates to authenticated;
grant insert on public.analytics_events to authenticated;

revoke all on function public.claim_announcement_gift(uuid, text) from public, anon, authenticated;
grant execute on function public.claim_announcement_gift(uuid, text) to authenticated;
