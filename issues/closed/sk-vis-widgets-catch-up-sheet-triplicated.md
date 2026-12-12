# Catch-up sheet exists in three copies; two cannot scroll and one hardcodes 3 days away

Status: claimed by codex-study at 2026-12-12T10:38:19Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-053703-9ecbef64/overlay_catchUp_en_375_light.png (375px phone)
- build/screenshots/20261212-053703-9ecbef64/overlay_catchUp_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-053703-9ecbef64/overlay_catchUp_es_375_light.png (375px phone, es)
Source:
- lib/features/planner/presentation/widgets/daily_plans_section.dart (CatchUpSheet, ~lines 83-152; SingleChildScrollView ~line 96)
- lib/features/planner/presentation/widgets/adherence_banner.dart (_showCatchUpSheet, ~lines 89-149; Padding + Column ~lines 97-99)
- lib/features/planner/presentation/planner_screen.dart (_showCatchUpForMenu, ~lines 419-484; hardcoded daysAway ~line 421)

## Current

The `overlay_catchUp` golden shows one bottom sheet: a title, "You were away for N days. Choose a catch-up strategy:", and three stacked full-width actions (Redistribute / Extend / Regenerate). Production renders this same sheet from three independent copies:

- `daily_plans_section.dart` owns the reusable `CatchUpSheet` widget; it wraps its body in a `SingleChildScrollView` and uses `ResponsiveUtils.sheetPadding`.
- `adherence_banner.dart` rebuilds the identical sheet inline with a fixed `EdgeInsets.all(24)` and a plain `Column`, with no scroll view.
- `planner_screen.dart` rebuilds it a third time, also with `Padding(24)` + `Column`, and hardcodes `final daysAway = 3;` instead of reading the actual deviation.

So the two non-shared copies can overflow (rather than scroll) at large text scale or on a short screen, their gutters differ from the shared copy, and the planner-menu copy always claims "3 days" and labels the extend action "Extend by 3 days" even when the real missed-day count is different (the adherence banner already computes it from `AbsenceDeviation.daysSinceLastActivity`). None of the three wraps the body in `SafeArea`, so the last action can sit behind the bottom system inset.

## Proposed

Widget-level: keep exactly one implementation. Move `CatchUpSheet` to its own file (e.g. `lib/features/planner/presentation/widgets/catch_up_sheet.dart`), make it `SafeArea > SingleChildScrollView(padding: ResponsiveUtils.sheetPadding(...))`, and keep its `daysAway` + `onStrategy` parameters. Replace all three call sites with it, and compute the day count once from the real state (`state.adherenceDeviation` when it is an `AbsenceDeviation`, otherwise the missed-day count) so the description and the extend label always agree. Do not change the copy or the three-action flow.

## Acceptance

- [ ] Phone 375px: the three entry points (daily plan card, adherence banner, planner overflow menu) render the same sheet with the same title style, gutter and three actions; at 2.0x text scale the sheet scrolls instead of overflowing
- [ ] Desktop 1200px+: the sheet uses the shared sheet gutter (no fixed 24px padding) and stays inside the existing 640dp bottom-sheet width cap
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
