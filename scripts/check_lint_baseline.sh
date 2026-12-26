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
#     (a new site outside the baseline, e.g. after the ignore was removed),
#   - a listed file has MORE sites than its recorded count (growth inside an
#     ignored file, which the ignore line would otherwise hide),
#   - a listed file has FEWER sites than its recorded count (the ratchet must
#     be visible: lower the entry so the gain cannot silently regrow).
#
# The per-file counts are measured, not trusted: the script temporarily
# strips the ignore line from every listed file, runs the analyzer once,
# counts the findings per file, and restores the files (trap on exit).
#
# Usage:
#   bash scripts/check_lint_baseline.sh           # gate: exit 1 on regression
#   bash scripts/check_lint_baseline.sh --update  # lower counts after fixes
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

UPDATE=0
if [ "${1:-}" = "--update" ]; then
  UPDATE=1
fi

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

# ---- measured per-file site counts (strip ignores, analyze once, restore) ----
declare -A ACTUAL=()
declare -A BACKED_UP=()
if command -v flutter >/dev/null 2>&1; then
  WORK="$(mktemp -d)"
  restore_baseline_files() {
    local f
    for f in "${!BACKED_UP[@]}"; do
      cp -p "$WORK/$f" "$f" 2>/dev/null || true
    done
    rm -rf "$WORK"
  }
  trap restore_baseline_files EXIT

  for path in "${!BASELINE[@]}"; do
    [ -f "$path" ] || continue
    mkdir -p "$WORK/$(dirname "$path")"
    cp -p "$path" "$WORK/$path"
    BACKED_UP[$path]=1
    # Drop exactly the baseline ignore line so the analyzer sees the sites it
    # was hiding (the line is enforced to appear exactly once above).
    awk -v line="$IGNORE_LINE" '$0 != line' "$WORK/$path" > "$path"
  done

  # The root analyzer covers lib/ and test/. A subpackage is only analyzed
  # when its own dependencies were resolved (it has a package config);
  # otherwise its counts cannot be measured and are skipped.
  ANALYZE_OUT="$(flutter analyze --no-pub 2>&1 || true)"
  for pkg in packages/*/; do
    [ -f "${pkg}pubspec.yaml" ] || continue
    if [ -f "${pkg}.dart_tool/package_config.json" ]; then
      pkg_out="$(cd "$pkg" && flutter analyze --no-pub 2>&1 || true)"
      prefixed="$(printf '%s\n' "$pkg_out" | sed -E "s# • ([^•]+):([0-9]+):([0-9]+) • (discarded_futures|unawaited_futures)\$# • ${pkg%/}/\1:\2:\3 • \4#")"
      ANALYZE_OUT+=$'\n'"$prefixed"
    else
      echo "  SKIP: ${pkg%/} has no resolved dependencies; its baseline counts are not checked."
    fi
  done

  restore_baseline_files
  trap - EXIT

  # A resolved subpackage is seen by the root analyzer as well: count a site
  # that both report once.
  while IFS= read -r finding; do
    [ -n "$finding" ] || continue
    path="$(printf '%s\n' "$finding" | sed -E 's/^.* • ([^•]+):[0-9]+:[0-9]+ • (discarded_futures|unawaited_futures)$/\1/')"
    ACTUAL[$path]=$(( ${ACTUAL[$path]:-0} + 1 ))
  done < <(printf '%s\n' "$ANALYZE_OUT" | grep -E '• (discarded_futures|unawaited_futures)$' | sort -u || true)

  # A site outside any baseline entry is a new site: fix it.
  for path in "${!ACTUAL[@]}"; do
    if [ -z "${BASELINE[$path]:-}" ]; then
      fail "new discarded/unawaited Future site(s) in $path (${ACTUAL[$path]}); await, return, or wrap them in unawaited(...)."
    fi
  done

  # Every listed file must match its recorded count exactly: over is growth,
  # under means the baseline must be lowered in the same change.
  for path in "${!BASELINE[@]}"; do
    [ -n "${BACKED_UP[$path]:-}" ] || continue
    actual="${ACTUAL[$path]:-0}"
    known="${BASELINE[$path]}"
    if [ "$actual" -gt "$known" ]; then
      fail "$path has $actual discarded/unawaited Future site(s), baseline allows $known; fix the new site(s) instead of growing the baseline."
    elif [ "$actual" -lt "$known" ]; then
      if [ "$UPDATE" -eq 1 ]; then
        echo "  update: $path $known -> $actual"
      else
        fail "$path has only $actual site(s) left, baseline records $known; lower the entry with 'bash scripts/check_lint_baseline.sh --update' so the gain cannot regrow."
      fi
    fi
  done

  if [ "$UPDATE" -eq 1 ] && [ "$FAIL" -eq 0 ]; then
    tmp="$(mktemp)"
    while IFS= read -r line; do
      case "$line" in
        ''|'#'*) printf '%s\n' "$line" ;;
        *)
          read -r path count _rest <<< "$line"
          actual="${ACTUAL[$path]:-$count}"
          if [ "$actual" -ge 1 ]; then
            printf '%s %s\n' "$path" "$actual"
          else
            echo "  note: $path has no sites left; delete its entry and ignore line by hand." >&2
            printf '%s %s\n' "$path" "$count"
          fi
          ;;
      esac
    done < "$BASELINE_FILE" > "$tmp"
    mv "$tmp" "$BASELINE_FILE"
    echo "  baseline updated: counts lowered to the measured values."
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
