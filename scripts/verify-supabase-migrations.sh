#!/usr/bin/env bash
set -euo pipefail

# Verifies both incremental Supabase migrations (0001..latest + seed.sql)
# and idempotent bootstrap.sql (applied twice) against a real PostgreSQL instance,
# then checks catalog row counts, content hygiene, auth trigger behavior, and schema parity.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PGHOST="${PGHOST:-127.0.0.1}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
export PGHOST PGPORT PGUSER
export PGPASSWORD="${PGPASSWORD:-postgres}"

psql_exec() {
  local db="$1"
  shift
  psql -X -v ON_ERROR_STOP=1 --quiet --dbname "$db" "$@"
}

read -r -d '' SUPABASE_STUB_SQL <<'SQL' || true
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_admin') then
    create role supabase_admin nologin;
  end if;
end $$;

create schema if not exists auth;
create table if not exists auth.users (
  id uuid primary key,
  raw_user_meta_data jsonb default '{}'::jsonb
);
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
create or replace function auth.role() returns text language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'authenticated');
$$;

create schema if not exists storage;
create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false
);
create table if not exists storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id),
  name text
);
alter table storage.objects enable row level security;
SQL

read -r -d '' ASSERTION_SQL <<'SQL' || true
do $$
declare
  v_packs int;
  v_stickers int;
  v_items int;
  v_bad_de int;
  v_untrimmed int;
  v_test_uid uuid := '00000000-0000-4000-8000-00000000cafe';
  v_balance int;
  v_free_packs int;
begin
  select count(*) into v_packs from public.sticker_packs;
  select count(*) into v_stickers from public.sticker_items;
  select count(*) into v_items from public.shop_items;

  if v_packs <> 15 then
    raise exception 'Expected 15 sticker_packs, got %', v_packs;
  end if;
  if v_stickers <> 62 then
    raise exception 'Expected 62 sticker_items, got %', v_stickers;
  end if;
  if v_items <> 84 then
    raise exception 'Expected 84 shop_items, got %', v_items;
  end if;

  select count(*) into v_bad_de
  from public.sticker_packs
  where slug = 'cozy_craft_desk'
    and (description_i18n->>'de' like '%鶴%' or description_i18n->>'de' not like '%Kranich-Schere%');
  if v_bad_de <> 0 then
    raise exception 'cozy_craft_desk German description failed hygiene check';
  end if;

  select count(*) into v_untrimmed
  from (
    select kv.value as txt
    from public.sticker_packs, jsonb_each_text(title_i18n) kv
    union all
    select kv.value as txt
    from public.sticker_packs, jsonb_each_text(description_i18n) kv
    union all
    select kv.value as txt
    from public.shop_items, jsonb_each_text(title_i18n) kv
    union all
    select kv.value as txt
    from public.shop_items, jsonb_each_text(description_i18n) kv
  ) all_texts
  where txt <> btrim(txt);
  if v_untrimmed <> 0 then
    raise exception 'Found % untrimmed i18n strings in catalog tables', v_untrimmed;
  end if;

  -- Smoke-test auth.users signup trigger -> welcome bonus + free starter packs
  insert into auth.users (id, raw_user_meta_data)
  values (v_test_uid, '{"locale":"en"}'::jsonb)
  on conflict (id) do nothing;

  select fish_balance into v_balance from public.user_profiles where id = v_test_uid;
  if coalesce(v_balance, -1) <> 50 then
    raise exception 'Expected welcome fish_balance=50 for new user, got %', v_balance;
  end if;

  select count(*) into v_free_packs from public.user_inventory where user_id = v_test_uid;
  if v_free_packs < 1 then
    raise exception 'Expected free starter packs in user_inventory, got %', v_free_packs;
  end if;

  delete from auth.users where id = v_test_uid;
end $$;
SQL

echo "=== 1. Verifying incremental migrations + seed.sql ==="
psql_exec postgres -c "drop database if exists peelpage_migrations_check;"
psql_exec postgres -c "create database peelpage_migrations_check;"
psql_exec peelpage_migrations_check <<< "$SUPABASE_STUB_SQL"

for mig in "$REPO_ROOT"/supabase/migrations/[0-9]*.sql; do
  echo "  -> Applying $(basename "$mig")"
  psql_exec peelpage_migrations_check -f "$mig"
done
echo "  -> Applying seed.sql"
psql_exec peelpage_migrations_check -f "$REPO_ROOT/supabase/seed.sql"
psql_exec peelpage_migrations_check <<< "$ASSERTION_SQL"
echo "[PASS] Incremental migrations + seed.sql verified"

echo "=== 2. Verifying bootstrap.sql (2x idempotency run) ==="
psql_exec postgres -c "drop database if exists peelpage_bootstrap_check;"
psql_exec postgres -c "create database peelpage_bootstrap_check;"
psql_exec peelpage_bootstrap_check <<< "$SUPABASE_STUB_SQL"

echo "  -> Pass 1: Applying bootstrap.sql"
psql_exec peelpage_bootstrap_check -f "$REPO_ROOT/supabase/bootstrap.sql"
echo "  -> Pass 2: Re-applying bootstrap.sql (idempotency)"
psql_exec peelpage_bootstrap_check -f "$REPO_ROOT/supabase/bootstrap.sql"
psql_exec peelpage_bootstrap_check <<< "$ASSERTION_SQL"
echo "[PASS] bootstrap.sql 2x idempotent application verified"

echo "=== 3. Checking schema parity (tables & functions) ==="
MIG_TABLES="$(psql -X -At --dbname peelpage_migrations_check -c "select table_name from information_schema.tables where table_schema='public' order by table_name;")"
BOOT_TABLES="$(psql -X -At --dbname peelpage_bootstrap_check -c "select table_name from information_schema.tables where table_schema='public' order by table_name;")"
if [[ "$MIG_TABLES" != "$BOOT_TABLES" ]]; then
  echo "[FAIL] Public table mismatch between migrations and bootstrap.sql"
  diff -u <(printf '%s\n' "$MIG_TABLES") <(printf '%s\n' "$BOOT_TABLES") || true
  exit 1
fi

MIG_FUNCS="$(psql -X -At --dbname peelpage_migrations_check -c "select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' order by 1;")"
BOOT_FUNCS="$(psql -X -At --dbname peelpage_bootstrap_check -c "select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' order by 1;")"
if [[ "$MIG_FUNCS" != "$BOOT_FUNCS" ]]; then
  echo "[FAIL] Public function mismatch between migrations and bootstrap.sql"
  diff -u <(printf '%s\n' "$MIG_FUNCS") <(printf '%s\n' "$BOOT_FUNCS") || true
  exit 1
fi

TABLE_COUNT="$(printf '%s\n' "$MIG_TABLES" | wc -l | tr -d ' ')"
FUNC_COUNT="$(printf '%s\n' "$MIG_FUNCS" | wc -l | tr -d ' ')"
echo "[PASS] Schema parity verified: ${TABLE_COUNT} public tables, ${FUNC_COUNT} public functions match exactly"
