#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check_lint_baseline.sh
#
# Enforces the dated, shrink-only baseline for the `discarded_futures` and
# `unawaited_futures` lints enabled in analysis_options.yaml (#2688).
#
# Every file that still contains pre-existing discarded/unawaited Futures is
# listed in scripts/lint_baseline.txt and carries exactly one
#
#   // ignore_for_file: discarded_futures, unawaited_futures
#
# line. The baseline may only shrink: this gate fails when
#   - a source file carries the ignore line but is not listed (growth),
#   - a listed file no longer carries the ignore line (stale entry: delete it),
#   - a listed file is missing or lists an invalid count,
#   - the baseline expiry date has passed,
#   - `flutter analyze` reports any discarded_futures/unawaited_futures site
#     (a new site outside the baseline, e.g. after the ignore was removed).
#
# `flutter analyze` is also run by CI (.github/workflows/coverage.yml); this
# script is runnable on its own and is the blocking part of the lint gate.
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"

cd "$REPO"

BASELINE_FILE="scripts/lint_baseline.txt"
IGNORE_LINE='// ignore_for_file: discarded_futures, unawaited_futures'
SCAN_DIRS=(lib test packages)

FAIL=0
fail() {
  echo "  FAIL: $*"
  FAIL=1
}

echo "=== Future-lint baseline check (#2688) ==="

if [ ! -f "$BASELINE_FILE" ]; then
  echo "  FAIL: $BASELINE_FILE is missing."
  exit 1
fi

# ---- expiry ----
EXPIRY="$(sed -n 's/^# expires: \([0-9-]*\).*/\1/p' "$BASELINE_FILE")"
TODAY="$(date -u +%Y-%m-%d)"
if [ -z "$EXPIRY" ]; then
  fail "no '# expires: YYYY-MM-DD' line in $BASELINE_FILE."
elif [[ "$TODAY" > "$EXPIRY" ]]; then
  fail "baseline expired on $EXPIRY (today $TODAY): fix the remaining sites and delete the entries."
fi

# ---- parse entries ----
declare -A BASELINE=()
while IFS=$' \t' read -r path count _rest; do
  case "$path" in ''|'#'*) continue ;; esac
  if ! [[ "$count" =~ ^[0-9]+$ ]] || [ "$count" -lt 1 ]; then
    fail "invalid count '$count' for $path."
    continue
  fi
  if [ -n "${BASELINE[$path]:-}" ]; then
    fail "$path is listed twice."
  fi
  BASELINE[$path]="$count"
done < <(grep -vE '^[[:space:]]*(#|$)' "$BASELINE_FILE")

TOTAL=0
for path in "${!BASELINE[@]}"; do
  TOTAL=$((TOTAL + BASELINE[$path]))
done
echo "  baseline: ${#BASELINE[@]} file(s), $TOTAL known site(s), expires $EXPIRY"

# ---- every listed file must exist, carry the ignore exactly once ----
for path in "${!BASELINE[@]}"; do
  if [ ! -f "$path" ]; then
    fail "listed file $path does not exist; delete its baseline entry."
    continue
  fi
  hits="$(grep -cF -- "$IGNORE_LINE" "$path" || true)"
  if [ "$hits" -eq 0 ]; then
    fail "stale entry: $path no longer carries the baseline ignore; delete its entry (the baseline only shrinks)."
  elif [ "$hits" -gt 1 ]; then
    fail "$path carries the baseline ignore $hits times; keep exactly one."
  fi
done

# ---- every file carrying the ignore must be listed ----
while IFS= read -r path; do
  if [ -z "${BASELINE[$path]:-}" ]; then
    fail "$path carries the baseline ignore but is not listed; the baseline must not grow (fix the sites instead)."
  fi
done < <(grep -rlF -- "$IGNORE_LINE" "${SCAN_DIRS[@]}" 2>/dev/null | sort)

# ---- analyzer must not report any of the two lints ----
if command -v flutter >/dev/null 2>&1; then
  ANALYZE_OUT="$(flutter analyze --no-pub 2>&1 || true)"
  NEW_SITES="$(printf '%s\n' "$ANALYZE_OUT" | grep -E '• (discarded_futures|unawaited_futures)$' || true)"
  if [ -n "$NEW_SITES" ]; then
    printf '%s\n' "$NEW_SITES"
    fail "new discarded/unawaited Future site(s) outside the baseline; await, return, or wrap them in unawaited(...)."
  fi
else
  echo "  SKIP: flutter not found; analyzer step not run."
fi

# ---- summary ----
echo ""
if [ "$FAIL" -eq 0 ]; then
  echo "  PASS: future-lint baseline is intact and only contains known sites."
  exit 0
fi
echo "  Some future-lint baseline checks FAILED."
exit 1
