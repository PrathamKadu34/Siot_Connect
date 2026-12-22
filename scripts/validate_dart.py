"""Static sanity checks for Dart sources (runs without the Flutter SDK).

This is NOT a substitute for `flutter analyze`; it catches structural mistakes,
modularization violations, missing assets and accidental hardcoded credentials.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLIENT = ROOT / "client"
LIB = CLIENT / "lib"
TEST = CLIENT / "test"
MAX_LINES = 420

OPEN_TO_CLOSE = {"{": "}", "(": ")", "[": "]"}
CLOSE_TO_OPEN = {v: k for k, v in OPEN_TO_CLOSE.items()}


def strip_comments_and_strings(source: str) -> str:
    out: list[str] = []
    i = 0
    n = len(source)
    while i < n:
        c = source[i]
        nxt = source[i + 1] if i + 1 < n else ""
        if c == "/" and nxt == "/":
            while i < n and source[i] != "\n":
                i += 1
            continue
        if c == "/" and nxt == "*":
            i += 2
            while i < n - 1 and not (source[i] == "*" and source[i + 1] == "/"):
                i += 1
            i += 2
            continue
        if c in ("'", '"'):
            quote = c
            i += 1
            while i < n:
                if source[i] == "\\":
                    i += 2
                    continue
                if source[i] == quote:
                    i += 1
                    break
                i += 1
            out.append(" ")
            continue
        out.append(c)
        i += 1
    return "".join(out)


def check_balance(path: Path, source: str) -> list[str]:
    clean = strip_comments_and_strings(source)
    stack: list[tuple[str, int]] = []
    errors: list[str] = []
    for line_no, line in enumerate(clean.splitlines(), 1):
        for ch in line:
            if ch in OPEN_TO_CLOSE:
                stack.append((ch, line_no))
            elif ch in CLOSE_TO_OPEN:
                if not stack or stack[-1][0] != CLOSE_TO_OPEN[ch]:
                    errors.append(f"{path.relative_to(ROOT)}:{line_no}: unexpected '{ch}'")
                    break
                stack.pop()
    if stack:
        errors.append(f"{path.relative_to(ROOT)}:{stack[-1][1]}: unclosed '{stack[-1][0]}'")
    return errors


def main() -> int:
    errors: list[str] = []
    dart_files = sorted(LIB.rglob("*.dart")) + sorted(TEST.rglob("*.dart"))
    if not dart_files:
        return fail(["No Dart source files found"])

    for path in dart_files:
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        if len(lines) > MAX_LINES:
            errors.append(f"{path.relative_to(ROOT)}: {len(lines)} lines exceeds modular limit {MAX_LINES}")
        errors.extend(check_balance(path, text))
        # Verify every relative Dart import resolves to a real file.
        for match in re.finditer(r"""import\s+['"]([^'"]+)['"]""", text):
            target = match.group(1)
            if target.startswith(("dart:", "package:")):
                continue
            resolved = (path.parent / target).resolve()
            if not resolved.is_file():
                errors.append(f"{path.relative_to(ROOT)}: missing import '{target}'")
        # Guard against accidental hardcoded credentials in production source.
        if path.parent.name != "test" and re.search(r"(?i)(password|secret)\s*[:=]\s*['\"][^'\"]{6,}['\"]", text):
            errors.append(f"{path.relative_to(ROOT)}: possible hardcoded credential")

    for asset in ("permissions.json", "departments.json"):
        if not (CLIENT / "assets" / "shared" / asset).is_file():
            errors.append(f"Missing client asset assets/shared/{asset}")

    if not (CLIENT / "lib" / "main.dart").is_file():
        errors.append("Missing client/lib/main.dart")

    if errors:
        return fail(errors)

    print(f"PASS Dart static sanity ({len(dart_files)} files, balanced delimiters, modular sizes).")
    return 0


def fail(errors: list[str]) -> int:
    for error in errors:
        print(f"FAIL {error}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
