# Catch-up bottom sheet is unbounded at desktop width

Status: claimed by codex-study at 2026-12-12T10:39:11Z
Shard: system
Screenshots:
- build/screenshots/20261212-081617-a1ecbc59/overlay_catchUp_en_375_light.png (375px phone)
- build/screenshots/20261212-081617-a1ecbc59/overlay_catchUp_en_1200_dark.png (1200px desktop, dark)
Source:
- lib/features/planner/presentation/widgets/daily_plans_section.dart (CatchUpSheet ~line 83; showModalBottomSheet ~line 72; width: double.infinity buttons ~113, ~125, ~137)

## Current

On the 1200px desktop render the catch-up modal bottom sheet spans the entire
viewport width: the description text runs edge to edge and all three action buttons
(`width: double.infinity`) stretch across the full 1200px, so short labels float in
enormous buttons. The phone render is fine; the sheet is only unbounded on wide
screens. (Same family as the already-filed `sk-vis-widgets-confirmation-dialog-unbounded-desktop`
and `sk-vis-widgets-snackbar-unbounded-desktop`, but a different surface; not covered by
`sk-vis-widgets-catch-up-sheet-triplicated`, which is about content duplication.)

## Proposed

System/widget-level fix: constrain the sheet content, e.g. wrap the
`SingleChildScrollView` in `Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: ...))`
(or use `ResponsiveUtils.formMaxWidth` = 840 for consistency with the planner column),
and/or present it as a dialog at ≥md breakpoints. Keep the phone layout unchanged.
The same sheet is opened from `adherence_banner.dart` (~89) and `planner_screen.dart` (~419),
so fix it once inside `CatchUpSheet` rather than at each call site.

## Acceptance

- [ ] Phone 375px: unchanged sheet layout and button widths
- [ ] Desktop 1200px+: sheet content (text + the three buttons) capped at ≤840dp and centered; no full-width buttons
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
