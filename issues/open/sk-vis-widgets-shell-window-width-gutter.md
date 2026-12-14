# Shell rail shrinks the content area, but screens still centre their body on the window width

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-010351-e5b8815d/app_shell_en_1200_light.png (1200px desktop, dashboard inside StudyKingShell)
- build/screenshots/20261213-010351-e5b8815d/dashboard_screen_en_1200_light.png (1200px desktop, same screen without the shell)
Source:
- lib/core/utils/responsive.dart (ResponsiveUtils.centeredPadding, ~lines 52-65; columnInset, ~lines 94-95)
- lib/main.dart (StudyKingShell rail row, ~lines 889-923)
- lib/features/dashboard/presentation/dashboard_screen.dart (body padding via centeredPadding, ~lines 189-194)
- lib/core/widgets/screen_app_bar.dart (inset from local LayoutBuilder constraints, ~lines 110-116)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (ScreenAppBar maxWidth: dashboardMaxWidth, ~lines 22-24)

## Current

At 1200 the navigation rail plus its divider occupy ~113dp, leaving a ~1087dp content area. `ScreenAppBar` insets against those local constraints (`max(32, (1087 - 1120) / 2) = 32`), but the dashboard body calls `centeredPadding` against `MediaQuery.sizeOf(context).width`, which is still the full 1200 window: extra = (1200 - 64 - 1120) / 2 = 8, so the first card starts at 40dp. Measured in `app_shell_en_1200_light.png`: app-bar title at ~145.5dp, first card at ~153.5dp - an 8dp ragged edge. It grows with the window: at 1440 the rail column is ~1327dp, the app bar insets 103.5dp, and the body pads 160dp (56.5dp per side), so the content column silently loses ~113dp of width. The standalone dashboard golden has no mismatch (both edges at 40dp), which isolates this to the shell coordinate space. This is not the max-width-token problem tracked in `sk-vis-widgets-max-content-width-split`; the tokens are the same here, the width is measured against the wrong box.

## Proposed

Resolve the horizontal centring against the local available width instead of the raw window:
- Preferred: in `StudyKingShell`, wrap `bodyContent` (and ideally the whole Scaffold body) in a `MediaQuery` whose size width is the rail-reduced width, so every screen's `centeredPadding`/`columnInset` agrees with `ScreenAppBar` without touching call sites.
- Alternative: add an optional `availableWidth` parameter to `centeredPadding`/`columnInset` and have screens pass `LayoutBuilder` constraints.

Do not change the max-width tokens or the rail width.

## Acceptance

- [ ] Phone 375px: unchanged - no rail, 12dp gutter, app-bar title and body share the same left edge
- [ ] Desktop 1200px+: app-bar title and first body content share the same left edge (±1dp) in the shell golden
- [ ] Desktop 1440px+: the body column is the full documented max width inside the rail area, not narrower than the app bar's column
- [ ] `centeredPadding`/`columnInset` are never fed the raw window width while inside the shell
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

**BLOCKED.** The one-issue commit cannot be made with the required staging command. `git add --dry-run -- lib test` would stage 145 paths, including unrelated changes:

```text
add 'lib/core/constants/app_api_config.dart'
add 'lib/core/data/database_migration.dart'
add 'lib/main.dart'
add 'test/main_screen_test.dart'
```

`git diff HEAD -- lib/main.dart` also shows API credential and Hive startup changes in the same file as the shell fix. For the next handoff, isolate the `StudyKingShell` `LayoutBuilder` change and its `main_screen_test.dart` regression test. Keep the unrelated hunks and files in their own work before handing the shell change back to the gate.

Scoped `flutter analyze` reported `No issues found!`. All 13 main-screen widget tests and 42 dashboard golden and widget tests passed on the shared tree. The 1200px English shell golden measured a 1dp difference between the title and first card. The resize test verified the 12dp phone gutter and full 1120dp body at 1440px.

Released by sk-vis-build because the existing shell fix passed scoped analysis, the resize regression, and the 375px and 1200px English shell goldens.
