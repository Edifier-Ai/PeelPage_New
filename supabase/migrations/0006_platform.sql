-- PeelPage Platform: Privacy-safe analytics events (NO diary content).

create table if not exists public.analytics_events (
    id uuid primary key default gen_random_uuid(),
    user_id uuid references public.user_profiles(id) on delete set null,
    event_name text not null check (char_length(event_name) between 1 and 80),
    properties jsonb not null default '{}'::jsonb,
    app_version text not null default '',
    platform text not null default 'ios' check (platform in ('ios', 'admin', 'web')),
    created_at timestamptz not null default now()
);

create index if not exists idx_analytics_events_created_at
    on public.analytics_events(created_at desc);

create index if not exists idx_analytics_events_name_created
    on public.analytics_events(event_name, created_at desc);

alter table public.analytics_events enable row level security;

drop policy if exists analytics_insert_own on public.analytics_events;
create policy analytics_insert_own on public.analytics_events
    for insert to authenticated
    with check (auth.uid() = user_id);

-- Clients cannot read aggregate analytics; only service_role / admin reads analytics_events.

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
        v_name := coalesce(trim(v_item->>'event_name'), '');
        if char_length(v_name) between 1 and 80 then
            v_props := coalesce(v_item->'properties', '{}'::jsonb);
            if jsonb_typeof(v_props) <> 'object' then
                v_props := '{}'::jsonb;
            end if;
            -- Defense-in-depth: strip any keys that could ever hold diary text or media.
            v_props := v_props - array['text', 'body', 'content', 'title', 'diary', 'journal', 'photo', 'note', 'entry', 'mood_text'];

            insert into public.analytics_events (user_id, event_name, properties, app_version, platform, created_at)
            values (
                v_user_id,
                v_name,
                v_props,
                left(coalesce(v_item->>'app_version', ''), 32),
                case when (v_item->>'platform') in ('ios', 'admin', 'web') then (v_item->>'platform') else 'ios' end,
                coalesce((v_item->>'created_at')::timestamptz, now())
            );
            v_inserted := v_inserted + 1;
        end if;
    end loop;

    return v_inserted;
end;
$$;

revoke all on function public.record_analytics_events(jsonb) from public, anon, authenticated;
grant execute on function public.record_analytics_events(jsonb) to authenticated;
