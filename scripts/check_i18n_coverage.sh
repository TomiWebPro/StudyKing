#!/bin/bash
# Check i18n coverage: validate that all keys in app_en.arb exist in every locale ARB file.
# Usage: ./scripts/check_i18n_coverage.sh
# Exit code 1: toStringAsFixed in UI code, a locale with missing keys, a dead
# key or a key without a test. The hardcoded-string scan only warns: it is a
# heuristic with known false hits. Run by hand; CI runs the dead-key and
# key-test checks on their own.

set -euo pipefail

ARB_DIR="lib/l10n"
TEMPLATE="$ARB_DIR/app_en.arb"

if [ ! -f "$TEMPLATE" ]; then
  echo "ERROR: Template file $TEMPLATE not found. Run this script from the project root."
  exit 1
fi

# ──────────────────────────────────────────────
# Section 1: toStringAsFixed in presentation UI code fails the check
# (CSV exports and LLM-facing code are exempt)
# ──────────────────────────────────────────────
echo ""
echo "Checking for toStringAsFixed in presentation code..."
TOSFI_FOUND=false
while IFS=':' read -r file line content; do
  [ -z "$file" ] && continue
  # Skip CSV export files
  case "$file" in
    *export*|*progress_tracker*) continue ;;
  esac
  # Skip LLM-facing code (mentor context, prompts)
  case "$file" in
    *mentor_service*|*prompts*) continue ;;
  esac
  # Only check presentation directories and screens
  case "$file" in
    */presentation/*|*/screens/*|*/widgets/*)
      echo "  FAIL: $file:$line — toStringAsFixed in UI code: $content"
      TOSFI_FOUND=true
      ;;
  esac
done < <(grep -rn 'toStringAsFixed' lib/ 2>/dev/null || true)

if [ "$TOSFI_FOUND" = true ]; then
  echo ""
  echo "ERROR: toStringAsFixed found in UI code — use formatDecimal/formatPercent from number_format_utils.dart instead."
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "ERROR: jq is required to parse ARB files. Install it first (e.g. apt install jq)."
  exit 1
fi

# Extract all key names from the template by parsing the ARB as JSON
# (excluding @@locale and @metadata keys). Parsing instead of matching
# indentation means keys are seen regardless of how the file is formatted
# (#2663: 159 keys were indented with 3-4 spaces and silently skipped).
TEMPLATE_KEYS=$(jq -r 'keys[] | select(startswith("@") | not)' "$TEMPLATE")

HAD_ERROR=false

for locale_file in "$ARB_DIR"/app_*.arb; do
  [ "$locale_file" = "$TEMPLATE" ] && continue
  if [ ! -f "$locale_file" ]; then
    echo "WARNING: No locale files found besides template."
    exit 0
  fi

  BASENAME=$(basename "$locale_file")
  LOCALE_KEYS=$(jq -r 'keys[] | select(startswith("@") | not)' "$locale_file")

  MISSING=0
  while IFS= read -r key; do
    [ -z "$key" ] && continue
    if ! grep -qxF "$key" <<< "$LOCALE_KEYS"; then
      echo "  MISSING: $key"
      MISSING=$((MISSING + 1))
    fi
  done <<< "$TEMPLATE_KEYS"

  TEMPLATE_COUNT=$(echo "$TEMPLATE_KEYS" | wc -l)
  LOCALE_COUNT=$(echo "$LOCALE_KEYS" | wc -l)

  if [ "$MISSING" -gt 0 ]; then
    echo "FAIL: $BASENAME is missing $MISSING key(s) (has $LOCALE_COUNT, expected $TEMPLATE_COUNT)"
    HAD_ERROR=true
  else
    echo "OK: $BASENAME has all $TEMPLATE_COUNT keys (parity: ${LOCALE_COUNT}/${TEMPLATE_COUNT})"
  fi
done

if [ "$HAD_ERROR" = true ]; then
  echo ""
  echo "ERROR: One or more locale files have missing keys."
  exit 1
fi

echo "All locales have 100% key parity with app_en.arb."
echo ""

# ──────────────────────────────────────────────
# Section 2: Detect hardcoded user-facing strings
# Scans lib/features/ and lib/core/ for string
# literals in Text(), Semantics(label:), etc.
# that are not using l10n.* or AppLocalizations.
# ──────────────────────────────────────────────
echo "Checking for hardcoded user-facing strings (heuristic)..."
HARDCODED=false

while IFS=':' read -r file line content; do
  [ -z "$file" ] && continue
  # Skip lines using l10n or AppLocalizations
  case "$content" in
    *l10n.*|*l10n?.*|*AppLocalizations.of*) continue ;;
  esac
  echo "  WARN: $file:$line — ${2:-hardcoded string}: $content"
  HARDCODED=true
done < <(grep -rnP 'Text\([^)]*["'"'"']' lib/features/ lib/core/ 2>/dev/null || true)

while IFS=':' read -r file line content; do
  [ -z "$file" ] && continue
  case "$content" in
    *l10n.*|*l10n?.*|*AppLocalizations.of*) continue ;;
  esac
  echo "  WARN: $file:$line — hardcoded string in Semantics(label:): $content"
  HARDCODED=true
done < <(grep -rnP 'Semantics\([^)]*label:\s*["'"'"']' lib/features/ lib/core/ 2>/dev/null || true)

while IFS=':' read -r file line content; do
  [ -z "$file" ] && continue
  case "$content" in
    *l10n.*|*l10n?.*|*AppLocalizations.of*) continue ;;
  esac
  echo "  WARN: $file:$line — hardcoded string in tooltip:: $content"
  HARDCODED=true
done < <(grep -rnP 'tooltip:\s*["'"'"']' lib/features/ lib/core/ 2>/dev/null || true)

if [ "$HARDCODED" = true ]; then
  echo ""
  echo "WARNING: Potential hardcoded user-facing strings found (see above)."
  echo "These should use l10n.* or AppLocalizations.of(context)!.* instead."
fi

# ──────────────────────────────────────────────
# Section 4: Detect dead ARB keys (unreferenced in .dart)
# Enforced by scripts/check_i18n_dead_keys.sh (#907): a receiver-agnostic
# reference scan diffed against scripts/i18n_dead_keys_baseline.json.
# ──────────────────────────────────────────────
echo ""
echo "Checking for unused ARB keys (dead translations)..."
if ! bash "$(dirname "$0")/check_i18n_dead_keys.sh"; then
  echo ""
  echo "ERROR: dead ARB key check failed (new dead key or stale baseline entry)."
  exit 1
fi

# ──────────────────────────────────────────────
# Section 5: Every ARB key is covered by a test
# (generated from the ARB by scripts/l10n_test_coverage.py)
# ──────────────────────────────────────────────
echo ""
echo "Checking l10n key test coverage..."
L10N_TEST_COVERAGE_FAILED=false
if ! python3 scripts/l10n_test_coverage.py --check; then
  L10N_TEST_COVERAGE_FAILED=true
fi

echo ""
echo "i18n coverage check complete."

if [ "$L10N_TEST_COVERAGE_FAILED" = true ]; then
  echo "ERROR: l10n key test coverage is out of sync with the ARB files."
  exit 1
fi
