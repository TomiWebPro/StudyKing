#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check_test_conventions.sh
#
# Enforces AGENTS.md test conventions in CI:
#   1. No test file imports mockito or mocktail.
#   2. No test file contains both test( and testWidgets(.
#   3. Hive initialisation stays bootstrap-consistent (isolated temp dir).
#   4. Every source file in key dirs has a corresponding test file.
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"

cd "$REPO"
EXIT_CODE=0

# --class-gate runs only the vacuous-test class gate (sections 5-6) so CI can
# enforce it without inheriting the legacy Hive.init backlog of section 3.
CLASS_GATE_ONLY=0
if [ "${1:-}" = "--class-gate" ]; then
  CLASS_GATE_ONLY=1
fi

if [ "$CLASS_GATE_ONLY" -eq 0 ]; then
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
done < <(find lib -name '*.dart' -type f | grep -vE '\.(g|freezed|grpc)\.dart$' | sort)

if [ "$MISSING" -eq 0 ]; then
  echo "  PASS: All source files have corresponding test files."
else
  echo "  FAIL: $MISSING source file(s) missing test files."
  EXIT_CODE=1
fi
fi # end of legacy sections (skipped with --class-gate)

# ---- 5-6. Vacuous-test class gate ----
# Detects the two generator patterns behind the vacuous-test class
# (#1682/#1718/#1585):
#   5. test()/testWidgets() blocks with no expect()/expectLater()/fail().
#   6. provider test blocks whose every expect() is a construction check
#      (isA<>/isNotNull only).
# Both are heuristic (AST-less), so existing offenders are recorded in
# scripts/test_conventions_baseline.txt and the gate ratchets: it fails on
# NEW or INCREASED offenders per file, never on the recorded backlog.
if [ "$CLASS_GATE_ONLY" -eq 1 ]; then
  echo "=== Vacuous-test class gate ==="
fi

echo "--- 5. Checking for assertion-free test blocks ---"
echo "--- 6. Checking provider blocks that only assert construction ---"
VACUOUS_AWK_FILE="$(mktemp)"
PROVIDER_AWK_FILE="$(mktemp)"
trap 'rm -f "$VACUOUS_AWK_FILE" "$PROVIDER_AWK_FILE"' EXIT

cat > "$VACUOUS_AWK_FILE" <<'AWK'
# Reports VACUOUS <file> for each test()/testWidgets() block with no
# expect()/expectLater()/fail() call. Blocks are delimited by brace balance
# from their registration line; comments are ignored.
FNR == 1 { inblock = 0; local = 0 }
{
  line = $0
  is_comment = (line ~ /^[[:space:]]*\/\//)
  tmp = line; opened = gsub(/{/, "{", tmp)
  tmp = line; closed = gsub(/}/, "}", tmp)
  if (!inblock && !is_comment && line ~ /(^|[^A-Za-z_])(test|testWidgets)\(/) {
    inblock = 1; local = opened - closed; started_body = (local > 0)
    has_assertion = (line ~ /(expect|expectLater|fail)\(/)
  } else if (inblock) {
    local += opened - closed
    if (local > 0) started_body = 1
    if (line ~ /(expect|expectLater|fail)\(/) has_assertion = 1
    if (started_body && local <= 0) {
      if (!has_assertion) printf "VACUOUS %s\n", FILENAME
      inblock = 0
    }
  }
}
AWK

cat > "$PROVIDER_AWK_FILE" <<'AWK'
# Reports WEAK-PROVIDER <file> for each test block in a provider test file
# whose every expect() is a construction check (isA<>/isNotNull alone).
FNR == 1 { inblock = 0; local = 0 }
{
  line = $0
  is_comment = (line ~ /^[[:space:]]*\/\//)
  tmp = line; opened = gsub(/{/, "{", tmp)
  tmp = line; closed = gsub(/}/, "}", tmp)
  if (!inblock && !is_comment && line ~ /(^|[^A-Za-z_])(test|testWidgets)\(/) {
    inblock = 1; local = opened - closed; started_body = (local > 0)
    nexpect = 0; nweak = 0; nstrong = 0
  } else if (inblock) {
    local += opened - closed
    if (local > 0) started_body = 1
    if (line ~ /expectLater\(/ || line ~ /expect\(/) {
      nexpect++
      if ((line ~ /isA</ || line ~ /isNotNull/) && !(line ~ /(equals|isTrue|isFalse|hasLength|contains|greaterThan|lessThan|throwsA|isNull|findsOne|findsN|findsNothing|same\(|predicate|closeTo|inInclusiveRange|startsWith|endsWith|isNotEmpty|isEmpty|isNot\()/)) nweak++; else nstrong++
    }
    if (line ~ /fail\(/) nstrong++
    if (started_body && local <= 0) {
      if (nexpect > 0 && nstrong == 0 && nweak > 0) printf "WEAK-PROVIDER %s\n", FILENAME
      inblock = 0
    }
  }
}
AWK

CLASS_REPORT="$(
  {
    find test -name '*_test.dart' -print0 |
      xargs -0 -n 100 awk -f "$VACUOUS_AWK_FILE" || true
    find test -path '*providers*' -name '*_test.dart' -print0 |
      xargs -0 -n 100 awk -f "$PROVIDER_AWK_FILE" || true
  }
)"
BASELINE="scripts/test_conventions_baseline.txt"
_ratchet_failed=0
if [ ! -f "$BASELINE" ]; then
  echo "  FAIL: missing $BASELINE"
  EXIT_CODE=1
else
  actual_counts="$(printf '%s\n' "$CLASS_REPORT" | awk 'NF {counts[$1" "$2]++} END {for (k in counts) print k, counts[k]}' | sort)"
  while read -r kind file count; do
    [ -z "${kind:-}" ] && continue
    baseline_count="$(awk -v k="$kind" -v f="$file" '$1==k && $2==f {print $3}' "$BASELINE" | head -n1)"
    if [ -z "$baseline_count" ]; then
      echo "  NEW: $kind in $file ($count block(s)) - fix the test, don't baseline it"
      _ratchet_failed=1
    elif [ "$count" -gt "$baseline_count" ]; then
      echo "  REGRESSED: $kind in $file ($count > baseline $baseline_count)"
      _ratchet_failed=1
    fi
  done <<< "$actual_counts"

  while read -r kind file count; do
    case "${kind:-}" in ''|'#'*) continue ;; esac
    if ! printf '%s\n' "$actual_counts" | awk -v k="$kind" -v f="$file" '$1==k && $2==f {found=1} END {exit !found}'; then
      echo "  note: baseline entry no longer detected ($kind $file $count) - lower it when convenient"
    fi
  done < "$BASELINE"

  if [ "$_ratchet_failed" -eq 0 ]; then
    echo "  PASS: No new assertion-free or construction-only test blocks."
  else
    echo "  FAIL: New vacuous test blocks detected (see above)."
    EXIT_CODE=1
  fi
fi

# ---- Summary ----
echo ""
if [ "$EXIT_CODE" -eq 0 ]; then
  echo "All test convention checks passed."
else
  echo "Some test convention checks FAILED."
fi

exit $EXIT_CODE
