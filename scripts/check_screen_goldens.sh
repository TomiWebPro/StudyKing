#!/usr/bin/env bash
# Deterministic render/compare gate for the registry-driven screen goldens
# (test/features/screen_golden_matrix_test.dart, issue #2359).
#
# Golden PNGs are untracked fixtures (test/goldens/.gitignore), so CI has no
# committed baseline to compare against. Instead this script renders the whole
# matrix twice into two throwaway directories and requires the two runs to be
# byte-identical: any clock, random-id or unseeded dependency in a screen makes
# the second render differ and fails the gate. The in-test variant assertions
# (en != es, 375 != 1200, light != dark, 1.0x != 1.5x != 2.0x, RTL != LTR)
# run on both passes too.
#
# Usage: scripts/check_screen_goldens.sh [path-to-flutter]
set -euo pipefail

cd "$(dirname "$0")/.."

FLUTTER="${1:-flutter}"
TEST_FILE="test/features/screen_golden_matrix_test.dart"

out_a="$(mktemp -d)"
out_b="$(mktemp -d)"
trap 'rm -rf "$out_a" "$out_b"' EXIT

echo "== Render 1 =="
STUDYKING_SCREENSHOT_OUTPUT="$out_a" "$FLUTTER" test "$TEST_FILE"

echo "== Render 2 =="
STUDYKING_SCREENSHOT_OUTPUT="$out_b" "$FLUTTER" test "$TEST_FILE"

echo "== Compare =="
if ! diff -r "$out_a" "$out_b"; then
  echo "ERROR: screen golden renders are not deterministic between runs." >&2
  exit 1
fi

count="$(find "$out_a" -name '*.png' | wc -l)"
echo "OK: $count golden renders identical across two runs."
