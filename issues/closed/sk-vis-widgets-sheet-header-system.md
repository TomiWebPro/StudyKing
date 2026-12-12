# Bottom sheets have no shared header or gutter (Weak Areas opens as "Select Subject")

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-040509-ad45acb0/overlay_weakPopulated_en_375_light.png (375px phone)
- build/screenshots/20261212-040509-ad45acb0/overlay_weakPopulated_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-040509-ad45acb0/overlay_weakEmpty_en_375_light.png (375px phone)
- build/screenshots/20261212-040509-ad45acb0/overlay_catchUp_en_375_light.png (375px phone)
- build/screenshots/20261212-040509-ad45acb0/overlay_catchUp_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (WeakAreasSheet.show ~lines 93-105; _buildEmptyState ~lines 89-91)
- lib/features/practice/presentation/widgets/subject_selection_sheet.dart (hard-coded title ~lines 34-39; screenPadding ~line 29; SubjectSelectionSheet.show ~lines 70-86)
- lib/features/planner/presentation/widgets/daily_plans_section.dart (CatchUpSheet ~lines 83-152; fixed padding ~line 97; titleMedium title ~lines 102-105)
- lib/core/widgets/empty_state_widget.dart (fixed 32px padding ~line 31)
- lib/core/theme/app_theme.dart (bottomSheetTheme ~line 213; bottomSheetShape ~lines 395-397)

## Current
All three modal sheets share the same surface (theme `bottomSheetShape`, and a measured 640dp cap on desktop: x=280..920 of 1200), but their headers and gutters are built three different ways:
- **Weak Areas, empty**: no sheet title at all; only a centred `EmptyStateWidget` (`titleMedium`) with a fixed 32px gutter and no action or close affordance (`overlay_weakEmpty_en_375_light.png`).
- **Weak Areas, populated**: `WeakAreasSheet` delegates to `SubjectSelectionSheet`, which hard-codes the title `l10n.selectSubject` ("Select Subject", `titleLarge` + `AppWeight.emphasis`) and a `screenPadding` gutter (16px at 375, 32px at 1200). So the Weak Areas sheet is labelled as a generic subject picker (`overlay_weakPopulated_en_375_light.png`), even though `l10n.weakAreas` ("Weak Areas" / "Áreas por mejorar") already exists.
- **Catch Up**: `titleMedium` (regular weight) "How would you like to catch up?" with a fixed `EdgeInsets.all(24)` (`overlay_catchUp_en_375_light.png`).

The title's left edge therefore sits at 16px, 24px or 32px depending on which sheet is open, the title jumps between `titleLarge` bold and `titleMedium`, and the Weak Areas sheet changes identity completely between its empty and populated states. This is separate from `sk-vis-widgets-weak-empty-sheet-height` (sheet height) and `sk-vis-widgets-action-emphasis-inconsistent` (button emphasis).

## Proposed
Widget-level: add a shared `SheetScaffold` (or `SheetHeader`) under `lib/core/widgets/` with one documented contract: `titleLarge` + `AppWeight.emphasis` title, `ResponsiveUtils.screenPadding` gutter, optional trailing close `IconButton` (so sheets without a drag handle still have a dismiss affordance), and the existing `AppTheme.bottomSheetShape`.

1. Give `SubjectSelectionSheet` a `title` parameter (default `l10n.selectSubject`) plus optional `headerTrailing`, and migrate it to the shared scaffold.
2. `WeakAreasSheet` passes `l10n.weakAreas` in both states; its empty state renders the same header above a compact `EmptyStateWidget` (coordinate the compact variant with `sk-vis-widgets-weak-empty-sheet-height`).
3. Migrate `CatchUpSheet` off the fixed 24px padding to the same scaffold; leave its action emphasis to `sk-vis-widgets-action-emphasis-inconsistent`.

Do not change copy, flow or the 640dp desktop cap.

## Acceptance
- [ ] Phone 375px: Weak Areas (empty and populated) and Catch Up share one title style and one 16px left gutter; the populated Weak Areas sheet is titled "Weak Areas" (`es`: "Áreas por mejorar") and never "Select Subject"
- [ ] Desktop 1200px+: all three sheets stay 640dp wide, use the 32px gutter and the same title style; no fixed 24px/32px sheet body padding remains
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
