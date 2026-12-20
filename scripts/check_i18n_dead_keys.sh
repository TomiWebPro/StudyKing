#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check_i18n_dead_keys.sh
#
# Enforces the shrink-only baseline of dead ARB message keys (#907).
#
# A key is dead when its identifier appears nowhere in the scanned Dart
# sources. The scan is receiver-agnostic: it indexes every identifier in
# lib/ outside lib/l10n, so `l10n.key`, `l10n?.key`, `_l10n.key`,
# `AppLocalizations.of(context)!.key` and any renamed local all keep a key
# alive. The generated l10n sources are excluded because they define every
# key. Comments and strings count as references too: the scan is
# deliberately conservative and can only under-report dead keys, never
# delete a live one.
#
# scripts/i18n_dead_keys_baseline.json records the known dead keys and why
# each is still kept. The baseline may only shrink: this gate fails when
#   - a dead key is not in the baseline (fix the reference or delete the key),
#   - a baseline key is no longer dead (delete its entry in the same change),
#   - the baseline lists a key twice or is malformed.
#
# Usage:
#   bash scripts/check_i18n_dead_keys.sh
#
# Env overrides (used by test/architecture/i18n_dead_key_scan_test.dart):
#   ARB_FILE       template ARB (default lib/l10n/app_en.arb)
#   SCAN_DIR       Dart sources to scan (default lib)
#   BASELINE_FILE  baseline JSON (default scripts/i18n_dead_keys_baseline.json)
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
cd "$REPO"

ARB="${ARB_FILE:-lib/l10n/app_en.arb}"
SCAN_DIR="${SCAN_DIR:-lib}"
BASELINE="${BASELINE_FILE:-scripts/i18n_dead_keys_baseline.json}"

FAIL=0
fail() {
  echo "  FAIL: $*"
  FAIL=1
}

echo "=== Dead ARB key baseline check (#907) ==="

[ -f "$ARB" ] || { echo "  FAIL: ARB template $ARB is missing."; exit 1; }
[ -f "$BASELINE" ] || { echo "  FAIL: baseline $BASELINE is missing."; exit 1; }
[ -d "$SCAN_DIR" ] || { echo "  FAIL: scan directory $SCAN_DIR is missing."; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "  FAIL: jq is required."; exit 1; }
jq empty "$ARB" 2>/dev/null || { echo "  FAIL: $ARB is not valid JSON."; exit 1; }
jq empty "$BASELINE" 2>/dev/null || { echo "  FAIL: $BASELINE is not valid JSON."; exit 1; }

# Top-level message keys only: @@locale and @metadata entries are not
# translations. jq (unlike the line greps) is indentation-agnostic and
# collapses duplicate keys to the effective one.
mapfile -t KEYS < <(jq -r 'keys_unsorted[] | select(startswith("@") | not)' "$ARB")
echo "  ARB keys: ${#KEYS[@]}"

# Receiver-agnostic reference index: every identifier appearing in the
# scanned Dart sources (see the header comment).
REFS_FILE="$(mktemp)"
RAW_FILE="$(mktemp)"
trap 'rm -f "$REFS_FILE" "$RAW_FILE"' EXIT
# grep exits 1 when there is nothing to match, which is fine; a failed sort
# (e.g. exhausted temp space) is not, and set -e stops the check instead of
# reporting every key as dead.
grep -rhoE --include='*.dart' --exclude-dir=l10n '[A-Za-z_][A-Za-z0-9_]*' "$SCAN_DIR" \
  > "$RAW_FILE" || true
sort -u "$RAW_FILE" > "$REFS_FILE"

declare -A REFS=()
while IFS= read -r identifier; do
  REFS["$identifier"]=1
done < "$REFS_FILE"

declare -A DEAD=()
DEAD_COUNT=0
for key in "${KEYS[@]}"; do
  if [ -z "${REFS[$key]:-}" ]; then
    DEAD["$key"]=1
    DEAD_COUNT=$((DEAD_COUNT + 1))
  fi
done
echo "  dead keys (no identifier occurrence in $SCAN_DIR outside l10n): $DEAD_COUNT"

declare -A RESERVED=()
while IFS=$'\t' read -r key reason; do
  [ -n "$key" ] || continue
  if [ -n "${RESERVED[$key]:-}" ]; then
    fail "$key is listed twice in the baseline."
  fi
  if [ -z "$reason" ]; then
    fail "$key has no reason in the baseline; document why it is kept."
  fi
  RESERVED["$key"]="$reason"
done < <(jq -r '.reserved // {} | to_entries[] | [.key, .value] | @tsv' "$BASELINE")
echo "  baseline: ${#RESERVED[@]} known dead key(s)"

# A dead key outside the baseline is new drift: report it, do not add it.
NEW_COUNT=0
for key in "${!DEAD[@]}"; do
  if [ -z "${RESERVED[$key]:-}" ]; then
    NEW_COUNT=$((NEW_COUNT + 1))
    if [ "$NEW_COUNT" -le 25 ]; then
      fail "new dead key '$key': reference it from $SCAN_DIR or delete it from the ARB files."
    fi
  fi
done
if [ "$NEW_COUNT" -gt 25 ]; then
  echo "  ... and $((NEW_COUNT - 25)) more new dead key(s)."
fi

# A baseline entry that is no longer dead must be removed in the same change.
for key in "${!RESERVED[@]}"; do
  if [ -z "${DEAD[$key]:-}" ]; then
    fail "stale baseline entry '$key': it is referenced again or was deleted; remove it (the baseline only shrinks)."
  fi
done

echo ""
if [ "$FAIL" -eq 0 ]; then
  echo "  PASS: no new dead ARB keys; baseline intact."
  exit 0
fi
echo "  Dead ARB key baseline check FAILED."
exit 1
