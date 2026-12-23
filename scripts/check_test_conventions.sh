#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check_test_conventions.sh
#
# Enforces AGENTS.md test conventions in CI:
#   1. No test file imports mockito or mocktail.
#   2. No test file contains both test( and testWidgets(.
#   3. Hive initialisation stays bootstrap-consistent (isolated temp dir).
#   4. Every source file in key dirs has a corresponding test file.
#   5. No always-true assertions (non-negative widget counts, Result disjunctions).
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"

cd "$REPO"
EXIT_CODE=0

echo "=== Test Convention Check ==="

# ---- 1. No mockito/mocktail imports ----
echo "--- 1. Checking for mockito/mocktail imports ---"
MOCK_IMPORTS=0
while IFS= read -r f; do
  echo "  mockito/mocktail found in: $f"
  MOCK_IMPORTS=$((MOCK_IMPORTS + 1))
done < <(grep -rl 'import.*mockito\|import.*mocktail' test/ --include='*.dart' 2>/dev/null || true)

if [ "$MOCK_IMPORTS" -eq 0 ]; then
  echo "  PASS: No mockito/mocktail imports."
else
  echo "  FAIL: $MOCK_IMPORTS file(s) use mockito/mocktail."
  EXIT_CODE=1
fi

# ---- 2. No mixed unit/widget tests ----
echo "--- 2. Checking for mixed test() + testWidgets() files ---"
MIXED=0
while IFS= read -r f; do
  # grep -c already prints 0 on no-match; `|| true` keeps that single 0 in the
  # captured output while making the substitution exit 0 so `set -euo pipefail`
  # does not abort the loop on files with no matches.
  has_test=$(grep -cE '\btest\(' "$f" 2>/dev/null || true)
  has_widget=$(grep -cE '\btestWidgets\(' "$f" 2>/dev/null || true)
  if [ "$has_test" -gt 0 ] && [ "$has_widget" -gt 0 ]; then
    echo "  Mixed: $f ($has_test test(), $has_widget testWidgets())"
    MIXED=$((MIXED + 1))
  fi
done < <(find test -name '*_test.dart' -type f | sort)

if [ "$MIXED" -eq 0 ]; then
  echo "  PASS: No mixed unit/widget tests."
else
  echo "  FAIL: $MIXED file(s) mix test() and testWidgets()."
  EXIT_CODE=1
fi

# ---- 3. Hive initialisation is bootstrap-consistent ----
# flutter_test_config.dart initialises Hive once per test process with an
# isolated temp directory. A suite may rely on that bootstrap or call
# Hive.init() itself with its own isolated temp path (any file name - the
# mirror-test naming rule from AGENTS.md wins over the retired
# *_hive_test.dart suffix requirement). What must never happen is pointing
# Hive at a shared/application path: Hive.initFlutter() or a literal path.
echo "--- 3. Checking Hive initialisation is bootstrap-consistent ---"
HIVE_OFFENDERS=0
while IFS= read -r f; do
  echo "  Hive.initFlutter() overrides the bootstrap in: $f"
  HIVE_OFFENDERS=$((HIVE_OFFENDERS + 1))
done < <(grep -rl 'Hive\.initFlutter(' test/ --include='*.dart' 2>/dev/null || true)
while IFS= read -r f; do
  if grep -qE "Hive\.init\(\s*['\"]" "$f"; then
    echo "  Hive.init() with a literal path in: $f"
    HIVE_OFFENDERS=$((HIVE_OFFENDERS + 1))
  elif ! grep -qE 'systemTemp|createTemp' "$f"; then
    echo "  Hive.init() without an isolated temp directory in: $f"
    HIVE_OFFENDERS=$((HIVE_OFFENDERS + 1))
  fi
done < <(grep -rl 'Hive\.init(' test/ --include='*.dart' 2>/dev/null || true)

if [ "$HIVE_OFFENDERS" -eq 0 ]; then
  echo "  PASS: Hive initialisation is bootstrap-consistent (isolated temp dirs only)."
else
  echo "  FAIL: $HIVE_OFFENDERS file(s) override the Hive bootstrap or init without an isolated temp dir."
  EXIT_CODE=1
fi

# ---- 4. Missing test files for key locations ----
echo "--- 4. Checking source files have corresponding test files ---"
MISSING=0

# Marker-only interfaces have no behaviour to test, so a mirror test for them
# could never fail when the named behaviour breaks (AGENTS.md). They are
# excluded explicitly and reviewed: delete an entry as soon as the type gains
# behaviour, and test that behaviour (e.g. an adapter round-trip on real data)
# instead of asserting construction.
MARKER_ONLY_EXCLUDED=(
  "lib/core/data/legacy_type_30.dart"
)

_is_marker_only() {
  local excluded
  for excluded in "${MARKER_ONLY_EXCLUDED[@]}"; do
    if [ "$excluded" = "$1" ]; then
      return 0
    fi
  done
  return 1
}

_check_file() {
  local src="$1"
  local expected="$2"
  if [ -f "$expected" ]; then
    return 0
  fi
  # A source file may be covered by a split suite instead of one mirror file:
  # `<base>_<topic>_test.dart` next to the expected path. Master dropped the
  # aggregator test files (#1018) because they re-registered the same tests,
  # so split suites are the supported shape. Any split test counts as
  # coverage; the exact mirror is still preferred when it exists.
  local dir base splits
  dir=$(dirname "$expected")
  base=$(basename "$expected" _test.dart)
  splits=$(find "$dir" -maxdepth 1 -name "${base}_*_test.dart" -type f 2>/dev/null | sort)
  if [ -n "$splits" ]; then
    echo "  SPLIT: $src covered by $(echo "$splits" | wc -l | tr -d ' ') split test file(s) instead of $expected"
    return 0
  fi
  echo "  MISSING: $expected (for $src)"
  MISSING=$((MISSING + 1))
}

while IFS= read -r src; do
  # Dart library parts are covered by their owning library's tests.
  if grep -qE '^[[:space:]]*part[[:space:]]+of[[:space:]]' "$src"; then
    continue
  fi
  if _is_marker_only "$src"; then
    echo "  EXCLUDED (marker-only interface, reviewed): $src"
    continue
  fi
  case "$src" in
    lib/features/*/services/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/features/*/data/repositories/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/features/*/data/adapters/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/features/*/providers/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/features/*/presentation/widgets/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/features/*/presentation/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/features/*/data/models/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/core/services/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/core/providers/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    lib/core/utils/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
    # `*` in a case pattern also matches `/`, so this arm covers direct
    # children and every nested path under lib/core/data/. The previous
    # `lib/core/data/**/*.dart` pattern required a literal slash (globstar is
    # off) and silently skipped files directly under lib/core/data/.
    lib/core/data/*.dart)
      base="test/${src#lib/}"
      expected="${base%.dart}_test.dart"
      _check_file "$src" "$expected"
      ;;
  esac
done < <(find lib -name '*.dart' -type f | grep -vE '\.(g|freezed|grpc|mocks)\.dart$' | sort)

if [ "$MISSING" -eq 0 ]; then
  echo "  PASS: All source files have corresponding test files."
else
  echo "  FAIL: $MISSING source file(s) missing test files."
  EXIT_CODE=1
fi

# ---- 5. No always-true assertions ----
# A test that cannot fail for the behaviour in its name is false coverage
# (#904). These two patterns are mechanically always true:
#   expect(<finder>.evaluate().length, greaterThanOrEqualTo(0))  - counts are never negative
#   expect(result.isFailure || result.isSuccess, isTrue)          - exhaustive for Result
# The weaker-assertion class additionally lives in the vacuous-test gate
# (#658/#1718/#1585); keep this check narrow so it cannot false-positive.
echo "--- 5. Checking for always-true assertions ---"
ALWAYS_TRUE=0
while IFS= read -r hit; do
  echo "  always-true assertion: $hit"
  ALWAYS_TRUE=$((ALWAYS_TRUE + 1))
done < <(grep -rnE 'evaluate\(\)\.length, *greaterThanOrEqualTo\(0\)|\.isFailure *\|\| *[A-Za-z0-9_.!]*\.isSuccess' test/ --include='*.dart' 2>/dev/null || true)

if [ "$ALWAYS_TRUE" -eq 0 ]; then
  echo "  PASS: No always-true assertions."
else
  echo "  FAIL: $ALWAYS_TRUE always-true assertion(s) - assert the expected widget or Result branch instead."
  EXIT_CODE=1
fi

# ---- 5. Zero-expect test blocks ----
echo "--- 5. Checking for zero-expect test blocks ---"
if python3 scripts/check_zero_expect_tests.py; then
  :
else
  echo "  FAIL: zero-expect test block(s) found (see above)."
  EXIT_CODE=1
fi

# ---- 6. l10n key test coverage (#1463) ----
# Every ARB key must be referenced by test/l10n/ and the generated per-key
# test must match the ARB. Runs here (not as a separate workflow step) so the
# gate is enforced by the same CI step that already owns the test gates.
echo "--- 6. Checking l10n key test coverage ---"
if python3 scripts/l10n_test_coverage.py --check; then
  :
else
  echo "  FAIL: l10n key test coverage drift (see above)."
  EXIT_CODE=1
fi

# ---- Summary ----
echo ""
if [ "$EXIT_CODE" -eq 0 ]; then
  echo "All test convention checks passed."
else
  echo "Some test convention checks FAILED."
fi

exit $EXIT_CODE
