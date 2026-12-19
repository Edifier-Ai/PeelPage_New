#!/usr/bin/env python3
"""Automated local PostgreSQL 16 + Node 22 verification suite for PeelPage Supabase.

Uses an ephemeral Docker `postgres:16-alpine` container with a unique per-run name,
zero host port bindings (communicating via `docker exec`), and guaranteed `try/finally`
cleanup (`docker rm -f`) so parallel verifiers never collide.

Proves:
  1. Fresh `0001..verified_store_entitlements` migrations + `seed.sql` apply cleanly (`ON_ERROR_STOP=1`).
  2. `bootstrap.sql` applies cleanly on a fresh DB AND is 100% idempotent when re-executed
     a second time on the same DB.
  3. Full SQL regression suite passes on BOTH the migrated DB and the double-bootstrapped DB.
  4. Real multi-connection concurrent race tests pass on BOTH `db_migrated` and `db_bootstrap`:
     - 4-connection same-user `apply_streak_freeze` race (zero lost freeze cards).
     - 2-user barrier-synchronized AND deterministic index-conflict cross-user
       `idempotency_key` race tests for BOTH `claim_pro_monthly_perks` and
       `apply_streak_freeze` (exact 1 success + 1 `IDEMPOTENCY_CONFLICT`, zero PG `23505`,
       intact `user_items` balance on losing user).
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


def psql_exec_raw(container: str, db: str, sql: str) -> subprocess.CompletedProcess[bytes]:
    return run_cmd(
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
            "-t",
            "-A",
        ],
        stdin_bytes=sql.encode("utf-8"),
        check=False,
    )


def _extract_json_line(text: str) -> dict:
    for line in reversed(text.splitlines()):
        line = line.strip()
        if line.startswith("{") and line.endswith("}"):
            return json.loads(line)
    raise RuntimeError(f"Expected JSON line in psql output, got: {text!r}")


def _assert_clean_idempotency_conflict(stderr: str, label: str) -> None:
    if "IDEMPOTENCY_CONFLICT" not in stderr:
        raise AssertionError(f"{label}: expected IDEMPOTENCY_CONFLICT in stderr, got:\n{stderr}")
    lower = stderr.lower()
    for forbidden in ("23505", "duplicate key", "unique constraint"):
        if forbidden in lower:
            raise AssertionError(
                f"{label}: raw PostgreSQL unique violation ({forbidden!r}) leaked in stderr:\n{stderr}"
            )


def _wait_for_lock_wait(container: str, db: str, app_name: str, timeout_sec: float = 5.0) -> bool:
    deadline = time.monotonic() + timeout_sec
    while time.monotonic() < deadline:
        res = psql_exec_sql(
            container,
            db,
            f"select count(*) from pg_stat_activity where application_name = '{app_name}' and wait_event_type = 'Lock';",
            tuples_only=True,
        )
        if res == "1":
            return True
        time.sleep(0.05)
    return False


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
        f"PASS: CONCURRENCY ({db}) - apply_streak_freeze ({workers} parallel connections -> 1 frozen, {already_count} already_frozen, remaining=1)"
    )


def run_concurrent_cross_user_pro_monthly_race(container: str, db: str) -> None:
    """Tests 2-user concurrent cross-user idempotency_key race on claim_pro_monthly_perks.

    Runs both:
      - 3 rounds of barrier-synchronized 2-user parallel calls.
      - 1 deterministic 2-connection uncommitted-tx race guaranteeing the losing user
        passes the pre-check SELECT and hits the partial unique index ON CONFLICT path.
    """
    user_a = "77777777-7777-4777-8777-777777777777"
    user_b = "88888888-8888-4888-8888-888888888888"

    def reset_pair() -> str:
        sql = f"""
        insert into auth.users (id, raw_user_meta_data) values
            ('{user_a}'::uuid, '{{"locale":"en"}}'::jsonb),
            ('{user_b}'::uuid, '{{"locale":"en"}}'::jsonb)
        on conflict (id) do nothing;

        update public.user_profiles
        set is_pro = true, pro_source = 'subscription', pro_expires_at = now() + interval '30 days'
        where id in ('{user_a}'::uuid, '{user_b}'::uuid);

        delete from public.pro_monthly_claims where user_id in ('{user_a}'::uuid, '{user_b}'::uuid);
        delete from public.user_items
        where user_id in ('{user_a}'::uuid, '{user_b}'::uuid)
          and item_id in ('pro_monthly_gift_item', 'item_streak_freeze');

        select to_char(now() at time zone 'UTC', 'YYYY-MM');
        """
        return psql_exec_sql(container, db, sql, tuples_only=True).splitlines()[-1].strip()

    def verify_pair_state(winner_uid: str, loser_uid: str, label: str) -> None:
        state_sql = f"""
        select json_build_object(
            'win_gift', coalesce((select quantity from public.user_items where user_id = '{winner_uid}'::uuid and item_id = 'pro_monthly_gift_item'), 0),
            'win_freeze', coalesce((select quantity from public.user_items where user_id = '{winner_uid}'::uuid and item_id = 'item_streak_freeze'), 0),
            'win_claims', (select count(*) from public.pro_monthly_claims where user_id = '{winner_uid}'::uuid),
            'lose_gift', coalesce((select quantity from public.user_items where user_id = '{loser_uid}'::uuid and item_id = 'pro_monthly_gift_item'), 0),
            'lose_freeze', coalesce((select quantity from public.user_items where user_id = '{loser_uid}'::uuid and item_id = 'item_streak_freeze'), 0),
            'lose_claims', (select count(*) from public.pro_monthly_claims where user_id = '{loser_uid}'::uuid)
        )::text;
        """
        st = json.loads(psql_exec_sql(container, db, state_sql, tuples_only=True))
        if (
            st["win_gift"] != 1
            or st["win_freeze"] != 1
            or st["win_claims"] != 1
            or st["lose_gift"] != 0
            or st["lose_freeze"] != 0
            or st["lose_claims"] != 0
        ):
            raise AssertionError(f"{label}: corrupted state after cross-user race: {st}")

    # Phase A: Barrier-synchronized 2-user parallel race (3 rounds)
    for round_idx in range(3):
        month_key = reset_pair()
        shared_key = f"race_pmp_{db}_{round_idx}_{secrets.token_hex(4)}"
        barrier = threading.Barrier(2)

        def invoke(uid: str) -> tuple[str, subprocess.CompletedProcess[bytes]]:
            call_sql = f"""
            begin;
            select set_config('request.jwt.claim.role', 'authenticated', true);
            select set_config('request.jwt.claim.sub', '{uid}', true);
            set local role authenticated;
            select public.claim_pro_monthly_perks('{month_key}', '{shared_key}')::text;
            commit;
            """
            barrier.wait(timeout=15)
            return uid, psql_exec_raw(container, db, call_sql)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = [f.result() for f in [pool.submit(invoke, user_a), pool.submit(invoke, user_b)]]

        wins = [(uid, p) for uid, p in outcomes if p.returncode == 0]
        losses = [(uid, p) for uid, p in outcomes if p.returncode != 0]
        if len(wins) != 1 or len(losses) != 1:
            raise AssertionError(
                f"claim_pro_monthly_perks barrier round {round_idx}: expected 1 win + 1 loss, got "
                f"{[(u, p.returncode, p.stdout.decode(errors='replace'), p.stderr.decode(errors='replace')) for u, p in outcomes]}"
            )
        win_uid, win_proc = wins[0]
        lose_uid, lose_proc = losses[0]
        win_json = _extract_json_line(win_proc.stdout.decode("utf-8", errors="replace"))
        if win_json.get("status") != "claimed":
            raise AssertionError(f"claim_pro_monthly_perks winner expected status=claimed, got {win_json}")
        _assert_clean_idempotency_conflict(
            lose_proc.stderr.decode("utf-8", errors="replace"),
            f"claim_pro_monthly_perks barrier round {round_idx}",
        )
        verify_pair_state(win_uid, lose_uid, f"claim_pro_monthly_perks barrier round {round_idx}")

    # Phase B: Deterministic uncommitted-tx index-conflict race (guarantees ON CONFLICT branch)
    month_key = reset_pair()
    shared_key = f"race_pmp_det_{db}_{secrets.token_hex(4)}"
    app_b = f"pmp_race_b_{secrets.token_hex(4)}"
    proc_a = subprocess.Popen(
        ["docker", "exec", "-i", container, "psql", "-U", "postgres", "-d", db, "-v", "ON_ERROR_STOP=1", "-t", "-A"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        assert proc_a.stdin is not None and proc_a.stdout is not None
        proc_a.stdin.write(
            f"begin;\n"
            f"select set_config('request.jwt.claim.role', 'authenticated', true);\n"
            f"select set_config('request.jwt.claim.sub', '{user_a}', true);\n"
            f"set local role authenticated;\n"
            f"select public.claim_pro_monthly_perks('{month_key}', '{shared_key}')::text;\n"
            f"select 'READY_HOLDING_TX';\n"
        )
        proc_a.stdin.flush()

        win_json = None
        while True:
            line = proc_a.stdout.readline()
            if not line:
                err_a = proc_a.stderr.read() if proc_a.stderr else ""
                raise RuntimeError(f"Deterministic Conn A exited early: {err_a}")
            s = line.strip()
            if s.startswith("{") and s.endswith("}"):
                win_json = json.loads(s)
            if s == "READY_HOLDING_TX":
                break
        if not win_json or win_json.get("status") != "claimed":
            raise AssertionError(f"Deterministic Conn A expected claimed, got {win_json}")

        def invoke_b() -> subprocess.CompletedProcess[bytes]:
            call_sql = f"""
            set application_name = '{app_b}';
            begin;
            select set_config('request.jwt.claim.role', 'authenticated', true);
            select set_config('request.jwt.claim.sub', '{user_b}', true);
            set local role authenticated;
            select public.claim_pro_monthly_perks('{month_key}', '{shared_key}')::text;
            commit;
            """
            return psql_exec_raw(container, db, call_sql)

        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            fut_b = pool.submit(invoke_b)
            locked = _wait_for_lock_wait(container, db, app_b, timeout_sec=5.0)
            if not locked:
                raise AssertionError("Deterministic claim_pro_monthly_perks race: Conn B did not enter Lock wait on partial unique index")
            proc_a.stdin.write("commit;\n\\q\n")
            proc_a.stdin.flush()
            proc_a.wait(timeout=10)
            proc_b = fut_b.result(timeout=15)

        if proc_a.returncode != 0:
            raise AssertionError(f"Deterministic Conn A commit failed: {proc_a.stderr.read() if proc_a.stderr else ''}")
        if proc_b.returncode == 0:
            raise AssertionError(f"Deterministic Conn B unexpectedly succeeded: {proc_b.stdout.decode(errors='replace')}")
        _assert_clean_idempotency_conflict(
            proc_b.stderr.decode("utf-8", errors="replace"),
            "claim_pro_monthly_perks deterministic index-conflict race",
        )
        verify_pair_state(user_a, user_b, "claim_pro_monthly_perks deterministic index-conflict race")
    finally:
        if proc_a.poll() is None:
            proc_a.kill()
            proc_a.wait(timeout=5)

    print(
        f"PASS: CONCURRENCY ({db}) - claim_pro_monthly_perks 2-user cross-user idempotency_key race "
        "(3 barrier rounds + deterministic index-conflict -> 1 claimed + 1 IDEMPOTENCY_CONFLICT, 0 raw 23505, loser items intact)"
    )


def run_concurrent_cross_user_streak_freeze_race(container: str, db: str) -> None:
    """Tests 2-user concurrent cross-user idempotency_key race on apply_streak_freeze.

    Runs both:
      - 3 rounds of barrier-synchronized 2-user parallel calls.
      - 1 deterministic 2-connection uncommitted-tx race guaranteeing the losing user
        decrements user_items, passes pre-check SELECT, hits partial unique index ON CONFLICT,
        raises clean IDEMPOTENCY_CONFLICT (zero PG 23505), and rolls back its user_items decrement.
    """
    user_a = "77777777-7777-4777-8777-777777777777"
    user_b = "88888888-8888-4888-8888-888888888888"

    def reset_pair() -> str:
        sql = f"""
        insert into auth.users (id, raw_user_meta_data) values
            ('{user_a}'::uuid, '{{"locale":"en"}}'::jsonb),
            ('{user_b}'::uuid, '{{"locale":"en"}}'::jsonb)
        on conflict (id) do nothing;

        delete from public.streak_freezes where user_id in ('{user_a}'::uuid, '{user_b}'::uuid);

        insert into public.user_items (user_id, item_id, quantity) values
            ('{user_a}'::uuid, 'item_streak_freeze', 2),
            ('{user_b}'::uuid, 'item_streak_freeze', 2)
        on conflict (user_id, item_id) do update set quantity = 2;

        select to_char((now() at time zone 'UTC')::date, 'YYYY-MM-DD');
        """
        return psql_exec_sql(container, db, sql, tuples_only=True).splitlines()[-1].strip()

    def verify_pair_state(winner_uid: str, loser_uid: str, day_key: str, label: str) -> None:
        state_sql = f"""
        select json_build_object(
            'win_qty', coalesce((select quantity from public.user_items where user_id = '{winner_uid}'::uuid and item_id = 'item_streak_freeze'), -1),
            'win_rows', (select count(*) from public.streak_freezes where user_id = '{winner_uid}'::uuid and day_key = '{day_key}'),
            'lose_qty', coalesce((select quantity from public.user_items where user_id = '{loser_uid}'::uuid and item_id = 'item_streak_freeze'), -1),
            'lose_rows', (select count(*) from public.streak_freezes where user_id = '{loser_uid}'::uuid and day_key = '{day_key}')
        )::text;
        """
        st = json.loads(psql_exec_sql(container, db, state_sql, tuples_only=True))
        if (
            st["win_qty"] != 1
            or st["win_rows"] != 1
            or st["lose_qty"] != 2
            or st["lose_rows"] != 0
        ):
            raise AssertionError(f"{label}: corrupted user_items/streak_freezes after cross-user race: {st}")

    # Phase A: Barrier-synchronized 2-user parallel race (3 rounds)
    for round_idx in range(3):
        day_key = reset_pair()
        shared_key = f"race_sf_{db}_{round_idx}_{secrets.token_hex(4)}"
        barrier = threading.Barrier(2)

        def invoke(uid: str) -> tuple[str, subprocess.CompletedProcess[bytes]]:
            call_sql = f"""
            begin;
            select set_config('request.jwt.claim.role', 'authenticated', true);
            select set_config('request.jwt.claim.sub', '{uid}', true);
            set local role authenticated;
            select public.apply_streak_freeze('{day_key}', '{shared_key}')::text;
            commit;
            """
            barrier.wait(timeout=15)
            return uid, psql_exec_raw(container, db, call_sql)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = [f.result() for f in [pool.submit(invoke, user_a), pool.submit(invoke, user_b)]]

        wins = [(uid, p) for uid, p in outcomes if p.returncode == 0]
        losses = [(uid, p) for uid, p in outcomes if p.returncode != 0]
        if len(wins) != 1 or len(losses) != 1:
            raise AssertionError(
                f"apply_streak_freeze cross-user barrier round {round_idx}: expected 1 win + 1 loss, got "
                f"{[(u, p.returncode, p.stdout.decode(errors='replace'), p.stderr.decode(errors='replace')) for u, p in outcomes]}"
            )
        win_uid, win_proc = wins[0]
        lose_uid, lose_proc = losses[0]
        win_json = _extract_json_line(win_proc.stdout.decode("utf-8", errors="replace"))
        if win_json.get("status") != "frozen" or win_json.get("remaining") != 1:
            raise AssertionError(f"apply_streak_freeze winner expected frozen/remaining=1, got {win_json}")
        _assert_clean_idempotency_conflict(
            lose_proc.stderr.decode("utf-8", errors="replace"),
            f"apply_streak_freeze cross-user barrier round {round_idx}",
        )
        verify_pair_state(win_uid, lose_uid, day_key, f"apply_streak_freeze cross-user barrier round {round_idx}")

    # Phase B: Deterministic uncommitted-tx index-conflict race (guarantees ON CONFLICT branch + rollback of user_items)
    day_key = reset_pair()
    shared_key = f"race_sf_det_{db}_{secrets.token_hex(4)}"
    app_b = f"sf_race_b_{secrets.token_hex(4)}"
    proc_a = subprocess.Popen(
        ["docker", "exec", "-i", container, "psql", "-U", "postgres", "-d", db, "-v", "ON_ERROR_STOP=1", "-t", "-A"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        assert proc_a.stdin is not None and proc_a.stdout is not None
        proc_a.stdin.write(
            f"begin;\n"
            f"select set_config('request.jwt.claim.role', 'authenticated', true);\n"
            f"select set_config('request.jwt.claim.sub', '{user_a}', true);\n"
            f"set local role authenticated;\n"
            f"select public.apply_streak_freeze('{day_key}', '{shared_key}')::text;\n"
            f"select 'READY_HOLDING_TX';\n"
        )
        proc_a.stdin.flush()

        win_json = None
        while True:
            line = proc_a.stdout.readline()
            if not line:
                err_a = proc_a.stderr.read() if proc_a.stderr else ""
                raise RuntimeError(f"Deterministic freeze Conn A exited early: {err_a}")
            s = line.strip()
            if s.startswith("{") and s.endswith("}"):
                win_json = json.loads(s)
            if s == "READY_HOLDING_TX":
                break
        if not win_json or win_json.get("status") != "frozen":
            raise AssertionError(f"Deterministic freeze Conn A expected frozen, got {win_json}")

        def invoke_b() -> subprocess.CompletedProcess[bytes]:
            call_sql = f"""
            set application_name = '{app_b}';
            begin;
            select set_config('request.jwt.claim.role', 'authenticated', true);
            select set_config('request.jwt.claim.sub', '{user_b}', true);
            set local role authenticated;
            select public.apply_streak_freeze('{day_key}', '{shared_key}')::text;
            commit;
            """
            return psql_exec_raw(container, db, call_sql)

        with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
            fut_b = pool.submit(invoke_b)
            locked = _wait_for_lock_wait(container, db, app_b, timeout_sec=5.0)
            if not locked:
                raise AssertionError("Deterministic apply_streak_freeze race: Conn B did not enter Lock wait on partial unique index")
            proc_a.stdin.write("commit;\n\\q\n")
            proc_a.stdin.flush()
            proc_a.wait(timeout=10)
            proc_b = fut_b.result(timeout=15)

        if proc_a.returncode != 0:
            raise AssertionError(f"Deterministic freeze Conn A commit failed: {proc_a.stderr.read() if proc_a.stderr else ''}")
        if proc_b.returncode == 0:
            raise AssertionError(f"Deterministic freeze Conn B unexpectedly succeeded: {proc_b.stdout.decode(errors='replace')}")
        _assert_clean_idempotency_conflict(
            proc_b.stderr.decode("utf-8", errors="replace"),
            "apply_streak_freeze deterministic index-conflict race",
        )
        verify_pair_state(user_a, user_b, day_key, "apply_streak_freeze deterministic index-conflict race")
    finally:
        if proc_a.poll() is None:
            proc_a.kill()
            proc_a.wait(timeout=5)

    print(
        f"PASS: CONCURRENCY ({db}) - apply_streak_freeze 2-user cross-user idempotency_key race "
        "(3 barrier rounds + deterministic index-conflict -> 1 frozen + 1 IDEMPOTENCY_CONFLICT, 0 raw 23505, loser user_items=2 intact)"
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
        # Step 1: Fresh migrations 0001..verified_store_entitlements + seed.sql
        # ------------------------------------------------------------
        print("\n=== Step 1: Fresh Migrations (0001..verified_store_entitlements + seed.sql) ===")
        psql_exec_sql(container, "postgres", "create database db_migrated;")
        psql_exec_file(container, "db_migrated", SHIM_SQL)

        migrations = sorted(MIGRATIONS_DIR.glob("[0-9]*.sql"))
        assert len(migrations) == 15, f"Expected 15 migrations (0001..verified_store_entitlements), found {len(migrations)}"
        for mig in migrations[:12]:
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

        mig13 = migrations[12]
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

        for mig in migrations[13:]:
            psql_exec_file(container, "db_migrated", mig)
            psql_exec_file(container, "db_migrated", mig)
            print(f"  Applied {mig.name} twice")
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
        print("\n=== Step 3A: SQL Regression Suite on db_migrated (0001..verified_store_entitlements + seed) ===")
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
        # Step 4: Real multi-connection concurrency & cross-user race tests
        # ------------------------------------------------------------
        print("\n=== Step 4: Real Multi-Connection Concurrency & Cross-User Race Tests ===")
        run_concurrent_streak_freeze_test(container, "db_migrated")
        run_concurrent_streak_freeze_test(container, "db_bootstrap")
        run_concurrent_cross_user_pro_monthly_race(container, "db_migrated")
        run_concurrent_cross_user_pro_monthly_race(container, "db_bootstrap")
        run_concurrent_cross_user_streak_freeze_race(container, "db_migrated")
        run_concurrent_cross_user_streak_freeze_race(container, "db_bootstrap")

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
