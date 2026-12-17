#!/usr/bin/env python3
"""Count test blocks whose assertions cannot fail for their names.

A "vacuous block" is a `test(` / `testWidgets(` block with zero `expect(`
calls, or where every `expect(` uses only a construction matcher
(`isA<...>()` or `isNotNull`) - the matcher says nothing about behaviour.

The count is compared against a checked-in, shrink-only baseline: the
baseline history may only decrease, so new vacuous blocks fail CI while
cleanups ratchet the gate down.
"""

import json
import re
import sys
from pathlib import Path

TEST_DIR = Path('test')
BASELINE = Path('scripts/test_assertion_baseline.json')

CONSTRUCTION_MATCHER = re.compile(r'^is(?:A<.*>\(\)|NotNull)$', re.DOTALL)
TEST_DECL = re.compile(r'\b(?:testWidgets|test)\s*\(')
EXPECT_DECL = re.compile(r'\b(?:expectLater|expect)\s*\(')


def strip_comments_and_strings(src: str) -> str:
    """Blank out comments and string literals, keeping offsets/newlines."""
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        nxt = src[i + 1] if i + 1 < n else ''
        # line comment
        if c == '/' and nxt == '/':
            while i < n and src[i] != '\n':
                out.append(' ')
                i += 1
            continue
        # block comment (Dart allows nesting)
        if c == '/' and nxt == '*':
            depth = 1
            out.append('  ')
            i += 2
            while i < n and depth:
                if src.startswith('/*', i):
                    depth += 1
                    out.append('  ')
                    i += 2
                elif src.startswith('*/', i):
                    depth -= 1
                    out.append('  ')
                    i += 2
                else:
                    out.append('\n' if src[i] == '\n' else ' ')
                    i += 1
            continue
        # raw string prefix
        raw = False
        if c in 'rR' and nxt in '\'"' and (i == 0 or not (src[i - 1].isalnum() or src[i - 1] == '_')):
            raw = True
            out.append(' ')
            i += 1
            c = src[i]
            nxt = src[i + 1] if i + 1 < n else ''
        # string literal
        if c in '\'"':
            quote = c
            delim = quote * 3 if src.startswith(quote * 3, i) else quote
            out.append(' ' * len(delim))
            i += len(delim)
            while i < n:
                if src.startswith(delim, i):
                    out.append(' ' * len(delim))
                    i += len(delim)
                    break
                ch = src[i]
                if ch == '\\' and not raw:
                    out.append('  ')
                    i += 2
                    continue
                out.append('\n' if ch == '\n' else ' ')
                i += 1
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def matching_close(code: str, open_idx: int) -> int:
    """Index of the paren closing the one at open_idx, or -1."""
    depth = 0
    for i in range(open_idx, len(code)):
        if code[i] == '(':
            depth += 1
        elif code[i] == ')':
            depth -= 1
            if depth == 0:
                return i
    return -1


def split_top_level(text: str) -> list[str]:
    """Split on commas outside (), [], {} and <>."""
    parts, depth, start = [], 0, 0
    for i, c in enumerate(text):
        if c in '([{<':
            depth += 1
        elif c in ')]}>':
            depth -= 1
        elif c == ',' and depth == 0:
            parts.append(text[start:i])
            start = i + 1
    parts.append(text[start:])
    return parts


def matcher_of(expect_args: str) -> str:
    segments = split_top_level(expect_args)
    return segments[1].strip() if len(segments) >= 2 else ''


def is_construction_matcher(matcher: str) -> bool:
    return bool(CONSTRUCTION_MATCHER.match(matcher))


def vacuous_block_count(code: str) -> int:
    count = 0
    for m in TEST_DECL.finditer(code):
        open_paren = code.index('(', m.start())
        close = matching_close(code, open_paren)
        if close < 0:
            continue
        body = code[open_paren:close]
        expects = []
        for e in EXPECT_DECL.finditer(body):
            e_open = body.index('(', e.start())
            e_close = matching_close(body, e_open)
            if e_close < 0:
                continue
            expects.append(matcher_of(body[e_open + 1:e_close]))
        if not expects or all(is_construction_matcher(mat) for mat in expects):
            count += 1
    return count


def count_all() -> tuple[int, dict[str, int]]:
    total = 0
    per_file = {}
    for path in sorted(TEST_DIR.rglob('*_test.dart')):
        blocks = vacuous_block_count(strip_comments_and_strings(path.read_text()))
        if blocks:
            per_file[str(path)] = blocks
            total += blocks
    return total, per_file


def load_baseline() -> list[dict]:
    if not BASELINE.exists():
        return []
    return json.loads(BASELINE.read_text()).get('entries', [])


def main() -> int:
    count, per_file = count_all()
    entries = load_baseline()

    if not entries:
        print(f'No baseline found. Measured vacuous test blocks: {count}')
        print(f'Create {BASELINE} with the current count to adopt the gate.')
        return 1

    previous = None
    for entry in entries:
        value = entry['max_vacuous_blocks']
        if previous is not None and value > previous:
            print(f"FAIL: baseline history is not shrink-only: {entry['date']} "
                  f'raised the cap from {previous} to {value}.')
            return 1
        previous = value

    allowed = entries[-1]['max_vacuous_blocks']
    print(f'Vacuous test blocks: {count} (baseline allows {allowed})')
    if count > allowed:
        print('FAIL: new vacuous test block(s). Give each named behaviour a '
              'matcher that fails when it breaks, or lower the baseline when '
              'cleaning up.')
        for path, n in sorted(per_file.items(), key=lambda kv: -kv[1]):
            print(f'  {n:4d}  {path}')
        return 1

    if count < allowed:
        print(f'Improved by {allowed - count}; lower {BASELINE} to {count} '
              'to ratchet the gate down.')
    print('PASS')
    return 0


if __name__ == '__main__':
    sys.exit(main())
