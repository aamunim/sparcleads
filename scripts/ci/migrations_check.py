#!/usr/bin/env python3
"""Migration rules (§0.12.1, §0.12.2):
- names are YYYYMMDDHHMMSS_name.sql;
- a migration listed in supabase/migrations/.applied.sha256 is never edited or deleted;
- each migration has supabase/rollback/<same name>, or its first lines say "-- irreversible: <reason>".

`--record` appends the current checksums of all migrations (used by db-deploy after staging).
"""
import hashlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MIG = ROOT / "supabase" / "migrations"
RB = ROOT / "supabase" / "rollback"
LEDGER = MIG / ".applied.sha256"
NAME = re.compile(r"^\d{14}_[a-z0-9_]+\.sql$")


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def ledger() -> dict:
    if not LEDGER.exists():
        return {}
    out = {}
    for line in LEDGER.read_text().splitlines():
        if line.strip():
            digest, name = line.split()
            out[name] = digest
    return out


def main() -> int:
    applied = ledger()
    files = sorted(MIG.glob("*.sql"))
    if "--record" in sys.argv:
        lines = [f"{sha(p)}  {p.name}" for p in files]
        LEDGER.write_text("\n".join(lines) + "\n")
        print(f"recorded {len(lines)} migration checksum(s)")
        return 0
    errors = []
    for name, digest in applied.items():
        p = MIG / name
        if not p.exists():
            errors.append(f"{name}: applied migration was deleted")
        elif sha(p) != digest:
            errors.append(f"{name}: applied migration was edited; put the change in a new migration")
    for p in files:
        if not NAME.match(p.name):
            errors.append(f"{p.name}: name must be YYYYMMDDHHMMSS_lower_snake.sql")
        head = "\n".join(p.read_text(encoding="utf-8").splitlines()[:5]).lower()
        if not (RB / p.name).exists() and "-- irreversible:" not in head:
            errors.append(f"{p.name}: add supabase/rollback/{p.name} or a '-- irreversible: <reason>' line")
    for p in sorted(RB.glob("*.sql")):
        if not (MIG / p.name).exists():
            errors.append(f"rollback/{p.name}: no migration with this name")
    for e in errors:
        print("migrations:", e)
    print(f"migrations: {len(files)} file(s), {len(applied)} applied, {len(errors)} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
