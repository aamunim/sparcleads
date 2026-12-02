#!/usr/bin/env python3
"""Validate config-packs/packs/*.json (§0.12.2 job 6).

Fails on: schema errors, file name != pack_id, duplicate stage keys, a pipeline without a
'won' stage, and anything outside the product boundary (§0.13 additions): installment /
monthly / late-fee fee plans, an 'after confirmation' rule trigger, a self-update form.
"""
import json
import re
import sys
from pathlib import Path

from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parents[2]
SCHEMA = ROOT / "config-packs" / "schema" / "pack.schema.json"
PACKS = ROOT / "config-packs" / "packs"
FORBIDDEN_FEE_TYPES = {"installment", "monthly", "late_fee", "semester", "tuition"}
FORBIDDEN_TRIGGERS = {"after_confirmation", "admission_confirmed_after"}
FORBIDDEN_FORMS = {"self_update", "student_self_update"}


def boundary_errors(pack: dict) -> list:
    errs = []
    for plan in pack.get("fee_plans", []):
        if str(plan.get("type", "")).lower() in FORBIDDEN_FEE_TYPES:
            errs.append(f"fee plan type '{plan.get('type')}' is out of scope (Product boundary)")
    for rule in pack.get("rules", []):
        if str(rule.get("trigger", "")).lower() in FORBIDDEN_TRIGGERS:
            errs.append(f"rule trigger '{rule.get('trigger')}' is out of scope (Product boundary)")
    for field in pack.get("fields", []):
        if str(field.get("form", "")).lower() in FORBIDDEN_FORMS:
            errs.append(f"form '{field.get('form')}' is out of scope (Product boundary)")
    return errs


def check(path: Path, validator: Draft202012Validator) -> list:
    try:
        pack = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        return [f"not valid JSON: {e}"]
    errs = [f"{'/'.join(map(str, e.path)) or '(root)'}: {e.message}" for e in validator.iter_errors(pack)]
    if errs:
        return errs
    if path.stem != pack["pack_id"]:
        errs.append(f"file name must be {pack['pack_id']}.json")
    keys = [s["key"] for s in pack["pipeline"]]
    if len(keys) != len(set(keys)):
        errs.append("pipeline stage keys must be unique")
    if not any(s.get("kind") == "won" for s in pack["pipeline"]):
        errs.append("pipeline needs one stage with kind 'won' (Admitted)")
    return errs + boundary_errors(pack)


MIGRATIONS = ROOT / "supabase" / "migrations"
SEEDED = re.compile(r"'(\{\"pack_id\": .*?\]\})',", re.S)


def seeded_packs() -> dict:
    """Packs seeded into config_packs by migrations, keyed by (pack_id, version)."""
    out = {}
    for f in sorted(MIGRATIONS.glob("*.sql")):
        sql = f.read_text(encoding="utf-8")
        if "insert into public.config_packs" not in sql:
            continue
        for raw in SEEDED.findall(sql):
            pack = json.loads(raw)
            out[(pack["pack_id"], pack["version"])] = pack
    return out


def seed_errors(files: list) -> list:
    """The database must hold exactly what the pack files say (decisions D37)."""
    errs = []
    seeded = seeded_packs()
    for f in files:
        pack = json.loads(f.read_text(encoding="utf-8"))
        key = (pack.get("pack_id"), pack.get("version"))
        if key not in seeded:
            errs.append(f"{f.name}: version {key[1]} is not seeded by a migration")
        elif seeded[key] != pack:
            errs.append(f"{f.name}: differs from the copy seeded in the migration")
    return errs


def main(paths=None) -> int:
    validator = Draft202012Validator(json.loads(SCHEMA.read_text(encoding="utf-8")))
    files = [Path(p) for p in paths] if paths else sorted(PACKS.glob("*.json"))
    total = 0
    for f in files:
        for e in check(f, validator):
            print(f"{f.name}: {e}")
            total += 1
    if not paths:
        for e in seed_errors(files):
            print(f"config-packs: {e}")
            total += 1
    print(f"config-packs: {len(files)} pack(s), {total} problem(s)")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
