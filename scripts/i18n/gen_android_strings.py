#!/usr/bin/env python3
"""Generate Android strings.xml from i18n/en.json and i18n/bn.json (decisions D15).

Usage: gen_android_strings.py [--check]
--check exits 1 when the generated files differ from what is committed.
"""
import json
import sys
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "i18n"
OUT = ROOT / "android" / "core-i18n" / "src" / "main" / "res"
TARGETS = {"en": "values", "bn": "values-bn"}
HEADER = "<!-- GENERATED from /i18n/{lang}.json by scripts/i18n/gen_android_strings.py. Do not edit. -->"


def android_escape(text: str) -> str:
    text = escape(text).replace("\\", "\\\\").replace("'", "\\'").replace('"', '\\"')
    return text.replace("\n", "\\n")


def render(lang: str, strings: dict) -> str:
    lines = ['<?xml version="1.0" encoding="utf-8"?>', HEADER.format(lang=lang), "<resources>"]
    for key in sorted(strings):
        lines.append(f'    <string name="{key}">{android_escape(strings[key])}</string>')
    lines.append("</resources>")
    return "\n".join(lines) + "\n"


def main() -> int:
    check = "--check" in sys.argv
    stale = []
    for lang, folder in TARGETS.items():
        strings = json.loads((SRC / f"{lang}.json").read_text(encoding="utf-8"))
        path = OUT / folder / "strings.xml"
        content = render(lang, strings)
        if check:
            if not path.exists() or path.read_text(encoding="utf-8") != content:
                stale.append(str(path.relative_to(ROOT)))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
    if stale:
        print("Stale generated strings (run scripts/i18n/gen_android_strings.py):", *stale, sep="\n  ")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
