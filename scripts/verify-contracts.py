#!/usr/bin/env python3
"""Cross-platform contract verification for PeelPage.

Validates:
1. 7-language localization tables (shared/copy/*.tsv vs iOS copy*.tsv & copy.txt,
   8-column integrity, whitespace/CJK hygiene, placeholder parity, dead-key inventory).
2. Single canonical seed catalog (no duplicate shared/seed-catalog.json; Admin reads shared/seed/).
3. Seed JSON parity & hygiene (shared/seed/*.json vs iOS Resources, 7-language completeness,
   valid metadata_json & bundle item_ids).
4. Seed JSON <-> Supabase SQL parity (sticker_packs, sticker_items, shop_items across
   migrations + seed.sql and bootstrap.sql).
5. Artwork, AppIcon, fonts, and sounds parity (shared/ <-> iOS Assets.xcassets / Fonts / Sounds,
   and every seed asset_key/item_key backed by actual artwork).
6. Color token parity (shared/colors.json <-> iOS Assets.xcassets/*.colorset & DesignSystem.swift
   <-> Android Palette.kt).
7. Supabase bootstrap.sql synchronization with all supabase/migrations/*.sql and supabase/seed.sql.
8. Cross-platform shared domain golden vector suite (shared/tests/domain-golden.json).
"""

from __future__ import annotations

import argparse
import difflib
import json
import pathlib
import re
import sys
from collections import defaultdict
from dataclasses import dataclass, field
from typing import Any

LANGS = ("en", "ja", "ko", "de", "fr", "es", "zh")
LATIN_LANGS = ("en", "de", "fr", "es")
EXPECTED_TSV_HEADER = ["key", *LANGS]

CJK_RE = re.compile(r"[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]")
HEX_COLOR_RE = re.compile(r"^0x[0-9A-Fa-f]{8}$")

PRINTF_RE = re.compile(
    r"%(?:(?P<pos>\d+)\$)?(?P<flags>[-+#0]*)(?P<width>\d*|\*)?"
    r"(?:\.(?P<prec>\d*|\*))?(?P<len>hh|h|ll|l|z|t|j)?(?P<conv>[@dDuUxXoOfeEgGcCsSpaA%])"
)
BRACE_PLACEHOLDER_RE = re.compile(r"(?<!\{)\{([a-zA-Z0-9_]+)\}(?!\})")


@dataclass
class CheckResult:
    name: str
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    details: dict[str, Any] = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return len(self.errors) == 0


def normalize_printf_type(conv: str) -> str:
    if conv in ("@", "s", "S"):
        return "str"
    if conv in ("d", "D", "i", "u", "U"):
        return "int"
    if conv in ("f", "F", "e", "E", "g", "G", "a", "A"):
        return "float"
    if conv in ("x", "X", "o", "O"):
        return "hex"
    if conv in ("c", "C"):
        return "char"
    return conv


def extract_placeholders(text: str) -> tuple[dict[int, str], list[str]]:
    """Return ({1-based position: type_family}, sorted {named} placeholders)."""
    printf_slots: dict[int, str] = {}
    seq = 0
    for m in PRINTF_RE.finditer(text):
        conv = m.group("conv")
        if conv == "%":
            continue
        pos_str = m.group("pos")
        if pos_str is not None:
            pos = int(pos_str)
        else:
            seq += 1
            pos = seq
        printf_slots[pos] = normalize_printf_type(conv)
    named = sorted(BRACE_PLACEHOLDER_RE.findall(text))
    return printf_slots, named


def check_copy_tsvs(repo: pathlib.Path, strict_dead_keys: bool = False) -> CheckResult:
    res = CheckResult("copy_tsv")
    shared_dir = repo / "shared" / "copy"
    ios_dir = repo / "ios" / "PenguinJournal" / "PenguinJournal" / "Resources"

    shared_files = sorted(p.name for p in shared_dir.glob("*.tsv") if not p.name.startswith("._"))
    ios_files = sorted(p.name for p in ios_dir.glob("copy*.tsv"))
    if not shared_files:
        res.errors.append("No TSV files found under shared/copy/")
        return res

    if shared_files != ios_files:
        only_shared = sorted(set(shared_files) - set(ios_files))
        only_ios = sorted(set(ios_files) - set(shared_files))
        res.errors.append(
            f"copy*.tsv file set mismatch: only_in_shared={only_shared}, only_in_ios={only_ios}"
        )

    # Byte-for-byte sync between shared/copy/*.tsv, ios/.../copy*.tsv, and copy.txt
    for fname in shared_files:
        s_path = shared_dir / fname
        i_path = ios_dir / fname
        if not i_path.exists():
            res.errors.append(f"Missing iOS copy file: {i_path.relative_to(repo)}")
            continue
        if s_path.read_bytes() != i_path.read_bytes():
            res.errors.append(
                f"Byte mismatch between {s_path.relative_to(repo)} and {i_path.relative_to(repo)}"
            )

    copy_tsv = ios_dir / "copy.tsv"
    copy_txt = ios_dir / "copy.txt"
    if not copy_txt.exists():
        res.errors.append(f"Missing {copy_txt.relative_to(repo)}")
    elif copy_tsv.exists() and copy_tsv.read_bytes() != copy_txt.read_bytes():
        res.errors.append(
            f"Byte mismatch between {copy_tsv.relative_to(repo)} and {copy_txt.relative_to(repo)}"
        )

    # Validate 8-column structure, whitespace, duplicates, placeholders, and CJK hygiene
    all_keys: dict[str, tuple[str, int]] = {}
    keys_by_file: dict[str, list[str]] = defaultdict(list)

    for fname in shared_files:
        path = shared_dir / fname
        raw_bytes = path.read_bytes()
        if raw_bytes.startswith(b"\xef\xbb\xbf"):
            res.errors.append(f"{path.relative_to(repo)} contains UTF-8 BOM")
        try:
            text = raw_bytes.decode("utf-8")
        except UnicodeDecodeError as exc:
            res.errors.append(f"{path.relative_to(repo)} invalid UTF-8: {exc}")
            continue

        lines = text.splitlines()
        if not lines:
            res.errors.append(f"{path.relative_to(repo)} is empty")
            continue

        header = lines[0].split("\t")
        if header != EXPECTED_TSV_HEADER:
            res.errors.append(
                f"{fname}:1 header mismatch: expected {EXPECTED_TSV_HEADER}, got {header}"
            )
            continue

        for line_no, line in enumerate(lines[1:], start=2):
            if not line.strip():
                continue
            cols = line.split("\t")
            if len(cols) != 8:
                res.errors.append(
                    f"{fname}:{line_no} expected 8 tab-separated columns, got {len(cols)}"
                )
                continue
            key = cols[0]
            if not key or key != key.strip():
                res.errors.append(f"{fname}:{line_no} invalid or untrimmed key: {key!r}")
                continue
            if key in all_keys:
                prev_file, prev_line = all_keys[key]
                res.errors.append(
                    f"Duplicate copy key '{key}' at {fname}:{line_no} (first at {prev_file}:{prev_line})"
                )
            else:
                all_keys[key] = (fname, line_no)
                keys_by_file[fname].append(key)

            en_ph = extract_placeholders(cols[1])
            for idx, lang in enumerate(LANGS, start=1):
                cell = cols[idx]
                if not cell.strip():
                    res.errors.append(f"{fname}:{line_no} key '{key}' has empty '{lang}' cell")
                    continue
                if cell != cell.strip():
                    res.errors.append(
                        f"{fname}:{line_no} key '{key}' ({lang}) has leading/trailing whitespace: {cell!r}"
                    )
                if lang in LATIN_LANGS and CJK_RE.search(cell):
                    res.errors.append(
                        f"{fname}:{line_no} key '{key}' ({lang}) contains unexpected CJK chars: {cell!r}"
                    )
                if idx > 1:
                    ph = extract_placeholders(cell)
                    if ph != en_ph:
                        res.errors.append(
                            f"{fname}:{line_no} key '{key}' ({lang}) placeholder mismatch: "
                            f"en={en_ph} vs {lang}={ph}"
                        )

    # Dead key detection across iOS, Android, PenguinCore, shared/seed, supabase, admin
    corpus_chunks: list[str] = []
    scan_globs = [
        "ios/PenguinJournal/**/*.swift",
        "android/**/*.kt",
        "Packages/PenguinCore/Sources/**/*.swift",
        "shared/seed/*.json",
        "supabase/**/*.sql",
        "supabase/**/*.ts",
        "admin/**/*.ts",
        "admin/**/*.tsx",
    ]
    for pattern in scan_globs:
        for fp in repo.glob(pattern):
            s = str(fp)
            if "/build/" in s or "/.next/" in s or "/node_modules/" in s or "/.gradle/" in s:
                continue
            if fp.is_file() and not fp.name.startswith("._"):
                corpus_chunks.append(fp.read_text("utf-8", errors="ignore"))
    corpus = "\n".join(corpus_chunks)

    # Capture both prefix interpolations ("foo.bar.\(x)") and prefix+suffix templates ("foo.\(x).title")
    dynamic_prefixes: set[str] = set()
    dynamic_regexes: list[re.Pattern[str]] = []

    for m in re.finditer(
        r'"([a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*\.)(?:\\\([^")]+\)|\$\{[^"}]+\}|\$[a-zA-Z0-9_]+)([.a-zA-Z0-9_-]*)"',
        corpus,
    ):
        prefix, suffix = m.group(1), m.group(2)
        if suffix:
            dynamic_regexes.append(
                re.compile(rf"^{re.escape(prefix)}[^.]+{re.escape(suffix)}$")
            )
        else:
            dynamic_prefixes.add(prefix)

    # Also catch string concatenation like `"penguin.tier." + rawValue`
    for m in re.finditer(r'"([a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*\.)"\s*\+', corpus):
        dynamic_prefixes.add(m.group(1))

    dead_keys_by_file: dict[str, list[str]] = defaultdict(list)
    live_exact = 0
    live_dynamic = 0
    dead_total = 0

    for fname in shared_files:
        for key in sorted(keys_by_file[fname]):
            if f'"{key}"' in corpus or f"'{key}'" in corpus:
                live_exact += 1
            elif any(key.startswith(pref) for pref in dynamic_prefixes) or any(
                rx.match(key) for rx in dynamic_regexes
            ):
                live_dynamic += 1
            else:
                dead_keys_by_file[fname].append(key)
                dead_total += 1

    res.details = {
        "files_checked": len(shared_files),
        "total_keys": len(all_keys),
        "live_exact_keys": live_exact,
        "live_dynamic_keys": live_dynamic,
        "dead_key_count": dead_total,
        "dead_keys_by_file": dict(dead_keys_by_file),
    }
    if strict_dead_keys and dead_total > 0:
        res.errors.append(f"Found {dead_total} dead copy keys (--strict-dead-keys enabled)")
    return res


def check_seed_catalog_single_source(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("seed_catalog_single_source")
    legacy_dup = repo / "shared" / "seed-catalog.json"
    canonical = repo / "shared" / "seed" / "seed-catalog.json"

    if legacy_dup.exists():
        res.errors.append(
            "Duplicate catalog file shared/seed-catalog.json exists; "
            "only shared/seed/seed-catalog.json may be maintained."
        )
    if not canonical.is_file():
        res.errors.append("Canonical shared/seed/seed-catalog.json is missing.")

    admin_store = repo / "admin" / "lib" / "store.ts"
    if admin_store.is_file():
        txt = admin_store.read_text("utf-8")
        if re.search(r'"\.\."\s*,\s*"shared"\s*,\s*"seed-catalog\.json"', txt):
            res.errors.append(
                "admin/lib/store.ts still points at legacy shared/seed-catalog.json instead of shared/seed/seed-catalog.json"
            )
        if '"shared", "seed"' not in txt:
            res.errors.append(
                "admin/lib/store.ts does not load seed files from shared/seed/"
            )
    else:
        res.errors.append("admin/lib/store.ts is missing.")

    res.details = {
        "canonical_exists": canonical.is_file(),
        "duplicate_removed": not legacy_dup.exists(),
    }
    return res


def validate_i18n_dict(
    obj: Any, context: str, errors: list[str]
) -> None:
    if not isinstance(obj, dict):
        errors.append(f"{context}: expected i18n object, got {type(obj).__name__}")
        return
    missing = [lang for lang in LANGS if lang not in obj]
    if missing:
        errors.append(f"{context}: missing locales {missing}")
    for lang, val in obj.items():
        if not isinstance(val, str):
            errors.append(f"{context}.{lang}: expected string, got {type(val).__name__}")
            continue
        if not val.strip():
            errors.append(f"{context}.{lang}: empty translation")
            continue
        if val != val.strip():
            errors.append(f"{context}.{lang}: leading/trailing whitespace: {val!r}")
        if lang in LATIN_LANGS and CJK_RE.search(val):
            errors.append(f"{context}.{lang}: unexpected CJK chars in Latin locale: {val!r}")


def load_seed_data(repo: pathlib.Path) -> tuple[dict[str, Any], dict[str, dict[str, Any]], dict[str, dict[str, Any]], list[str]]:
    errors: list[str] = []
    shared_seed = repo / "shared" / "seed"
    catalog = json.loads((shared_seed / "seed-catalog.json").read_text("utf-8"))

    packs_by_id: dict[str, dict[str, Any]] = {}
    stickers_by_key: dict[str, dict[str, Any]] = {}
    seen_slugs: set[str] = set()

    for pack in catalog.get("packs", []):
        pid = pack["id"]
        slug = pack["slug"]
        if pid in packs_by_id:
            errors.append(f"Duplicate pack id '{pid}' in seed-catalog.json")
        if slug in seen_slugs:
            errors.append(f"Duplicate pack slug '{slug}' in seed-catalog.json")
        packs_by_id[pid] = pack
        seen_slugs.add(slug)
        validate_i18n_dict(pack.get("title_i18n"), f"pack[{slug}].title_i18n", errors)
        validate_i18n_dict(pack.get("description_i18n"), f"pack[{slug}].description_i18n", errors)
        if pack.get("regular_price_fish", -1) < 0 or pack.get("pro_price_fish", -1) < 0:
            errors.append(f"pack[{slug}]: negative price")
        if not pack.get("is_pro_exclusive", False) and pack["pro_price_fish"] > pack["regular_price_fish"]:
            errors.append(f"pack[{slug}]: pro_price_fish > regular_price_fish")

        for st in pack.get("items", []):
            ik = st["item_key"]
            if ik in stickers_by_key:
                errors.append(f"Duplicate sticker item_key '{ik}' in seed-catalog.json")
            stickers_by_key[ik] = {"pack_id": pid, **st}

    items_by_id: dict[str, dict[str, Any]] = {}
    for p in sorted(shared_seed.glob("seed-items-*.json")):
        data = json.loads(p.read_text("utf-8"))
        for it in data.get("items", []):
            iid = it["id"]
            if iid in items_by_id:
                errors.append(f"Duplicate shop item id '{iid}' in {p.name}")
            items_by_id[iid] = it
            validate_i18n_dict(it.get("title_i18n"), f"item[{iid}].title_i18n", errors)
            validate_i18n_dict(it.get("description_i18n"), f"item[{iid}].description_i18n", errors)
            if it.get("regular_price_fish", -1) < 0 or it.get("pro_price_fish", -1) < 0:
                errors.append(f"item[{iid}]: negative price")
            if not it.get("is_pro_exclusive", False) and it["pro_price_fish"] > it["regular_price_fish"]:
                errors.append(f"item[{iid}]: pro_price_fish > regular_price_fish")
            meta_raw = it.get("metadata_json", "{}")
            try:
                meta = json.loads(meta_raw) if isinstance(meta_raw, str) else meta_raw
                if not isinstance(meta, dict):
                    errors.append(f"item[{iid}]: metadata_json must decode to JSON object")
            except json.JSONDecodeError as exc:
                errors.append(f"item[{iid}]: invalid metadata_json: {exc}")

    # Validate bundle references
    for iid, it in items_by_id.items():
        if it.get("kind") == "bundle":
            try:
                meta = json.loads(it.get("metadata_json") or "{}")
            except json.JSONDecodeError:
                continue
            for ref in meta.get("item_ids", []):
                if ref not in items_by_id:
                    errors.append(f"bundle[{iid}] references missing shop item '{ref}'")

    return packs_by_id, stickers_by_key, items_by_id, errors


def check_seed_jsons_and_ios_sync(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("seed_json_ios_sync")
    shared_seed = repo / "shared" / "seed"
    ios_res = repo / "ios" / "PenguinJournal" / "PenguinJournal" / "Resources"

    shared_files = sorted(p.name for p in shared_seed.glob("*.json") if not p.name.startswith("._"))
    ios_files = sorted(p.name for p in ios_res.glob("seed*.json"))

    if shared_files != ios_files:
        res.errors.append(
            f"seed JSON file set mismatch: shared={shared_files}, ios={ios_files}"
        )

    for fname in shared_files:
        sp = shared_seed / fname
        ip = ios_res / fname
        if not ip.exists():
            res.errors.append(f"Missing iOS seed JSON: {ip.relative_to(repo)}")
        elif sp.read_bytes() != ip.read_bytes():
            res.errors.append(
                f"Byte mismatch between {sp.relative_to(repo)} and {ip.relative_to(repo)}"
            )

    packs, stickers, items, data_errors = load_seed_data(repo)
    res.errors.extend(data_errors)
    res.details = {
        "seed_files": len(shared_files),
        "packs": len(packs),
        "sticker_items": len(stickers),
        "shop_items": len(items),
    }
    return res


def split_sql_tuples(values_sql: str) -> list[str]:
    tuples: list[str] = []
    i, n = 0, len(values_sql)
    while i < n:
        if values_sql[i] == "(":
            depth = 0
            in_str = False
            start = i
            while i < n:
                ch = values_sql[i]
                if in_str:
                    if ch == "'":
                        if i + 1 < n and values_sql[i + 1] == "'":
                            i += 2
                            continue
                        in_str = False
                else:
                    if ch == "'":
                        in_str = True
                    elif ch == "(":
                        depth += 1
                    elif ch == ")":
                        depth -= 1
                        if depth == 0:
                            tuples.append(values_sql[start + 1 : i])
                            i += 1
                            break
                i += 1
        else:
            i += 1
    return tuples


def split_sql_fields(tup: str) -> list[str]:
    fields: list[str] = []
    cur: list[str] = []
    in_str = False
    depth = 0
    i, n = 0, len(tup)
    while i < n:
        ch = tup[i]
        if in_str:
            cur.append(ch)
            if ch == "'":
                if i + 1 < n and tup[i + 1] == "'":
                    cur.append("'")
                    i += 2
                    continue
                in_str = False
        else:
            if ch == "'":
                in_str = True
                cur.append(ch)
            elif ch == "(":
                depth += 1
                cur.append(ch)
            elif ch == ")":
                depth -= 1
                cur.append(ch)
            elif ch == "," and depth == 0:
                fields.append("".join(cur).strip())
                cur = []
            else:
                cur.append(ch)
        i += 1
    if cur:
        fields.append("".join(cur).strip())
    return fields


def decode_sql_value(tok: str) -> Any:
    tok = tok.strip()
    low = tok.lower()
    if low == "null":
        return None
    if low == "true":
        return True
    if low == "false":
        return False
    is_jsonb = low.endswith("::jsonb")
    cleaned = re.sub(r"::[a-zA-Z0-9_\s]+$", "", tok).strip()
    if cleaned.startswith("'") and cleaned.endswith("'"):
        inner = cleaned[1:-1].replace("''", "'")
        if is_jsonb:
            return json.loads(inner)
        return inner
    try:
        return int(cleaned)
    except ValueError:
        return cleaned


def parse_sql_inserts(sql_text: str, table_name: str) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    pat = re.compile(
        rf"insert\s+into\s+public\.{table_name}\s*\(([^)]+)\)\s*values\s*(.*?)(?:on\s+conflict|;)",
        re.IGNORECASE | re.DOTALL,
    )
    # Replay literal catalog patches in migration order, including seed upserts.
    update = re.compile(
        rf"^update public\.{table_name} set (.+?) where (id|slug) = '([^']+)';$",
        re.IGNORECASE | re.MULTILINE,
    )
    for m in sorted([*pat.finditer(sql_text), *update.finditer(sql_text)], key=lambda x: x.start()):
        if m.re is update:
            for row in reversed(rows):
                if row.get(m[2]) == m[3]:
                    for assignment in split_sql_fields(m[1]):
                        key, _, value = assignment.partition("=")
                        if re.fullmatch(r"\d+|'(?:[^']|'')*'(?:::jsonb)?", value.strip()):
                            row[key.strip()] = decode_sql_value(value)
                    break
            continue
        cols = [c.strip() for c in m.group(1).split(",")]
        for tup in split_sql_tuples(m.group(2)):
            vals = [decode_sql_value(f) for f in split_sql_fields(tup)]
            if len(vals) == len(cols):
                rows.append(dict(zip(cols, vals)))
    return rows


def compare_seed_against_sql(
    label: str,
    sql_text: str,
    packs: dict[str, dict[str, Any]],
    stickers: dict[str, dict[str, Any]],
    items: dict[str, dict[str, Any]],
    errors: list[str],
) -> tuple[int, int, int]:
    sql_packs = {r["id"]: r for r in parse_sql_inserts(sql_text, "sticker_packs")}
    sql_stickers = {r["item_key"]: r for r in parse_sql_inserts(sql_text, "sticker_items")}
    sql_items = {r["id"]: r for r in parse_sql_inserts(sql_text, "shop_items")}

    for pid, pack in sorted(packs.items()):
        sp = sql_packs.get(pid)
        if not sp:
            errors.append(f"[{label}] Missing sticker_pack '{pack['slug']}' ({pid})")
            continue
        for fld in (
            "slug",
            "category",
            "regular_price_fish",
            "pro_price_fish",
            "is_pro_exclusive",
            "status",
            "sort_order",
            "title_i18n",
            "description_i18n",
        ):
            if sp.get(fld) != pack.get(fld):
                errors.append(
                    f"[{label}] sticker_pack '{pack['slug']}'.{fld} mismatch: "
                    f"json={pack.get(fld)!r} vs sql={sp.get(fld)!r}"
                )

    for ik, st in sorted(stickers.items()):
        ss = sql_stickers.get(ik)
        if not ss:
            errors.append(f"[{label}] Missing sticker_item '{ik}'")
            continue
        if ss.get("pack_id") != st["pack_id"] or ss.get("is_mood_eligible") != st["is_mood_eligible"]:
            errors.append(
                f"[{label}] sticker_item '{ik}' mismatch: "
                f"json={(st['pack_id'], st['is_mood_eligible'])} vs "
                f"sql={(ss.get('pack_id'), ss.get('is_mood_eligible'))}"
            )

    for iid, it in sorted(items.items()):
        si = sql_items.get(iid)
        if not si:
            errors.append(f"[{label}] Missing shop_item '{iid}'")
            continue
        for fld in (
            "kind",
            "asset_key",
            "regular_price_fish",
            "pro_price_fish",
            "is_pro_exclusive",
            "title_i18n",
            "description_i18n",
        ):
            if si.get(fld) != it.get(fld):
                errors.append(
                    f"[{label}] shop_item '{iid}'.{fld} mismatch: "
                    f"json={it.get(fld)!r} vs sql={si.get(fld)!r}"
                )

    return len(sql_packs), len(sql_stickers), len(sql_items)


def check_seed_sql_consistency(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("seed_sql_consistency")
    packs, stickers, items, _ = load_seed_data(repo)

    mig_files = sorted(p for p in (repo / "supabase" / "migrations").glob("*.sql") if not p.name.startswith("._"))
    seed_sql_path = repo / "supabase" / "seed.sql"
    boot_sql_path = repo / "supabase" / "bootstrap.sql"

    migrations_plus_seed = "\n".join(
        [p.read_text("utf-8") for p in mig_files] + [seed_sql_path.read_text("utf-8")]
    )
    boot_sql = boot_sql_path.read_text("utf-8")

    mp, ms, mi = compare_seed_against_sql(
        "migrations+seed.sql", migrations_plus_seed, packs, stickers, items, res.errors
    )
    bp, bs, bi = compare_seed_against_sql(
        "bootstrap.sql", boot_sql, packs, stickers, items, res.errors
    )

    # Scan all SQL JSONB i18n literals for whitespace or CJK-in-Latin defects
    for sql_file in [*mig_files, seed_sql_path, boot_sql_path]:
        txt = sql_file.read_text("utf-8")
        for m in re.finditer(r"'(\{[^']*\"en\"[^']*\})'::jsonb", txt):
            raw_j = m.group(1).replace("''", "'")
            try:
                obj = json.loads(raw_j)
            except json.JSONDecodeError:
                continue
            if not isinstance(obj, dict):
                continue
            for lang, val in obj.items():
                if not isinstance(val, str):
                    continue
                if val != val.strip():
                    res.errors.append(
                        f"Untrimmed i18n string in {sql_file.relative_to(repo)} ({lang}): {val!r}"
                    )
                if lang in LATIN_LANGS and CJK_RE.search(val):
                    res.errors.append(
                        f"Unexpected CJK in Latin locale in {sql_file.relative_to(repo)} ({lang}): {val!r}"
                    )

    res.details = {
        "migrations_plus_seed_rows": {"packs": mp, "stickers": ms, "shop_items": mi},
        "bootstrap_rows": {"packs": bp, "stickers": bs, "shop_items": bi},
    }
    return res


def check_artwork_and_media(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("artwork_and_media")
    shared_art_dir = repo / "shared" / "artwork"
    ios_res = repo / "ios" / "PenguinJournal" / "PenguinJournal" / "Resources"
    xcassets = ios_res / "Assets.xcassets"

    shared_pngs = {p.stem: p for p in shared_art_dir.glob("*.png") if not p.name.startswith("._")}
    ios_imagesets: dict[str, pathlib.Path | None] = {}
    for imdir in xcassets.glob("*.imageset"):
        if not imdir.is_dir() or imdir.name.startswith("._"):
            continue
        pngs = sorted(p for p in imdir.glob("*.png") if not p.name.startswith("._"))
        ios_imagesets[imdir.stem] = pngs[0] if pngs else None

    # AppIcon lives in AppIcon.appiconset on iOS
    shared_non_icon = {k: v for k, v in shared_pngs.items() if k != "AppIcon"}
    only_shared = sorted(set(shared_non_icon) - set(ios_imagesets))
    only_ios = sorted(set(ios_imagesets) - set(shared_non_icon))
    if only_shared:
        res.errors.append(f"Artwork in shared/artwork missing from iOS Assets.xcassets: {only_shared}")
    if only_ios:
        res.errors.append(f"iOS imagesets missing from shared/artwork: {only_ios}")

    for name in sorted(set(shared_non_icon) & set(ios_imagesets)):
        ipng = ios_imagesets[name]
        if ipng is None:
            res.errors.append(f"iOS imageset '{name}.imageset' has no PNG file")
        elif shared_non_icon[name].read_bytes() != ipng.read_bytes():
            res.errors.append(f"Artwork PNG byte mismatch for '{name}'")

    appicon_shared = shared_art_dir / "AppIcon.png"
    appicon_ios = xcassets / "AppIcon.appiconset" / "AppIcon.png"
    if not appicon_shared.is_file() or not appicon_ios.is_file():
        res.errors.append("Missing AppIcon.png in shared/artwork or iOS AppIcon.appiconset")
    elif appicon_shared.read_bytes() != appicon_ios.read_bytes():
        res.errors.append("AppIcon.png byte mismatch between shared/artwork and iOS AppIcon.appiconset")

    # Every seed sticker item_key and shop item asset_key must have artwork on both sides
    _, stickers, items, _ = load_seed_data(repo)
    for ik in sorted(stickers):
        if ik not in shared_non_icon:
            res.errors.append(f"Sticker item_key '{ik}' missing from shared/artwork/")
        if ik not in ios_imagesets:
            res.errors.append(f"Sticker item_key '{ik}' missing from iOS Assets.xcassets")

    for iid, it in sorted(items.items()):
        ak = it.get("asset_key", "")
        if not ak:
            res.errors.append(f"Shop item '{iid}' has empty asset_key")
            continue
        if ak not in shared_non_icon:
            res.errors.append(f"Shop item '{iid}' asset_key '{ak}' missing from shared/artwork/")
        if ak not in ios_imagesets:
            res.errors.append(f"Shop item '{iid}' asset_key '{ak}' missing from iOS Assets.xcassets")

    # Fonts & Sounds byte equality
    media_counts: dict[str, int] = {}
    for sub, ios_sub in (("fonts", "Fonts"), ("sounds", "Sounds")):
        s_map = {
            p.name: p.read_bytes()
            for p in (repo / "shared" / sub).iterdir()
            if p.is_file() and not p.name.startswith(".")
        }
        i_map = {
            p.name: p.read_bytes()
            for p in (ios_res / ios_sub).iterdir()
            if p.is_file() and not p.name.startswith(".")
        }
        if sorted(s_map) != sorted(i_map):
            res.errors.append(
                f"{sub} file set mismatch: shared={sorted(s_map)}, ios={sorted(i_map)}"
            )
        for fname in sorted(set(s_map) & set(i_map)):
            if s_map[fname] != i_map[fname]:
                res.errors.append(f"{sub}/{fname} byte mismatch between shared and iOS")
        media_counts[sub] = len(s_map)

    res.details = {
        "shared_artwork_pngs": len(shared_pngs),
        "ios_imagesets": len(ios_imagesets),
        **media_counts,
    }
    return res


def check_colors_consistency(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("colors_consistency")
    colors_path = repo / "shared" / "colors.json"
    xcassets = repo / "ios" / "PenguinJournal" / "PenguinJournal" / "Resources" / "Assets.xcassets"
    design_swift = repo / "ios" / "PenguinJournal" / "PenguinJournal" / "DesignSystem.swift"
    palette_kt = (
        repo
        / "android"
        / "core"
        / "designsystem"
        / "src"
        / "main"
        / "kotlin"
        / "com"
        / "peelpage"
        / "penguinjournal"
        / "core"
        / "designsystem"
        / "theme"
        / "Palette.kt"
    )

    colors: dict[str, dict[str, str]] = json.loads(colors_path.read_text("utf-8"))
    for tok, vals in sorted(colors.items()):
        for mode in ("light", "dark"):
            v = vals.get(mode, "")
            if not HEX_COLOR_RE.match(v):
                res.errors.append(f"shared/colors.json invalid {mode} hex for '{tok}': {v!r}")

    # 1. iOS Assets.xcassets/*.colorset
    ios_colorsets = {p.stem: p for p in xcassets.glob("*.colorset") if p.is_dir()}
    if set(colors) != set(ios_colorsets):
        res.errors.append(
            f"iOS colorset mismatch: only_in_shared={sorted(set(colors) - set(ios_colorsets))}, "
            f"only_in_ios={sorted(set(ios_colorsets) - set(colors))}"
        )

    def parse_ios_comp(c: Any) -> int:
        if isinstance(c, str) and c.lower().startswith("0x"):
            return int(c, 16)
        return round(float(c) * 255)

    for tok, vals in sorted(colors.items()):
        cjson = xcassets / f"{tok}.colorset" / "Contents.json"
        if not cjson.is_file():
            continue
        data = json.loads(cjson.read_text("utf-8"))
        ios_light = ios_dark = None
        for entry in data.get("colors", []):
            comps = entry["color"]["components"]
            r = parse_ios_comp(comps["red"])
            g = parse_ios_comp(comps["green"])
            b = parse_ios_comp(comps["blue"])
            a = round(float(comps.get("alpha", "1.0")) * 255)
            hx = f"0x{a:02X}{r:02X}{g:02X}{b:02X}"
            apps = entry.get("appearances", [])
            if any(ap.get("value") == "dark" for ap in apps):
                ios_dark = hx
            else:
                ios_light = hx
        exp_l = vals["light"].upper().replace("0X", "0x")
        exp_d = vals["dark"].upper().replace("0X", "0x")
        if ios_light != exp_l or ios_dark != exp_d:
            res.errors.append(
                f"iOS colorset '{tok}' mismatch: shared=({exp_l}, {exp_d}) vs ios=({ios_light}, {ios_dark})"
            )

    # 2. iOS DesignSystem.swift references
    if design_swift.is_file():
        ds_txt = design_swift.read_text("utf-8")
        for tok in sorted(colors):
            if f'Color("{tok}")' not in ds_txt:
                res.errors.append(f"iOS DesignSystem.swift missing Color(\"{tok}\") reference")
    else:
        res.errors.append("Missing iOS DesignSystem.swift")

    # 3. Android Palette.kt (sharedTokenColors, byTokenName, LightPeelColors, DarkPeelColors)
    if not palette_kt.is_file():
        res.errors.append("Missing Android Palette.kt")
        return res

    ptxt = palette_kt.read_text("utf-8")

    # Parse sharedTokenColors() mapping
    stc_match = re.search(r"fun sharedTokenColors\(\).*?linkedMapOf\((.*?)\n\s*\)", ptxt, re.S)
    stc_map: dict[str, str] = {}
    if stc_match:
        for m in re.finditer(r'"([^"]+)"\s+to\s+(\w+)', stc_match.group(1)):
            stc_map[m.group(1)] = m.group(2)
    else:
        res.errors.append("Android Palette.kt missing sharedTokenColors() mapping")

    # Parse byTokenName() mapping
    btn_match = re.search(r"fun byTokenName\(name: String\): Color = when \(name\) \{(.*?)\n\s*\}", ptxt, re.S)
    btn_map: dict[str, str] = {}
    if btn_match:
        for line in btn_match.group(1).splitlines():
            m = re.search(r"(.+?)\s*->\s*(\w+)", line)
            if m and "else" not in m.group(1):
                prop = m.group(2)
                for tok in re.findall(r'"([^"]+)"', m.group(1)):
                    btn_map[tok] = prop
    else:
        res.errors.append("Android Palette.kt missing byTokenName() mapping")

    def parse_palette_block(val_name: str) -> dict[str, str]:
        m = re.search(rf"val {val_name} = PeelColors\((.*?)\n\)", ptxt, re.S)
        if not m:
            res.errors.append(f"Android Palette.kt missing {val_name} definition")
            return {}
        return {
            fm.group(1): fm.group(2).upper().replace("0X", "0x")
            for fm in re.finditer(r"(\w+)\s*=\s*Color\((0x[0-9A-Fa-f]+)\)", m.group(1))
        }

    android_light = parse_palette_block("LightPeelColors")
    android_dark = parse_palette_block("DarkPeelColors")

    if stc_map and set(stc_map) != set(colors):
        res.errors.append(
            f"Android Palette.sharedTokenColors() token set mismatch: "
            f"missing={sorted(set(colors) - set(stc_map))}, extra={sorted(set(stc_map) - set(colors))}"
        )

    for tok, vals in sorted(colors.items()):
        exp_l = vals["light"].upper().replace("0X", "0x")
        exp_d = vals["dark"].upper().replace("0X", "0x")
        prop = btn_map.get(tok)
        if not prop:
            res.errors.append(f"Android Palette.byTokenName() missing token '{tok}'")
            continue
        if stc_map and stc_map.get(tok) != prop:
            res.errors.append(
                f"Android Palette token '{tok}' maps to '{prop}' in byTokenName() "
                f"but '{stc_map.get(tok)}' in sharedTokenColors()"
            )
        al = android_light.get(prop)
        ad = android_dark.get(prop)
        if al != exp_l or ad != exp_d:
            res.errors.append(
                f"Android Palette '{tok}' ({prop}) mismatch: "
                f"shared=({exp_l}, {exp_d}) vs android=({al}, {ad})"
            )

    res.details = {
        "shared_tokens": len(colors),
        "ios_colorsets": len(ios_colorsets),
        "android_verified_tokens": len(stc_map),
    }
    return res


def normalize_idempotent_ddl(sql: str) -> str:
    """Normalize idempotent DDL wrappers used in bootstrap.sql for 0001..0004 comparison."""
    s = re.sub(r"\bcreate table if not exists\b", "create table", sql, flags=re.IGNORECASE)
    s = re.sub(
        r"\bcreate (unique )?index if not exists\b", r"create \1index", s, flags=re.IGNORECASE
    )
    out: list[str] = []
    for line in s.splitlines():
        if re.match(r"^\s*drop (policy|trigger|function) if exists\b", line, flags=re.IGNORECASE):
            continue
        out.append(line.rstrip())
    return "\n".join(out).strip()


def normalize_0001_bootstrap(sql: str) -> str:
    """Normalize the two intentional idempotency adaptations in bootstrap.sql's 0001 section."""
    s = normalize_idempotent_ddl(sql)
    # 1. Seeded config row uses on conflict do nothing in bootstrap
    s = re.sub(
        r"'\)'\s*\n\s*on conflict \(config_key\) do nothing;",
        "');",
        s,
        flags=re.IGNORECASE,
    )
    s = re.sub(
        r"unavailable'\)\s*\non conflict \(config_key\) do nothing;",
        "unavailable');",
        s,
        flags=re.IGNORECASE,
    )
    # 2. app_mode was removed in later migrations, so bootstrap omits it from initial grant list
    s = s.replace(
        "grant update (locale, last_active_at, apple_sub) on public.user_profiles to authenticated;",
        "grant update (locale, app_mode, last_active_at, apple_sub) on public.user_profiles to authenticated;",
    )
    return s


def check_supabase_bootstrap_sync(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("supabase_bootstrap_sync")
    migs_dir = repo / "supabase" / "migrations"
    boot_path = repo / "supabase" / "bootstrap.sql"
    seed_path = repo / "supabase" / "seed.sql"

    mig_files = sorted(p for p in migs_dir.glob("*.sql") if not p.name.startswith("._"))
    if not mig_files:
        res.errors.append("No migration files found in supabase/migrations/")
        return res

    boot_text = boot_path.read_text("utf-8")
    first_line = boot_text.splitlines()[0] if boot_text else ""

    first_num = mig_files[0].name.split("_", 1)[0]
    latest_num = mig_files[-1].name.split("_", 1)[0]
    expected_range = f"Migrations {first_num}..{latest_num}"
    if expected_range not in first_line:
        res.errors.append(
            f"bootstrap.sql line 1 header '{first_line}' does not match latest range '{expected_range}'"
        )

    section_re = re.compile(r"^-- =+\n-- (MIGRATION|SEED): (.+?)\n-- =+\n", re.MULTILINE)
    matches = list(section_re.finditer(boot_text))
    boot_migrations: list[str] = []
    boot_sections: dict[tuple[str, str], str] = {}

    for idx, m in enumerate(matches):
        kind = m.group(1)
        label = m.group(2).strip()
        start = m.end()
        end = matches[idx + 1].start() if idx + 1 < len(matches) else len(boot_text)
        body = boot_text[start:end].strip()
        boot_sections[(kind, label)] = body
        if kind == "MIGRATION":
            boot_migrations.append(label)

    expected_mig_names = [p.name for p in mig_files]
    if boot_migrations != expected_mig_names:
        missing = [n for n in expected_mig_names if n not in boot_migrations]
        extra = [n for n in boot_migrations if n not in expected_mig_names]
        res.errors.append(
            f"bootstrap.sql migration list/order mismatch: missing={missing}, extra={extra}, "
            f"boot_order={boot_migrations}"
        )

    # Compare each migration body
    for mp in mig_files:
        body = boot_sections.get(("MIGRATION", mp.name))
        if body is None:
            continue
        raw = mp.read_text("utf-8").strip()
        prefix_num = int(mp.name.split("_", 1)[0])
        if prefix_num >= 5:
            if body != raw:
                diff = list(
                    difflib.unified_diff(
                        raw.splitlines(), body.splitlines(), fromfile=mp.name, tofile="bootstrap.sql", n=1
                    )
                )
                snippet = "\n".join(diff[:12])
                res.errors.append(f"bootstrap.sql out of sync with {mp.name}:\n{snippet}")
        elif prefix_num == 1:
            if normalize_0001_bootstrap(body) != normalize_idempotent_ddl(raw):
                res.errors.append(f"bootstrap.sql 0001 section drifted from {mp.name}")
        else:
            if normalize_idempotent_ddl(body) != normalize_idempotent_ddl(raw):
                res.errors.append(f"bootstrap.sql {mp.name} section drifted from migration file")

    # Compare seed.sql section
    seed_sections = [
        (label, body) for (kind, label), body in boot_sections.items() if kind == "SEED"
    ]
    if not seed_sections:
        res.errors.append("bootstrap.sql missing SEED section for supabase/seed.sql")
    else:
        seed_raw = seed_path.read_text("utf-8").strip()
        if seed_sections[0][1] != seed_raw:
            res.errors.append("bootstrap.sql SEED section drifted from supabase/seed.sql")

    res.details = {
        "migration_count": len(mig_files),
        "latest_migration": mig_files[-1].name,
        "header_range": expected_range,
    }
    return res


def check_domain_golden(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("domain_golden")
    golden_path = repo / "shared" / "tests" / "domain-golden.json"
    if not golden_path.is_file():
        res.errors.append("Missing shared/tests/domain-golden.json")
        return res
    try:
        data = json.loads(golden_path.read_text("utf-8"))
    except json.JSONDecodeError as exc:
        res.errors.append(f"Invalid JSON in shared/tests/domain-golden.json: {exc}")
        return res

    required_suites = [
        "rewards",
        "dualPrice",
        "itemPricing",
        "rewardRules",
        "streaks",
        "dailyQuests",
        "gacha",
        "penguinLeveling",
        "penguinCare",
        "worldAtmosphere",
        "adventures",
        "policies",
        "canvas",
        "skeletonFK",
    ]
    suite_counts: dict[str, int] = {}
    if data.get("schemaVersion") != 1:
        res.errors.append(f"Expected domain-golden.json schemaVersion == 1, got {data.get('schemaVersion')!r}")
    for suite in required_suites:
        entries = data.get(suite)
        if not isinstance(entries, list) or len(entries) == 0:
            res.errors.append(f"domain-golden.json suite '{suite}' missing or empty")
        else:
            suite_counts[suite] = len(entries)

    res.details = {
        "schemaVersion": data.get("schemaVersion"),
        "suites": len(suite_counts),
        "total_vectors": sum(suite_counts.values()),
    }
    return res


def check_android_branding_and_security_hygiene(repo: pathlib.Path) -> CheckResult:
    res = CheckResult("android_branding_and_security_hygiene")
    shared_dir = repo / "shared" / "copy"
    copy_rows: dict[str, list[str]] = {}
    for p in sorted(p for p in shared_dir.glob("*.tsv") if not p.name.startswith("._")):
        lines = p.read_text("utf-8").splitlines()
        for line in lines[1:]:
            cols = line.split("\t")
            if len(cols) == 8:
                copy_rows[cols[0]] = cols[1:]

    apple_strict_re = re.compile(
        r"\b(iCloud|App Store|Face ID|Touch ID|Apple Intelligence|Sign in with Apple|Apple ID|StoreKit|WidgetKit)\b"
    )
    device_re = re.compile(r"\b(iPhone|iPad)\b")

    android_kt_files = [
        p
        for p in sorted((repo / "android").glob("**/src/main/**/*.kt"))
        if "/build/" not in str(p) and not p.name.startswith("._")
    ]

    checked_calls = 0
    for kt in android_kt_files:
        text = kt.read_text("utf-8", errors="ignore")
        rel = kt.relative_to(repo)
        for m in re.finditer(
            r'(L10n\.(?:text|format|deviceAdaptedText)\s*\(\s*|PaywallPerkItem\([^)]*,\s*)"([a-zA-Z0-9_.-]+)"',
            text,
        ):
            call_kind = m.group(1)
            key = m.group(2)
            vals = copy_rows.get(key)
            if not vals:
                continue
            checked_calls += 1
            joined = " | ".join(vals)
            if apple_strict_re.search(joined):
                line_no = text[: m.start()].count("\n") + 1
                res.errors.append(
                    f"{rel}:{line_no} references Apple-branded copy key '{key}' in Android UI"
                )
            if "deviceAdaptedText" not in call_kind and device_re.search(joined):
                line_no = text[: m.start()].count("\n") + 1
                res.errors.append(
                    f"{rel}:{line_no} references iPhone/iPad copy key '{key}' without L10n.deviceAdaptedText"
                )

        if "fallbackToDestructiveMigration" in text:
            res.errors.append(f"{rel} uses fallbackToDestructiveMigration() (risk of silent local diary wipe)")

    manifest_path = repo / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    manifest = manifest_path.read_text("utf-8") if manifest_path.is_file() else ""
    if 'android:allowBackup="false"' not in manifest:
        res.errors.append('android/app/src/main/AndroidManifest.xml must set android:allowBackup="false"')
    if "android:dataExtractionRules=" not in manifest:
        res.errors.append("android/app/src/main/AndroidManifest.xml must declare android:dataExtractionRules")
    if "android:fullBackupContent=" not in manifest:
        res.errors.append("android/app/src/main/AndroidManifest.xml must declare android:fullBackupContent")

    gradle_path = repo / "android" / "app" / "build.gradle.kts"
    gradle_txt = gradle_path.read_text("utf-8") if gradle_path.is_file() else ""
    if "isMinifyEnabled = true" not in gradle_txt:
        res.errors.append("android/app/build.gradle.kts must enable isMinifyEnabled = true for release builds")
    if "isShrinkResources = true" not in gradle_txt:
        res.errors.append("android/app/build.gradle.kts must enable isShrinkResources = true for release builds")

    res.details = {
        "android_kt_files": len(android_kt_files),
        "checked_l10n_calls": checked_calls,
    }
    return res


def main() -> int:
    parser = argparse.ArgumentParser(description="Verify PeelPage cross-platform contracts.")
    parser.add_argument(
        "--repo-root",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent,
        help="Repository root directory",
    )
    parser.add_argument(
        "--strict-dead-keys",
        action="store_true",
        help="Fail if any unused localization keys are detected in shared/copy/*.tsv",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        help="Print machine-readable JSON report instead of human-readable summary",
    )
    args = parser.parse_args()
    repo = args.repo_root.resolve()

    results = [
        check_copy_tsvs(repo, strict_dead_keys=args.strict_dead_keys),
        check_seed_catalog_single_source(repo),
        check_seed_jsons_and_ios_sync(repo),
        check_seed_sql_consistency(repo),
        check_artwork_and_media(repo),
        check_colors_consistency(repo),
        check_supabase_bootstrap_sync(repo),
        check_domain_golden(repo),
        check_android_branding_and_security_hygiene(repo),
    ]

    failed = [r for r in results if not r.ok]

    if args.json:
        payload = {
            "ok": len(failed) == 0,
            "checks": [
                {
                    "name": r.name,
                    "ok": r.ok,
                    "errors": r.errors,
                    "warnings": r.warnings,
                    "details": r.details,
                }
                for r in results
            ],
        }
        print(json.dumps(payload, ensure_ascii=False, indent=2))
        return 0 if not failed else 1

    print("=== PeelPage Cross-Platform Contract Verification ===")
    for r in results:
        status = "PASS" if r.ok else "FAIL"
        summary_items = []
        for k, v in r.details.items():
            if k == "dead_keys_by_file":
                continue
            summary_items.append(f"{k}={v}")
        summary = ", ".join(summary_items)
        print(f"[{status}] {r.name}: {summary}")
        for err in r.errors:
            print(f"  ERROR: {err}")
        for warn in r.warnings:
            print(f"  WARN:  {warn}")

    # Always emit dead-key inventory cleanly for localization maintenance
    copy_res = results[0]
    dead_by_file: dict[str, list[str]] = copy_res.details.get("dead_keys_by_file", {})
    dead_total = copy_res.details.get("dead_key_count", 0)
    print(f"\n--- Dead Copy Key Inventory ({dead_total} unused / {copy_res.details.get('total_keys', 0)} total) ---")
    if dead_total == 0:
        print("  (none)")
    else:
        for fname, keys in sorted(dead_by_file.items()):
            print(f"  {fname} ({len(keys)}): {', '.join(keys)}")

    print(
        f"\nResult: {len(results) - len(failed)}/{len(results)} contract checks passed"
        + ("" if not failed else f" ({len(failed)} failed)")
    )
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())
