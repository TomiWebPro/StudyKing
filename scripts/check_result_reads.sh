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
# The same gate covers the hand-written Result-to-error conversion: a
# `throw StateError(...)` / `Future.error(StateError(...))` should go through
# ResultReadX.requireData (lib/core/errors/result.dart), which keeps
# Result.errorKind attached to the thrown error. Existing throws are recorded
# per file in scripts/state_error_baseline.txt and may only shrink.
#
# Usage:
#   bash scripts/check_result_reads.sh           # gate: exit 1 on regression
#   bash scripts/check_result_reads.sh --update  # rewrite both baselines
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
BASELINE="$HERE/result_read_baseline.txt"
STATE_BASELINE="$HERE/state_error_baseline.txt"

# How many lines above a read an isFailure/isSuccess guard may sit. Guards are
# usually the branch directly above; a few lines of slack covers logging.
LOOKBACK=8

cd "$REPO"

CURRENT="$(mktemp)"
CURRENT_STATE="$(mktemp)"
trap 'rm -f "$CURRENT" "$CURRENT_STATE"' EXIT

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

# Collect "<file>" once per hand-written Result-to-error conversion.
{ grep -rEn '(throw|Future\.error\()\s*StateError\(' lib --include='*.dart' || true; } \
  | cut -d: -f1 > "$CURRENT_STATE"

count_lines() {
  awk '{ count[$1]++ } END { for (f in count) print f, count[f] }' "$1" | sort
}

if [ "${1:-}" = "--update" ]; then
  count_lines "$CURRENT" > "$BASELINE"
  count_lines "$CURRENT_STATE" > "$STATE_BASELINE"
  reads="$(wc -l < "$CURRENT")"
  states="$(wc -l < "$CURRENT_STATE")"
  echo "Baselines updated: $reads unguarded read(s) across $(wc -l < "$BASELINE") file(s); $states hand-written Result-to-error throw(s) across $(wc -l < "$STATE_BASELINE") file(s)."
  exit 0
fi

CURRENT_COUNTS="$(mktemp)"
CURRENT_STATE_COUNTS="$(mktemp)"
trap 'rm -f "$CURRENT" "$CURRENT_STATE" "$CURRENT_COUNTS" "$CURRENT_STATE_COUNTS"' EXIT
count_lines "$CURRENT" > "$CURRENT_COUNTS"
count_lines "$CURRENT_STATE" > "$CURRENT_STATE_COUNTS"

VIOLATIONS=0
check_growth() {
  local counts="$1" baseline="$2" unit="$3"
  while read -r file count; do
    [ -z "$file" ] && continue
    local allowed
    allowed="$(awk -v f="$file" '$1 == f { print $2 }' "$baseline" 2>/dev/null || true)"
    allowed="${allowed:-0}"
    if [ "$count" -gt "$allowed" ]; then
      echo "  FAIL: $file has $count $unit, baseline allows $allowed"
      VIOLATIONS=$((VIOLATIONS + 1))
    fi
  done < "$counts"
}

check_growth "$CURRENT_COUNTS" "$BASELINE" "unguarded Result.data read(s)"
check_growth "$CURRENT_STATE_COUNTS" "$STATE_BASELINE" "hand-written Result-to-error throw(s)"

reads_total="$(wc -l < "$CURRENT")"
reads_baseline="$(awk '{ total += $2 } END { print total + 0 }' "$BASELINE" 2>/dev/null || echo 0)"
states_total="$(wc -l < "$CURRENT_STATE")"
states_baseline="$(awk '{ total += $2 } END { print total + 0 }' "$STATE_BASELINE" 2>/dev/null || echo 0)"

if [ "$VIOLATIONS" -gt 0 ]; then
  echo "FAIL: $VIOLATIONS file(s) exceed a ratchet baseline."
  echo "Guard the read with isFailure/isSuccess and propagate the error, or"
  echo "centralise it with ResultReadX.requireData; only if the fallback is"
  echo "genuinely verified-empty add it deliberately with:"
  echo "  bash scripts/check_result_reads.sh --update"
  exit 1
fi

echo "PASS: $reads_total unguarded Result.data read(s), baseline $reads_baseline."
echo "PASS: $states_total hand-written Result-to-error throw(s), baseline $states_baseline."
