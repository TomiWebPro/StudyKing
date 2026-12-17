#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check_result_reads.sh
#
# Ratchet gate for the failure-as-empty class (#2510): a `Result.data` read
# with a `?? default` fallback is only allowed when the same variable was
# checked with `isFailure`/`isSuccess` a few lines above. A failed read that
# is collapsed into a default (empty list, 0, '', false) is indistinguishable
# from a verified-empty success and hides storage errors from callers.
#
# Existing unguarded reads are recorded per file in
# scripts/result_read_baseline.txt; the gate fails when any file grows past
# its baseline (a new unguarded read) or a new file introduces one. The class
# can therefore only shrink: when you fix sites, rerun with --update to lower
# the baseline.
#
# Usage:
#   bash scripts/check_result_reads.sh           # gate: exit 1 on regression
#   bash scripts/check_result_reads.sh --update  # rewrite the baseline
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
BASELINE="$HERE/result_read_baseline.txt"

# How many lines above a read an isFailure/isSuccess guard may sit. Guards are
# usually the branch directly above; a few lines of slack covers logging.
LOOKBACK=8

cd "$REPO"

CURRENT="$(mktemp)"
trap 'rm -f "$CURRENT"' EXIT

# Collect "<file>" once per unguarded `.data ??` read.
while IFS= read -r match; do
  file="${match%%:*}"
  rest="${match#*:}"
  line="${rest%%:*}"
  code="${rest#*:}"

  var="$(printf '%s\n' "$code" \
    | grep -oE '[A-Za-z_][A-Za-z0-9_]*\.data' \
    | head -n1 | sed 's/\.data$//' || true)"
  if [ -z "$var" ]; then
    # Not a simple `variable.data` read (e.g. a chained call); skip.
    continue
  fi

  start=$((line - LOOKBACK))
  [ "$start" -lt 1 ] && start=1

  if ! sed -n "${start},${line}p" "$file" \
      | grep -qE "(^|[^A-Za-z0-9_])${var}\.(isFailure|isSuccess)"; then
    printf '%s\n' "$file"
  fi
done < <(grep -rEn '\.data[[:space:]]*\?\?' lib --include='*.dart' || true) > "$CURRENT"

count_lines() {
  awk '{ count[$1]++ } END { for (f in count) print f, count[f] }' "$1" | sort
}

if [ "${1:-}" = "--update" ]; then
  count_lines "$CURRENT" > "$BASELINE"
  total="$(wc -l < "$CURRENT")"
  echo "Baseline updated: $total unguarded read(s) across $(wc -l < "$BASELINE") file(s)."
  exit 0
fi

CURRENT_COUNTS="$(mktemp)"
trap 'rm -f "$CURRENT" "$CURRENT_COUNTS"' EXIT
count_lines "$CURRENT" > "$CURRENT_COUNTS"

VIOLATIONS=0
while read -r file count; do
  [ -z "$file" ] && continue
  allowed="$(awk -v f="$file" '$1 == f { print $2 }' "$BASELINE" 2>/dev/null || true)"
  allowed="${allowed:-0}"
  if [ "$count" -gt "$allowed" ]; then
    echo "  FAIL: $file has $count unguarded Result.data read(s), baseline allows $allowed"
    VIOLATIONS=$((VIOLATIONS + 1))
  fi
done < "$CURRENT_COUNTS"

current_total="$(wc -l < "$CURRENT")"
baseline_total="$(awk '{ total += $2 } END { print total + 0 }' "$BASELINE" 2>/dev/null || echo 0)"

if [ "$VIOLATIONS" -gt 0 ]; then
  echo "FAIL: $VIOLATIONS file(s) exceed the Result-read baseline."
  echo "Guard the read with isFailure/isSuccess and propagate the error, or"
  echo "(only if the fallback is genuinely verified-empty) add it deliberately"
  echo "with: bash scripts/check_result_reads.sh --update"
  exit 1
fi

echo "PASS: $current_total unguarded Result.data read(s), baseline $baseline_total."
