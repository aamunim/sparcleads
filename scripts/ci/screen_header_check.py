#!/usr/bin/env python3
"""Every app screen has a header (D223).

A composable named *Screen must draw the shared header: call AtScreen(...) or AtTopBar(...), or
call another function that does (followed through any depth, e.g. a ScreenFrame helper or the
sign-in AuthPage). New screens get the header automatically when they start from AtScreen, and
this check fails the build when one is added without it.

A screen that must not have a header goes in ALLOWED with the reason.

Usage: screen_header_check.py [ROOT]   (ROOT defaults to the repository root)
"""
import re
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[2]

HEADERS = {"AtScreen", "AtTopBar"}

ALLOWED = {
    "LoadingScreen": "the start-up mark only, shown for a moment before anything else",
    "SignInScreen": "the sign-in page has the large brand top instead of a bar",
}

FUN = re.compile(r"^(?:(?:private|internal|public) )?fun (?:<[^>]+> )?(\w+)\(", re.M)
CALL = re.compile(r"\b([A-Z]\w*)\s*[({]")


def functions(text: str) -> dict:
    """Top-level functions and their bodies (up to the next closing brace in column 0)."""
    out = {}
    for m in FUN.finditer(text):
        end = re.search(r"^}", text[m.end():], re.M)
        body = text[m.end(): m.end() + (end.start() if end else len(text))]
        out.setdefault(m.group(1), []).append(body)
    return out


def scan(root: Path) -> list:
    bodies = {}
    for path in sorted((root / "android").rglob("*.kt")):
        p = str(path)
        if "/build/" in p or "/src/test/" in p or "/src/androidTest/" in p:
            continue
        for name, bs in functions(path.read_text(encoding="utf-8")).items():
            bodies.setdefault(name, []).extend((path, b) for b in bs)
    calls = {n: {c for _, b in bs for c in CALL.findall(b)} for n, bs in bodies.items()}
    has_header = set(HEADERS)
    changed = True
    while changed:
        changed = False
        for name, called in calls.items():
            if name not in has_header and called & has_header:
                has_header.add(name)
                changed = True
    problems = []
    for name, bs in sorted(bodies.items()):
        if not name.endswith("Screen") or name in has_header or name in ALLOWED:
            continue
        path = bs[0][0].relative_to(root)
        problems.append(f"{path}: {name} has no header. Wrap it in AtScreen(title, onBack = ...) {{ ... }} or put AtTopBar(...) at its top.")
    return problems


def main() -> int:
    problems = scan(ROOT)
    for p in problems:
        print(p)
    print(f"screen headers: {len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
