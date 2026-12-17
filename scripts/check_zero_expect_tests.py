#!/usr/bin/env python3
"""Fail on any test()/testWidgets() block that contains no expect().

A test block that awaits production code but asserts nothing cannot fail when
the behavior it names breaks -- it manufactures coverage. This check flags any
such block so the class cannot regress silently (see issue #1462).

Existing offenders are recorded in scripts/zero_expect_baseline.txt so the
gate can be introduced without fixing the whole backlog at once. The gate
fails when:
  * a zero-expect block exists that is not in the baseline (new offender), or
  * a baseline entry no longer matches any block (stale entry -- remove it).

Usage:
  python3 scripts/check_zero_expect_tests.py
  python3 scripts/check_zero_expect_tests.py --update-baseline

The parser is a brace/quote-aware heuristic: it skips comments and string
literals while locating each test call, then checks the whole invocation for
an expect(/expectLater( call. A test that asserts only through a helper
function is a false positive and belongs in the baseline.
"""

import argparse
import os
import re
import sys

TEST_DIR = "test"
BASELINE = os.path.join("scripts", "zero_expect_baseline.txt")

CALL_RE = re.compile(r"\b(test|testWidgets)\s*\(")
EXPECT_RE = re.compile(r"\bexpect(Later)?\s*\(")


def _skip_string(src, i):
    """Return the index just past the string literal starting at src[i]."""
    quote = src[i]
    triple = src.startswith(quote * 3, i)
    delim = quote * 3 if triple else quote
    i += len(delim)
    while i < len(src):
        if src[i] == "\\":
            i += 2
            continue
        if src.startswith(delim, i):
            return i + len(delim)
        i += 1
    return i


def _iter_test_calls(src):
    """Yield (offset, kind) for real test()/testWidgets() calls in src."""
    i = 0
    n = len(src)
    while i < n:
        ch = src[i]
        if ch == "/" and src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if ch == "/" and src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if ch in "'\"":
            i = _skip_string(src, i)
            continue
        m = CALL_RE.match(src, i)
        if m and (i == 0 or not (src[i - 1].isalnum() or src[i - 1] == "_")):
            yield m.start(), m.group(1)
            i = m.end()
            continue
        i += 1


def _call_end(src, open_paren):
    """Index of the ')' matching src[open_paren], quote/comment aware."""
    depth = 0
    i = open_paren
    n = len(src)
    while i < n:
        ch = src[i]
        if ch == "/" and src.startswith("//", i):
            j = src.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if ch == "/" and src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if ch in "'\"":
            i = _skip_string(src, i)
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return n - 1


def _test_label(invocation):
    """First string literal of the invocation, or a compact code snippet."""
    m = re.search(r"(['\"])(.*?)\1", invocation, re.S)
    if m:
        return re.sub(r"\s+", " ", m.group(2)).strip()
    return re.sub(r"\s+", " ", invocation[:60]).strip()


def find_offenders():
    offenders = []
    for root, _dirs, files in os.walk(TEST_DIR):
        for name in sorted(files):
            if not name.endswith("_test.dart"):
                continue
            path = os.path.join(root, name)
            with open(path, encoding="utf-8", errors="replace") as f:
                src = f.read()
            for offset, _kind in _iter_test_calls(src):
                open_paren = src.index("(", offset)
                end = _call_end(src, open_paren)
                invocation = src[offset:end + 1]
                if EXPECT_RE.search(invocation):
                    continue
                line = src.count("\n", 0, offset) + 1
                offenders.append((path.replace(os.sep, "/"), line, _test_label(invocation)))
    return offenders


def _key(path, label):
    return f"{path}::{label}"


def load_baseline():
    entries = set()
    if os.path.exists(BASELINE):
        with open(BASELINE, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#"):
                    entries.add(line)
    return entries


def write_baseline(offenders):
    with open(BASELINE, "w", encoding="utf-8") as f:
        f.write("# Known zero-expect test blocks (issue #1462).\n")
        f.write("# Format: <test file path>::<test label>. Burn this list down.\n")
        for path, _line, label in sorted(set((p, 0, l) for p, _ln, l in offenders)):
            f.write(_key(path, label) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--update-baseline", action="store_true")
    args = parser.parse_args()

    offenders = find_offenders()
    if args.update_baseline:
        write_baseline(offenders)
        print(f"Baseline updated with {len(offenders)} entries in {BASELINE}.")
        return 0

    baseline = load_baseline()
    current = {_key(path, label) for path, _line, label in offenders}
    new = sorted(current - baseline)
    stale = sorted(baseline - current)

    for entry in new:
        path, label = entry.split("::", 1)
        line = next(ln for p, ln, l in offenders if p == path and l == label)
        print(f"  FAIL: zero-expect test block at {path}:{line}: {label}")
    for entry in stale:
        print(f"  STALE baseline entry (block fixed or renamed, remove it): {entry}")

    if new or stale:
        print()
        print(
            f"FAILED: {len(new)} new zero-expect block(s), {len(stale)} stale "
            "baseline entr(ies). Add at least one expect() to each new block; "
            "run with --update-baseline only to record pre-existing debt."
        )
        return 1

    print(
        f"PASS: no new zero-expect test blocks "
        f"({len(current)} known offender(s) in the baseline)."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
