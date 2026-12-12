# `scripts/check_test_conventions.sh` mixed unit/widget check always reports PASS (never detects mixed files)
Status: claimed by sk-fixer at 2026-10-12T12:34:20Z

## Severity
Minor — tooling; the "never mix unit and widget tests" convention check is silently a no-op

## Affected area
Tooling — `scripts/check_test_conventions.sh`, section 2 "Checking for mixed test() + testWidgets() files"

## Description
AGENTS.md: *"Keep unit tests and widget tests in **separate files** — never mix them in the
same file."* `scripts/check_test_conventions.sh` is supposed to enforce this, but section 2
always prints `PASS: No mixed unit/widget tests.` — even for files that do mix them.

The check never works because of how the counts are captured:

```bash
has_test=$(grep -cE '\btest\(' "$f" 2>/dev/null || echo 0)
has_widget=$(grep -cE '\btestWidgets\(' "$f" 2>/dev/null || echo 0)
if [ "$has_test" -gt 0 ] && [ "$has_widget" -gt 0 ]; then
```

`grep -c` **always prints a count** (`0` on no-match) but **exits 1** when the count is
zero. So for any file with no `test(` calls, the command substitution captures `grep`'s
output `0` *plus* the `|| echo 0` fallback output `0` → `has_test` becomes the two-line
string `"0\n0"`. The `[ "$has_test" -gt 0 ]` test then fails with
`[: 0\n0: integer expected` (visible in the script's stderr output for every scanned file)
and evaluates to false, so **no file is ever classified as mixed** and `MIXED` stays 0.

Verified impact: the codebase contains exactly one mixed file,
`test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart`
(4 × `test()` + 88 × `testWidgets()` — the subject of open issue
`canvas-drawing-widget-ui-test-mixed-unit-and-widget-tests.md`), yet the script reports
`PASS: No mixed unit/widget tests.` and never lists it. The check therefore cannot detect
regressions of the AGENTS.md separation rule.

## Steps to reproduce
1. Run `bash scripts/check_test_conventions.sh` from the repo root.
2. Observe `--- 2. Checking for mixed test() + testWidgets() files ---` followed by
   dozens of `scripts/check_test_conventions.sh: line 42: [: 0\n0: integer expected`
   errors on stderr, then `PASS: No mixed unit/widget tests.`
3. Confirm a mixed file exists:
   ```bash
   for f in $(find test -name '*_test.dart'); do
     ht=$(grep -cE '\btest\(' "$f"); hw=$(grep -cE '\btestWidgets\(' "$f")
     [ "$ht" -gt 0 ] && [ "$hw" -gt 0 ] && echo "MIXED: $f"
   done
   # → MIXED: test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart
   ```
4. The script's own section 2 should have reported that file but does not.

## Expected vs Actual
- **Expected:** section 2 reports
  `Mixed: test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart (4 test(), 88 testWidgets())`
  and `FAIL: 1 file(s) mix test() and testWidgets.` with exit code 1.
- **Actual:** `[: 0\n0: integer expected` noise on every file, then
  `PASS: No mixed unit/widget tests.` — mixed files are undetectable by this script.

## Code analysis
- `scripts/check_test_conventions.sh:40` — `has_test=$(grep -cE '\btest\(' "$f" 2>/dev/null || echo 0)`:
  `grep -c` prints `0` *and* exits 1 on no-match, so `|| echo 0` appends a second `0`,
  making `has_test` the non-integer string `0\n0`.
- `scripts/check_test_conventions.sh:41` — same defect for `has_widget`.
- `scripts/check_test_conventions.sh:42` — `[ "$has_test" -gt 0 ] && [ "$has_widget" -gt 0 ]`
  errors with `integer expected` and short-circuits false, so the `Mixed:` branch
  (line 43) is unreachable for zero-`test()` files; and for files that *do* have `test()`,
  `has_widget` is still `0\n0` when there are no `testWidgets(`, so the conjunction is
  always false. `MIXED` (line 39) is never incremented.
- `scripts/check_test_conventions.sh:48-52` — consequently prints
  `PASS: No mixed unit/widget tests.` unconditionally.
- `test/features/questions/presentation/widgets/canvas_drawing_widget_ui_test.dart` — the
  real mixed file the check should flag (open issue
  `canvas-drawing-widget-ui-test-mixed-unit-and-widget-tests.md`).

## Suggested approach
`grep -c` already prints `0` for no-match, so the `|| echo 0` fallbacks are harmful — drop
them:

```bash
has_test=$(grep -cE '\btest\(' "$f" 2>/dev/null)
has_widget=$(grep -cE '\btestWidgets\(' "$f" 2>/dev/null)
```

(`grep -c`'s exit status doesn't matter here since the script doesn't use `set -e` for
these assignments.) After the change, re-run the script and confirm it reports the
`canvas_drawing_widget_ui_test.dart` mixed file and exits non-zero. Note this is a
tooling-only fix; splitting the mixed file itself is tracked separately in
`issues/open/canvas-drawing-widget-ui-test-mixed-unit-and-widget-tests.md`.
