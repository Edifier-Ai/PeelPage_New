-- PeelPage Operations Monitoring, Budget Guard & Auto Circuit Breaker Migration
-- All tables and RPCs in this migration are strictly restricted to service_role.

-- ============================================================
-- 1. Single-row Monitoring & Budget Circuit Breaker Config
-- ============================================================
create table if not exists public.ops_monitor_config (
    id integer primary key default 1 check (id = 1),
    monthly_budget_usd numeric(10,2) not null default 35.00 check (monthly_budget_usd >= 1),
    warn_percent integer not null default 60 check (warn_percent between 10 and 100),
    crit_percent integer not null default 80 check (crit_percent between 20 and 150),
    hard_stop_percent integer not null default 150 check (hard_stop_percent between 100 and 500),
    hard_stop_grace_hours integer not null default 24 check (hard_stop_grace_hours between 0 and 168),
    auto_stop_enabled boolean not null default true,
    alert_email text not null default '421779639@qq.com',
    alert_cooldown_minutes integer not null default 360 check (alert_cooldown_minutes between 5 and 10080),
    disk_warn_percent integer not null default 75 check (disk_warn_percent between 30 and 95),
    disk_crit_percent integer not null default 85 check (disk_crit_percent between 40 and 99),
    egress_warn_gb integer not null default 140 check (egress_warn_gb >= 1),
    egress_crit_gb integer not null default 180 check (egress_crit_gb >= 1),
    db_conn_warn_percent integer not null default 70 check (db_conn_warn_percent between 20 and 95),
    db_conn_crit_percent integer not null default 85 check (db_conn_crit_percent between 30 and 99),
    backup_max_age_hours integer not null default 26 check (backup_max_age_hours between 1 and 168),
    signup_1h_warn integer not null default 200 check (signup_1h_warn >= 1),
    signup_1h_crit integer not null default 1000 check (signup_1h_crit >= 1),
    circuit_state text not null default 'normal' check (circuit_state in ('normal', 'countdown', 'stopped', 'overridden')),
    circuit_month text not null default '',
    circuit_triggered_at timestamptz,
    circuit_stop_scheduled_at timestamptz,
    circuit_stopped_at timestamptz,
    circuit_overridden_at timestamptz,
    circuit_overridden_by text,
    circuit_override_note text,
    updated_at timestamptz not null default now()
);

insert into public.ops_monitor_config (id)
values (1)
on conflict (id) do nothing;

alter table public.ops_monitor_config enable row level security;
revoke all on public.ops_monitor_config from public, anon, authenticated;
grant select, insert, update on public.ops_monitor_config to service_role;

-- ============================================================
-- 2. Host Heartbeats (VM Disk / Memory / Swap / Docker Status)
-- ============================================================
create table if not exists public.ops_host_heartbeats (
    id bigserial primary key,
    host_name text not null,
    disk_total_bytes bigint not null default 0,
    disk_used_bytes bigint not null default 0,
    disk_used_percent numeric(5,2) not null default 0,
    mem_total_mb integer not null default 0,
    mem_available_mb integer not null default 0,
    mem_used_percent numeric(5,2) not null default 0,
    swap_total_mb integer not null default 0,
    swap_used_mb integer not null default 0,
    load_1m numeric(6,2) not null default 0,
    load_5m numeric(6,2) not null default 0,
    uptime_seconds bigint not null default 0,
    containers jsonb not null default '[]'::jsonb,
    apple_jwt_days_left integer,
    storage_backend text not null default 'unknown',
    recorded_at timestamptz not null default now()
);

create index if not exists idx_ops_host_heartbeats_recorded on public.ops_host_heartbeats(recorded_at desc);
alter table public.ops_host_heartbeats enable row level security;
revoke all on public.ops_host_heartbeats from public, anon, authenticated;
grant select, insert, delete on public.ops_host_heartbeats to service_role;
grant usage, select on sequence public.ops_host_heartbeats_id_seq to service_role;

-- ============================================================
-- 3. Budget Snapshots (GCP Billing Pub/Sub, BigQuery, Estimates)
-- ============================================================
create table if not exists public.ops_budget_snapshots (
    id bigserial primary key,
    source text not null check (source in ('gcp_budget_pubsub', 'gcp_bigquery', 'estimated')),
    billing_month text not null,
    cost_amount numeric(10,4) not null,
    budget_amount numeric(10,2) not null,
    currency_code text not null default 'USD',
    threshold_exceeded numeric(6,4),
    cost_interval_start timestamptz,
    raw_payload jsonb not null default '{}'::jsonb,
    recorded_at timestamptz not null default now()
);

create index if not exists idx_ops_budget_snapshots_month_recorded
    on public.ops_budget_snapshots(billing_month, recorded_at desc);
alter table public.ops_budget_snapshots enable row level security;
revoke all on public.ops_budget_snapshots from public, anon, authenticated;
grant select, insert, delete on public.ops_budget_snapshots to service_role;
grant usage, select on sequence public.ops_budget_snapshots_id_seq to service_role;

-- ============================================================
-- 4. Alert State Machine & Alert Event Audit History
-- ============================================================
create table if not exists public.ops_alert_states (
    alert_key text primary key,
    severity text not null default 'ok' check (severity in ('ok', 'warn', 'crit')),
    title text not null default '',
    message text not null default '',
    metric_value text not null default '',
    last_notified_at timestamptz,
    last_changed_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

alter table public.ops_alert_states enable row level security;
revoke all on public.ops_alert_states from public, anon, authenticated;
grant select, insert, update, delete on public.ops_alert_states to service_role;

create table if not exists public.ops_alert_events (
    id bigserial primary key,
    alert_key text not null,
    severity text not null check (severity in ('ok', 'warn', 'crit', 'action')),
    title text not null,
    message text not null,
    channel text not null default 'gcp_log_email',
    delivered boolean not null default false,
    metadata jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
);

create index if not exists idx_ops_alert_events_created on public.ops_alert_events(created_at desc);
alter table public.ops_alert_events enable row level security;
revoke all on public.ops_alert_events from public, anon, authenticated;
grant select, insert, delete on public.ops_alert_events to service_role;
grant usage, select on sequence public.ops_alert_events_id_seq to service_role;

-- ============================================================
-- 5. Host Heartbeat Recorder RPC (Prunes >14d history)
-- ============================================================
create or replace function public.service_record_host_heartbeat(
    p_host_name text,
    p_disk_total_bytes bigint,
    p_disk_used_bytes bigint,
    p_disk_used_percent numeric,
    p_mem_total_mb integer,
    p_mem_available_mb integer,
    p_mem_used_percent numeric,
    p_swap_total_mb integer,
    p_swap_used_mb integer,
    p_load_1m numeric,
    p_load_5m numeric,
    p_uptime_seconds bigint,
    p_containers jsonb default '[]'::jsonb,
    p_apple_jwt_days_left integer default null,
    p_storage_backend text default 'unknown'
) returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_id bigint;
begin
    perform public.assert_service_role();

    insert into public.ops_host_heartbeats (
        host_name,
        disk_total_bytes,
        disk_used_bytes,
        disk_used_percent,
        mem_total_mb,
        mem_available_mb,
        mem_used_percent,
        swap_total_mb,
        swap_used_mb,
        load_1m,
        load_5m,
        uptime_seconds,
        containers,
        apple_jwt_days_left,
        storage_backend,
        recorded_at
    ) values (
        coalesce(nullif(btrim(p_host_name), ''), 'peelpage-api'),
        greatest(0, coalesce(p_disk_total_bytes, 0)),
        greatest(0, coalesce(p_disk_used_bytes, 0)),
        greatest(0, least(100, coalesce(p_disk_used_percent, 0))),
        greatest(0, coalesce(p_mem_total_mb, 0)),
        greatest(0, coalesce(p_mem_available_mb, 0)),
        greatest(0, least(100, coalesce(p_mem_used_percent, 0))),
        greatest(0, coalesce(p_swap_total_mb, 0)),
        greatest(0, coalesce(p_swap_used_mb, 0)),
        greatest(0, coalesce(p_load_1m, 0)),
        greatest(0, coalesce(p_load_5m, 0)),
        greatest(0, coalesce(p_uptime_seconds, 0)),
        coalesce(p_containers, '[]'::jsonb),
        p_apple_jwt_days_left,
        coalesce(nullif(btrim(p_storage_backend), ''), 'unknown'),
        now()
    )
    returning id into v_id;

    delete from public.ops_host_heartbeats
    where recorded_at < now() - interval '14 days';

    return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;

revoke all on function public.service_record_host_heartbeat(
    text, bigint, bigint, numeric, integer, integer, numeric, integer, integer, numeric, numeric, bigint, jsonb, integer, text
) from public, anon, authenticated;
grant execute on function public.service_record_host_heartbeat(
    text, bigint, bigint, numeric, integer, integer, numeric, integer, integer, numeric, numeric, bigint, jsonb, integer, text
) to service_role;

-- ============================================================
-- 6. Read-only Operations Health Snapshot RPC
-- ============================================================
create or replace function public.service_ops_health_snapshot()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
    v_db_size bigint := 0;
    v_total_conn integer := 0;
    v_active_conn integer := 0;
    v_max_conn integer := 100;
    v_cache_hit numeric := 100;
    v_top_tables jsonb := '[]'::jsonb;
    v_storage_count bigint := 0;
    v_storage_bytes bigint := 0;
    v_signups_1h bigint := 0;
    v_signups_24h bigint := 0;
    v_anon_24h bigint := 0;
    v_total_users bigint := 0;
    v_active_pro bigint := 0;
    v_purchases_active_24h bigint := 0;
    v_purchases_inactive_24h bigint := 0;
    v_fish_issued_24h bigint := 0;
    v_ad_topup_count_24h bigint := 0;
    v_ad_topup_max_user_24h bigint := 0;
    v_audit_24h bigint := 0;
    v_latest_hb jsonb := null;
    v_recent_hbs jsonb := '[]'::jsonb;
    v_month text := to_char(now() at time zone 'UTC', 'YYYY-MM');
    v_latest_billing jsonb := null;
    v_recent_billing jsonb := '[]'::jsonb;
begin
    perform public.assert_service_role();

    select pg_database_size(current_database()) into v_db_size;

    select
        count(*)::integer,
        count(*) filter (where state = 'active')::integer
    into v_total_conn, v_active_conn
    from pg_stat_activity
    where datname = current_database();

    select coalesce(nullif(current_setting('max_connections', true), '')::integer, 100)
    into v_max_conn;

    select coalesce(
        round(
            (sum(blks_hit)::numeric / nullif(sum(blks_hit + blks_read), 0)::numeric) * 100,
            2
        ),
        100
    )
    into v_cache_hit
    from pg_stat_database
    where datname = current_database();

    select coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
    into v_top_tables
    from (
        select
            n.nspname || '.' || c.relname as table_name,
            pg_total_relation_size(c.oid) as total_bytes,
            coalesce(s.n_live_tup, 0) as approx_rows
        from pg_class c
        join pg_namespace n on n.oid = c.relnamespace
        left join pg_stat_user_tables s on s.relid = c.oid
        where c.relkind = 'r'
          and n.nspname in ('public', 'auth', 'storage')
        order by pg_total_relation_size(c.oid) desc
        limit 6
    ) t;

    if to_regclass('storage.objects') is not null then
        execute $q$
            select
                count(*)::bigint,
                coalesce(sum(
                    case
                        when (metadata->>'size') ~ '^[0-9]+$' then (metadata->>'size')::bigint
                        else 0
                    end
                ), 0)::bigint
            from storage.objects
        $q$ into v_storage_count, v_storage_bytes;
    end if;

    if to_regclass('auth.users') is not null then
        execute $q$
            select
                count(*) filter (where created_at >= now() - interval '1 hour')::bigint,
                count(*) filter (where created_at >= now() - interval '24 hours')::bigint,
                count(*) filter (where created_at >= now() - interval '24 hours' and coalesce(is_anonymous, false) = true)::bigint
            from auth.users
        $q$ into v_signups_1h, v_signups_24h, v_anon_24h;
    end if;

    select
        count(*)::bigint,
        count(*) filter (where is_pro and (pro_expires_at is null or pro_expires_at > now()))::bigint
    into v_total_users, v_active_pro
    from public.user_profiles;

    select
        count(*) filter (where checked_at >= now() - interval '24 hours' and active = true)::bigint,
        count(*) filter (where checked_at >= now() - interval '24 hours' and active = false)::bigint
    into v_purchases_active_24h, v_purchases_inactive_24h
    from public.verified_store_purchases;

    select
        coalesce(sum(delta) filter (where delta > 0), 0)::bigint,
        count(*) filter (where reason_type = 'ad_fish_topup')::bigint
    into v_fish_issued_24h, v_ad_topup_count_24h
    from public.fish_ledger
    where created_at >= now() - interval '24 hours';

    select coalesce(max(cnt), 0)::bigint
    into v_ad_topup_max_user_24h
    from (
        select count(*) as cnt
        from public.fish_ledger
        where created_at >= now() - interval '24 hours'
          and reason_type = 'ad_fish_topup'
        group by user_id
    ) sub;

    select count(*)::bigint
    into v_audit_24h
    from public.admin_audit_logs
    where created_at >= now() - interval '24 hours';

    select row_to_json(h)::jsonb
    into v_latest_hb
    from (
        select
            host_name,
            disk_total_bytes,
            disk_used_bytes,
            disk_used_percent,
            mem_total_mb,
            mem_available_mb,
            mem_used_percent,
            swap_total_mb,
            swap_used_mb,
            load_1m,
            load_5m,
            uptime_seconds,
            containers,
            apple_jwt_days_left,
            storage_backend,
            recorded_at
        from public.ops_host_heartbeats
        order by recorded_at desc
        limit 1
    ) h;

    select coalesce(jsonb_agg(row_to_json(h) order by h.recorded_at asc), '[]'::jsonb)
    into v_recent_hbs
    from (
        select
            disk_used_percent,
            mem_used_percent,
            swap_used_mb,
            load_1m,
            recorded_at
        from public.ops_host_heartbeats
        order by recorded_at desc
        limit 24
    ) h;

    select row_to_json(b)::jsonb
    into v_latest_billing
    from (
        select
            source,
            billing_month,
            cost_amount,
            budget_amount,
            currency_code,
            threshold_exceeded,
            cost_interval_start,
            recorded_at
        from public.ops_budget_snapshots
        where billing_month = v_month
          and source in ('gcp_budget_pubsub', 'gcp_bigquery')
        order by recorded_at desc
        limit 1
    ) b;

    select coalesce(jsonb_agg(row_to_json(b) order by b.recorded_at asc), '[]'::jsonb)
    into v_recent_billing
    from (
        select
            source,
            billing_month,
            cost_amount,
            budget_amount,
            recorded_at
        from public.ops_budget_snapshots
        where billing_month = v_month
        order by recorded_at desc
        limit 30
    ) b;

    return jsonb_build_object(
        'collected_at', now(),
        'db', jsonb_build_object(
            'size_bytes', v_db_size,
            'total_connections', v_total_conn,
            'active_connections', v_active_conn,
            'max_connections', v_max_conn,
            'cache_hit_ratio', v_cache_hit,
            'top_tables', v_top_tables
        ),
        'storage', jsonb_build_object(
            'object_count', v_storage_count,
            'total_bytes', v_storage_bytes
        ),
        'activity', jsonb_build_object(
            'signups_1h', v_signups_1h,
            'signups_24h', v_signups_24h,
            'anonymous_signups_24h', v_anon_24h,
            'total_users', v_total_users,
            'active_pro_users', v_active_pro,
            'purchases_active_24h', v_purchases_active_24h,
            'purchases_inactive_24h', v_purchases_inactive_24h,
            'fish_issued_24h', v_fish_issued_24h,
            'ad_topup_count_24h', v_ad_topup_count_24h,
            'ad_topup_max_user_24h', v_ad_topup_max_user_24h,
            'audit_events_24h', v_audit_24h
        ),
        'latest_heartbeat', v_latest_hb,
        'recent_heartbeats', v_recent_hbs,
        'latest_billing_snapshot', v_latest_billing,
        'recent_billing_snapshots', v_recent_billing
    );
end;
$$;

revoke all on function public.service_ops_health_snapshot() from public, anon, authenticated;
grant execute on function public.service_ops_health_snapshot() to service_role;
