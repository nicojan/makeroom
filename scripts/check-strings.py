#!/usr/bin/env python3
"""Fails when a user-facing string literal in MakeRoom/ has no key in Localizable.xcstrings.

Looks at Text("..."), Button/Label/Toggle/Picker/Section/TextField titles, String(localized: "..."),
.navigationTitle/.alert/.accessibility* literals, and LocalizedStringKey parameters such as title:/detail:/yes:/no:.
An interpolation (\\(x)) matches any one catalog placeholder (%lld, %@, %1$@ ...). Debug-only code is skipped.
Usage: scripts/check-strings.py   (exit 0 = every literal has a key and a zh-Hant value)
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOG = ROOT / "MakeRoom/Resources/Localizable.xcstrings"
LIT = r'"((?:[^"\\]|\\.)*)"'
PATTERNS = [
    re.compile(r'\b(?:Text|Button|Label|Toggle|Picker|Section|TextField|Link|Menu)\(\s*' + LIT),
    re.compile(r'String\(localized:\s*' + LIT),
    re.compile(r'\.(?:navigationTitle|alert|confirmationDialog|accessibilityLabel|accessibilityHint)\(\s*' + LIT),
    re.compile(r'\b(?:title|detail|yes|no|message|header|footer):\s*' + LIT),
    re.compile(r'^\s*case [^:\n]+:\s*' + LIT, re.M),
]


def normalise(text: str) -> str:
    """Interpolations and format specifiers both become one '%'."""
    out, depth, i = [], 0, 0
    while i < len(text):
        if text.startswith("\\(", i):
            depth, i = 1, i + 2
            while i < len(text) and depth:
                depth += {"(": 1, ")": -1}.get(text[i], 0)
                i += 1
            out.append("%")
        else:
            out.append(text[i])
            i += 1
    joined = "".join(out).replace('\\"', '"')
    return re.sub(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\df)", "%", joined)


def main() -> int:
    catalog = json.loads(CATALOG.read_text())["strings"]
    keys = {normalise(k): k for k in catalog}
    problems = []
    inspected = 0
    for path in sorted((ROOT / "MakeRoom").rglob("*.swift")):
        if "Debug" in path.parts:
            continue
        source = path.read_text()
        for pattern in PATTERNS:
            for match in pattern.finditer(source):
                literal = match.group(1)
                if not re.search(r"[A-Za-z]", re.sub(r"\\\(.*?\)", "", literal)):
                    continue
                # `case .x: "name"` also matches SF Symbol names; only sentences (spaces or interpolation) count there.
                if pattern.pattern.startswith("^") and " " not in literal and "\\(" not in literal:
                    continue
                inspected += 1
                key = keys.get(normalise(literal))
                line = source.count("\n", 0, match.start()) + 1
                if key is None:
                    problems.append(f"{path.relative_to(ROOT)}:{line}: no catalog key for {literal!r}")
                elif "zh-Hant" not in catalog[key].get("localizations", {}):
                    problems.append(f"{path.relative_to(ROOT)}:{line}: no zh-Hant value for {literal!r}")
    for problem in problems:
        print(problem)
    print(f"check-strings: inspected {inspected} literal(s), {len(problems)} problem(s)")
    if inspected == 0:
        print("check-strings: no literals inspected; the patterns match nothing, so this is a failure, not a pass")
        return 1
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
