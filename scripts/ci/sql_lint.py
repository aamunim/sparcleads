#!/usr/bin/env python3
"""Project SQL lint for supabase/migrations (§0.12.2 and its review additions).

Flags, per migration file:
  T1 create table without institution_id          (allow: -- lint: platform-table <name>)
  T2 create table without enable row level security in the same file
  F1 security definer function without set search_path
  G1 statement-level trigger                       (allow: -- lint: allow statement-trigger)
  I1 now() in an index predicate
  I2 unique constraint/index on a tenant table not starting with institution_id
                                                   (allow: -- lint: global-unique <index name>)
  P1 RLS policy that does not reference current_institution_id()  (allow: -- lint: platform-policy <name>)
Files already listed in .applied.sha256 are skipped: they cannot change anyway.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MIG = ROOT / "supabase" / "migrations"

STMT_SPLIT = re.compile(r";\s*(?=\n|$)")
CREATE_TABLE = re.compile(r"create\s+table\s+(?:if\s+not\s+exists\s+)?([\w.\"]+)\s*\((.*)\)", re.I | re.S)
RLS = re.compile(r"alter\s+table\s+(?:only\s+)?([\w.\"]+)\s+enable\s+row\s+level\s+security", re.I)
FUNC = re.compile(r"create\s+(?:or\s+replace\s+)?function\s+([\w.\"]+)", re.I)
TRIGGER_STMT = re.compile(r"create\s+(?:or\s+replace\s+)?trigger\s+(\w+).*for\s+each\s+statement", re.I | re.S)
INDEX = re.compile(r"create\s+(unique\s+)?index\s+(?:concurrently\s+)?(?:if\s+not\s+exists\s+)?(\w*)\s*on\s+(?:only\s+)?([\w.\"]+)[^(]*\(([^)]*)\)(.*)", re.I | re.S)
UNIQUE_CONSTRAINT = re.compile(r"unique\s*\(([^)]*)\)", re.I)
DROP_TABLE = re.compile(r"drop\s+table\s+(?:if\s+exists\s+)?([\w.\"]+)", re.I)
POLICY = re.compile(r"create\s+policy\s+\"?([\w ]+?)\"?\s+on\s+([\w.\"]+)", re.I)


def norm(name: str) -> str:
    name = name.replace('"', "").lower()
    return name.split(".")[-1]


def strip_comments(sql: str) -> str:
    sql = re.sub(r"/\*.*?\*/", "", sql, flags=re.S)
    return re.sub(r"--[^\n]*", "", sql)


def applied_files() -> set:
    f = MIG / ".applied.sha256"
    if not f.exists():
        return set()
    return {line.split()[-1] for line in f.read_text().splitlines() if line.strip()}


def lint_file(path: Path) -> list:
    raw = path.read_text(encoding="utf-8")
    allows = set(re.findall(r"--\s*lint:\s*([\w-]+(?:\s+[\w.]+)?)", raw))
    platform_tables = {a.split()[1] for a in allows if a.startswith("platform-table ")}
    platform_policies = {a.split(maxsplit=1)[1] for a in allows if a.startswith("platform-policy ")}
    global_unique = {a.split()[1] for a in allows if a.startswith("global-unique ")}
    sql = strip_comments(raw)
    statements = [s.strip() for s in STMT_SPLIT.split(sql) if s.strip()]
    rls_tables = {norm(m) for m in RLS.findall(sql)}
    errors = []
    tenant_tables = set()

    for s in statements:
        if m := CREATE_TABLE.match(s):
            t = norm(m.group(1))
            if re.search(r"\binstitution_id\b", m.group(2), re.I):
                tenant_tables.add(t)
                for cols in UNIQUE_CONSTRAINT.findall(m.group(2)):
                    if norm(cols.split(",")[0].strip()) != "institution_id":
                        errors.append(f"I2 unique({cols.strip()}) on tenant table {t} must start with institution_id")
            elif t not in platform_tables:
                errors.append(f"T1 table {t} has no institution_id (or mark: -- lint: platform-table {t})")
            if t not in rls_tables:
                errors.append(f"T2 table {t}: row level security is not enabled in this migration")

    for s in statements:
        low = s.lower()
        if FUNC.match(s) and "security definer" in low and not re.search(r"set\s+search_path", low):
            errors.append(f"F1 function {norm(FUNC.match(s).group(1))} is security definer without set search_path")
        if (m := TRIGGER_STMT.match(s)) and "statement-trigger" not in allows:
            errors.append(f"G1 trigger {m.group(1)} is statement-level")
        if m := INDEX.match(s):
            unique, index_name, table, cols, rest = m.groups()
            if re.search(r"where[^;]*\bnow\s*\(", rest, re.I):
                errors.append(f"I1 index on {norm(table)} uses now() in its predicate")
            if unique and norm(table) in tenant_tables | tenant_tables_global and index_name not in global_unique:
                if norm(cols.split(",")[0].strip()) != "institution_id":
                    errors.append(f"I2 unique index on tenant table {norm(table)} must start with institution_id")
        if m := POLICY.match(s):
            name = m.group(1).strip()
            if "current_institution_id()" not in low and name not in platform_policies:
                errors.append(f"P1 policy \"{name}\" on {norm(m.group(2))} does not use current_institution_id()")
    tenant_tables_global.update(tenant_tables)
    # a later migration that drops a table takes it out of the generated isolation tests
    for s in statements:
        if m := DROP_TABLE.match(s):
            tenant_tables_global.discard(norm(m.group(1)))
    return errors


tenant_tables_global: set = set()


def main() -> int:
    skip = applied_files()
    total = 0
    for path in sorted(MIG.glob("*.sql")):
        errs = lint_file(path)  # always parse so tenant tables are known for later files
        if path.name in skip:
            continue
        for e in errs:
            print(f"{path.relative_to(ROOT)}: {e}")
        total += len(errs)
    print(f"sql-lint: {total} problem(s)")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
