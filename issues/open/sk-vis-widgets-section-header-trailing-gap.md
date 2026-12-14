# SectionHeader owns no trailing gap, so header-to-content spacing ranges from 4dp to 16dp

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-010351-e5b8815d/practice_screen_en_375_light.png (375px phone, "Recent Sessions" -> 4dp)
- build/screenshots/20261213-010351-e5b8815d/daily_activity_heatmap_en_375_light.png (375px phone, heatmap header -> 12dp)
- build/screenshots/20261213-010351-e5b8815d/summary_row_en_375_light.png (375px phone, "Summary" -> 16dp)
- build/screenshots/20261213-010351-e5b8815d/dashboard_screen_en_1200_light.png (1200px desktop, same rhythm)
Source:
- lib/core/widgets/section_header.dart (SectionHeader, ~lines 35-51 - returns only the icon/title Row)
- lib/features/practice/presentation/screens/practice_screen.dart (SectionHeader + SizedBox(height: 4), ~lines 1259-1260)
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (SectionHeader + SizedBox(height: 12), ~lines 328-332)
- lib/features/dashboard/presentation/widgets/summary_row.dart (SectionHeader inside Padding(bottom: 16), ~lines 28-31)
- lib/features/mentor/presentation/mentor_screen.dart (report dialog: SizedBox 8 after Accuracy ~line 1353, SizedBox 4 after Weak Areas ~line 1459)

## Current

`SectionHeader` renders the leading icon, title and optional trailing but no trailing spacing, so every call site invents its own gap to the content below: Practice uses 4dp, the heatmap uses 12dp, the Summary card uses 16dp, and the Mentor progress-report dialog mixes 8dp and 4dp between sections inside the same dialog. The same shared header therefore produces visibly different vertical rhythm on neighbouring cards of the same screen (and in one dialog against itself), even though the header anatomy is now consistent. The earlier SectionHeader issues covered type scale and call sites bypassing the widget, not who owns the gap.

## Proposed

Give the gap to the widget: add `spacing` (default 8dp) and optionally a `dense` flag (4dp) to `SectionHeader`, render it as bottom padding inside the widget, and delete the per-call `Padding`/`SizedBox` wrappers at the sites above. Keep the icon/title/trailing anatomy, type style and heading semantics unchanged; do not change card content or colors.

## Acceptance

- [ ] Phone 375px: every visible SectionHeader->content gap (practice, heatmap, summary) uses the documented default or an explicit `dense` variant, never an ad-hoc wrapper
- [ ] Desktop 1200px+: same rhythm, no clipping or wrapping regression
- [ ] No call site wraps SectionHeader in its own vertical Padding/SizedBox
- [ ] Mentor report dialog section gaps are uniform
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

**BLOCKED.** The spacing checks passed in the shared worktree. The Dashboard fixture changes depend on pending edits to `_buildTestApp` in `test/features/dashboard/presentation/dashboard_screen_test.dart`. The builder-only patch replaces the pending override block and uses the pending `dashboardReady`, `populatedOptionalCards`, and `checklist` parameters. The `master` index lacks those parameters. `git add lib test` would stage 157 changed paths, including unrelated database migration code and tests.

A read-only `git apply --cached --check --verbose` of the builder's Dashboard test changes against the `master` index returned exit 1.

```text
Checking patch test/features/dashboard/presentation/dashboard_screen_test.dart...
Hunk #1 succeeded at 339 (offset -7 lines).
error: while searching for:
        dashboardChecklistProgressProvider('student-1').overrideWith(
          (ref) => checklist,
        ),
      if (dashboardReady != null) ...[
...
error: patch failed: test/features/dashboard/presentation/dashboard_screen_test.dart:369
error: test/features/dashboard/presentation/dashboard_screen_test.dart: patch does not apply
```

Remove the `_optionalCardOverrides` refactor and the two `checklist:` fixture additions from the spacing patch. Keep the 8 dp gap assertions in `section_header_test.dart` and `mentor_screen_progress_test.dart`. If a Dashboard test needs a fixture for this issue, set the provider override in that test using the fixture API on `master`. Hand off the resulting issue-only patch and rerun its analysis, widget tests, and goldens against `master`.

Scoped `flutter analyze` reported `No issues found!`. The three widget and golden runs passed all 465 tests in the shared worktree.
