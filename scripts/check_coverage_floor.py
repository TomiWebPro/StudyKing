#!/usr/bin/env python3
"""Enforce a shrink-only line-coverage floor from an lcov report.

`coverage.yml` uploads the report to Codecov, but an upload alone never fails
a PR. This script parses the same `coverage/lcov.info` and fails when line
coverage drops below the checked-in floor.

The floor is a ratchet: `scripts/coverage_floor.json` keeps the history, and
the history may only go up (a floor can never be lowered), so regressions are
blocked while improvements can be recorded with a dated entry.
"""

import argparse
import json
import sys
from pathlib import Path

DEFAULT_LCOV = Path('coverage/lcov.info')
DEFAULT_FLOOR = Path('scripts/coverage_floor.json')


def line_coverage(lcov_path: Path) -> tuple[int, int]:
    """(hit, total) line counts from DA records."""
    hit = total = 0
    for line in lcov_path.read_text().splitlines():
        if not line.startswith('DA:'):
            continue
        parts = line[3:].split(',')
        if len(parts) < 2:
            continue
        total += 1
        if int(parts[1]) > 0:
            hit += 1
    return hit, total


def load_history(floor_path: Path) -> list[dict]:
    if not floor_path.exists():
        return []
    return json.loads(floor_path.read_text()).get('entries', [])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('lcov', nargs='?', type=Path, default=DEFAULT_LCOV)
    parser.add_argument('--baseline', type=Path, default=DEFAULT_FLOOR)
    args = parser.parse_args()

    if not args.lcov.exists():
        print(f'FAIL: no coverage report at {args.lcov}.')
        return 1

    hit, total = line_coverage(args.lcov)
    if total == 0:
        # An empty/parsed-to-nothing report must not pass: that is the
        # vacuous-gate pattern this floor exists to prevent.
        print(f'FAIL: {args.lcov} has no DA line records.')
        return 1
    measured = hit / total * 100

    entries = load_history(args.baseline)
    if not entries:
        print(f'No floor recorded. Measured line coverage: {measured:.2f}% '
              f'({hit}/{total}).')
        print(f'Create {args.baseline} with an entry for this baseline.')
        return 1

    previous = None
    for entry in entries:
        value = entry['floor_pct']
        if previous is not None and value < previous:
            print(f"FAIL: floor history is not shrink-only: {entry['date']} "
                  f'lowered the floor from {previous} to {value}.')
            return 1
        previous = value

    floor = entries[-1]['floor_pct']
    print(f'Line coverage: {measured:.2f}% ({hit}/{total}); floor: {floor}%')
    if measured < floor:
        print('FAIL: coverage regressed below the floor. Add tests for the '
              'dropped lines instead of lowering the floor.')
        return 1

    if measured >= floor + 1:
        print(f'Coverage is {measured - floor:.2f} points above the floor; '
              f'raise {args.baseline} with a dated entry to ratchet it.')
    print('PASS')
    return 0


if __name__ == '__main__':
    sys.exit(main())
