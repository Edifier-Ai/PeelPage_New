#!/usr/bin/env python3
"""Automated local PostgreSQL 16 + Node 22 verification suite for PeelPage Supabase.

Uses an ephemeral Docker `postgres:16-alpine` container with a unique per-run name,
zero host port bindings (communicating via `docker exec`), and guaranteed `try/finally`
cleanup (`docker rm -f`) so parallel verifiers never collide.

Proves:
  1. Fresh `0001..0013` migrations + `seed.sql` apply cleanly (`ON_ERROR_STOP=1`).
  2. `bootstrap.sql` applies cleanly on a fresh DB AND is 100% idempotent when re-executed
     a second time on the same DB.
  3. Full SQL regression suite passes on BOTH the migrated DB and the double-bootstrapped DB.
  4. Real multi-connection concurrent `apply_streak_freeze` race test passes with zero
     lost freeze cards (`FOR UPDATE` serialization verified across 4 simultaneous connections).
  5. Node 22 Edge Function unit tests pass for `revenuecat-webhook` and `claim-journal-reward`.
"""

from __future__ import annotations

import concurrent.futures
import json
import os
import secrets
import subprocess
import sys
import threading
import time
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
SUPABASE_DIR = TESTS_DIR.parent
MIGRATIONS_DIR = SUPABASE_DIR / "migrations"
SEED_SQL = SUPABASE_DIR / "seed.sql"
BOOTSTRAP_SQL = SUPABASE_DIR / "bootstrap.sql"
SHIM_SQL = TESTS_DIR / "supabase_shim.sql"
REGRESSION_SQL = TESTS_DIR / "regression_suite.sql"
EDGE_TESTS = TESTS_DIR / "edge_functions.test.mjs"

PG_IMAGE = os.environ.get("PEELPAGE_PG_IMAGE", "postgres:16-alpine")


def run_cmd(
    args: list[str],
    *,
    stdin_bytes: bytes | None = None,
    check: bool = True,
) -> subprocess.CompletedProcess[bytes]:
    proc = subprocess.run(
        args,
        input=stdin_bytes,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if check and proc.returncode != 0:
        cmd_str = " ".join(args)
        out = proc.stdout.decode("utf-8", errors="replace")
        err = proc.stderr.decode("utf-8", errors="replace")
        raise RuntimeError(
            f"Command failed (rc={proc.returncode}): {cmd_str}\n--- STDOUT ---\n{out}\n--- STDERR ---\n{err}"
        )
    return proc


def psql_exec_file(container: str, db: str, sql_path: Path) -> str:
    proc = run_cmd(
        [
            "docker",
            "exec",
            "-i",
            container,
            "psql",
            "-U",
            "postgres",
            "-d",
            db,
            "-v",
            "ON_ERROR_STOP=1",
            "-q",
        ],
        stdin_bytes=sql_path.read_bytes(),
    )
    return (
        proc.stdout.decode("utf-8", errors="replace")
        + proc.stderr.decode("utf-8", errors="replace")
    )


def psql_exec_sql(container: str, db: str, sql: str, *, tuples_only: bool = False) -> str:
    cmd = [
        "docker",
        "exec",
        "-i",
        container,
        "psql",
        "-U",
        "postgres",
        "-d",
        db,
        "-v",
        "ON_ERROR_STOP=1",
    ]
    if tuples_only:
        cmd.extend(["-t", "-A"])
    proc = run_cmd(cmd, stdin_bytes=sql.encode("utf-8"))
    return proc.stdout.decode("utf-8", errors="replace").strip()


def wait_for_postgres(container: str, timeout_sec: float = 30.0) -> None:
    deadline = time.monotonic() + timeout_sec
    while time.monotonic() < deadline:
        proc = run_cmd(
            ["docker", "exec", container, "pg_isready", "-U", "postgres"],
            check=False,
        )
        if proc.returncode == 0:
            # Verify accepting real queries (postgres alpine restarts once after initdb)
            q = run_cmd(
                [
                    "docker",
                    "exec",
                    container,
                    "psql",
                    "-U",
                    "postgres",
                    "-d",
                    "postgres",
                    "-tAc",
                    "select 1",
                ],
                check=False,
            )
            if q.returncode == 0 and q.stdout.decode().strip() == "1":
                return
        time.sleep(0.3)
    raise RuntimeError(f"PostgreSQL container {container} did not become ready within {timeout_sec}s")


def run_concurrent_streak_freeze_test(container: str, db: str) -> None:
    """Fires 4 simultaneous psql connections calling apply_streak_freeze for the same day."""
    user_id = "44444444-4444-4444-8444-444444444444"
    setup_sql = f"""
    insert into auth.users (id, raw_user_meta_data)
    values ('{user_id}'::uuid, '{{"locale":"en"}}'::jsonb)
    on conflict (id) do nothing;

    delete from public.streak_freezes where user_id = '{user_id}'::uuid;

    insert into public.user_items (user_id, item_id, quantity)
    values ('{user_id}'::uuid, 'item_streak_freeze', 2)
    on conflict (user_id, item_id) do update set quantity = 2;

    select to_char((now() at time zone 'UTC')::date, 'YYYY-MM-DD');
    """
    day_key = psql_exec_sql(container, db, setup_sql, tuples_only=True).splitlines()[-1].strip()

    workers = 4
    barrier = threading.Barrier(workers)

    def invoke(idx: int) -> dict:
        call_sql = f"""
        begin;
        select set_config('request.jwt.claim.role', 'authenticated', true);
        select set_config('request.jwt.claim.sub', '{user_id}', true);
        set local role authenticated;
        select public.apply_streak_freeze('{day_key}', 'conc_freeze_key_{idx}')::text;
        commit;
        """
        barrier.wait(timeout=15)
        raw = psql_exec_sql(container, db, call_sql, tuples_only=True)
        # Extract the json line returned by select public.apply_streak_freeze(...)
        for line in reversed(raw.splitlines()):
            line = line.strip()
            if line.startswith("{") and line.endswith("}"):
                return json.loads(line)
        raise RuntimeError(f"Unexpected output from concurrent worker {idx}: {raw}")

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
        futures = [pool.submit(invoke, i) for i in range(workers)]
        results = [f.result() for f in futures]

    statuses = [r.get("status") for r in results]
    frozen_count = statuses.count("frozen")
    already_count = statuses.count("already_frozen")

    if frozen_count != 1 or already_count != workers - 1:
        raise AssertionError(
            f"Concurrency violation in apply_streak_freeze: expected 1 frozen and {workers - 1} already_frozen, got {results}"
        )

    verify_sql = f"""
    select json_build_object(
        'remaining', coalesce((select quantity from public.user_items where user_id = '{user_id}'::uuid and item_id = 'item_streak_freeze'), -1),
        'freeze_rows', (select count(*) from public.streak_freezes where user_id = '{user_id}'::uuid and day_key = '{day_key}')
    )::text;
    """
    state = json.loads(psql_exec_sql(container, db, verify_sql, tuples_only=True))
    if state["remaining"] != 1 or state["freeze_rows"] != 1:
        raise AssertionError(
            f"Lost streak freeze card under concurrency! Expected remaining=1, freeze_rows=1, got {state}"
        )

    print(
        f"PASS: CONCURRENCY - apply_streak_freeze ({workers} parallel connections -> 1 frozen, {already_count} already_frozen, remaining=1)"
    )


def run_edge_function_tests() -> None:
    print("\n=== Step 5: Node 22 Edge Function Unit Tests ===")
    proc = run_cmd(["node", "--test", str(EDGE_TESTS)])
    print(proc.stdout.decode("utf-8", errors="replace").rstrip())


def main() -> int:
    container = f"peelpage-pg-test-{os.getpid()}-{secrets.token_hex(4)}"
    print(f"Starting ephemeral Docker container {container} ({PG_IMAGE})...")
    try:
        run_cmd(
            [
                "docker",
                "run",
                "-d",
                "--rm",
                "--name",
                container,
                "-e",
                "POSTGRES_PASSWORD=postgres",
                "-e",
                "POSTGRES_DB=postgres",
                PG_IMAGE,
            ]
        )
        wait_for_postgres(container)
        print("PostgreSQL 16 is ready.")

        # ------------------------------------------------------------
        # Step 1: Fresh migrations 0001..0013 + seed.sql
        # ------------------------------------------------------------
        print("\n=== Step 1: Fresh Migrations (0001..0013 + seed.sql) ===")
        psql_exec_sql(container, "postgres", "create database db_migrated;")
        psql_exec_file(container, "db_migrated", SHIM_SQL)

        migrations = sorted(MIGRATIONS_DIR.glob("00*.sql"))
        assert len(migrations) == 13, f"Expected 13 migrations (0001..0013), found {len(migrations)}"
        for mig in migrations[:-1]:
            psql_exec_file(container, "db_migrated", mig)
            print(f"  Applied {mig.name}")

        # Seed a pre-0013 blocked friendship row to verify 0013 backfill & re-execution idempotency
        psql_exec_sql(
            container,
            "db_migrated",
            """
            insert into auth.users (id) values
                ('55555555-5555-4555-8555-555555555555'::uuid),
                ('66666666-6666-4666-8666-666666666666'::uuid);
            insert into public.friendships (user_low, user_high, requester_id, status, blocked_by)
            values (
                '55555555-5555-4555-8555-555555555555'::uuid,
                '66666666-6666-4666-8666-666666666666'::uuid,
                '55555555-5555-4555-8555-555555555555'::uuid,
                'blocked',
                '55555555-5555-4555-8555-555555555555'::uuid
            );
            """,
        )

        mig13 = migrations[-1]
        psql_exec_file(container, "db_migrated", mig13)
        print(f"  Applied {mig13.name} (Pass 1)")
        psql_exec_file(container, "db_migrated", mig13)
        print(f"  Applied {mig13.name} (Pass 2 - 100% idempotent)")

        backfill_ok = psql_exec_sql(
            container,
            "db_migrated",
            """
            select (blocked_by_low = true and blocked_by_high = false)::text
            from public.friendships
            where user_low = '55555555-5555-4555-8555-555555555555'::uuid
              and user_high = '66666666-6666-4666-8666-666666666666'::uuid;
            """,
            tuples_only=True,
        )
        assert backfill_ok == "true", f"0013 friendship backfill failed: {backfill_ok}"
        print("  PASS: pre-0013 blocked friendship backfill verified")

        psql_exec_file(container, "db_migrated", SEED_SQL)
        print(f"  Applied {SEED_SQL.name}")

        # ------------------------------------------------------------
        # Step 2: Double-run bootstrap.sql idempotency
        # ------------------------------------------------------------
        print("\n=== Step 2: Double-Run Idempotent bootstrap.sql ===")
        psql_exec_sql(container, "postgres", "create database db_bootstrap;")
        psql_exec_file(container, "db_bootstrap", SHIM_SQL)
        psql_exec_file(container, "db_bootstrap", BOOTSTRAP_SQL)
        print("  PASS: bootstrap.sql Run 1 succeeded cleanly")
        psql_exec_file(container, "db_bootstrap", BOOTSTRAP_SQL)
        print("  PASS: bootstrap.sql Run 2 succeeded cleanly (100% idempotent)")

        # ------------------------------------------------------------
        # Step 3: Regression suite on BOTH migrated DB and double-bootstrapped DB
        # ------------------------------------------------------------
        print("\n=== Step 3A: SQL Regression Suite on db_migrated (0001..0013 + seed) ===")
        out_mig = psql_exec_file(container, "db_migrated", REGRESSION_SQL)
        for line in out_mig.splitlines():
            if "PASS:" in line:
                print(" ", line.strip())

        print("\n=== Step 3B: SQL Regression Suite on db_bootstrap (double-run bootstrap.sql) ===")
        out_boot = psql_exec_file(container, "db_bootstrap", REGRESSION_SQL)
        for line in out_boot.splitlines():
            if "PASS:" in line:
                print(" ", line.strip())

        # ------------------------------------------------------------
        # Step 4: Real multi-connection concurrency test on apply_streak_freeze
        # ------------------------------------------------------------
        print("\n=== Step 4: Real Multi-Connection Concurrency Test (apply_streak_freeze) ===")
        run_concurrent_streak_freeze_test(container, "db_migrated")
        run_concurrent_streak_freeze_test(container, "db_bootstrap")

        # ------------------------------------------------------------
        # Step 5: Node 22 Edge Function unit tests
        # ------------------------------------------------------------
        run_edge_function_tests()

        print("\nALL SUPABASE TESTS PASSED 100%!")
        return 0
    finally:
        # Guaranteed cleanup of ephemeral container even on exception/SIGINT
        subprocess.run(
            ["docker", "rm", "-f", container],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )


if __name__ == "__main__":
    sys.exit(main())
