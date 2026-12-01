#!/usr/bin/env python3
"""Fail when a key lacks Bangla text, keys differ, or placeholders do not match (§1.31, D15)."""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PLACEHOLDER = re.compile(r"%(?:\d+\$)?[sdf]|\{[a-z_]+\}")
KEY = re.compile(r"^[a-z][a-z0-9_]*$")


def main() -> int:
    en = json.loads((ROOT / "i18n/en.json").read_text(encoding="utf-8"))
    bn = json.loads((ROOT / "i18n/bn.json").read_text(encoding="utf-8"))
    errors = []
    for key in sorted(set(en) | set(bn)):
        if not KEY.match(key):
            errors.append(f"{key}: key must be lower_snake_case")
        if key not in bn or not str(bn.get(key, "")).strip():
            errors.append(f"{key}: missing Bangla text")
            continue
        if key not in en or not str(en.get(key, "")).strip():
            errors.append(f"{key}: missing English text")
            continue
        if sorted(PLACEHOLDER.findall(en[key])) != sorted(PLACEHOLDER.findall(bn[key])):
            errors.append(f"{key}: placeholders differ between en and bn")
    for e in errors:
        print("i18n:", e)
    print(f"i18n: {len(en)} keys checked, {len(errors)} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
