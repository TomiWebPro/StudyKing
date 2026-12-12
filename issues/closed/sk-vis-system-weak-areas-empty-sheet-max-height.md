# Weak-areas bottom sheet sits at maximum height for a two-line empty state

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: system
Screenshots:
- build/screenshots/20261212-033857-101a3d99/overlay_weakEmpty_en_375_light.png (375px phone: sheet is 450dp tall for a 2-line message)
- build/screenshots/20261212-033857-101a3d99/overlay_weakEmpty_en_375_dark.png (375px phone, dark: same 450dp)
- build/screenshots/20261212-033857-101a3d99/overlay_weakEmpty_es_1200_dark.png (1200px desktop, es, dark: same 450dp)
- build/screenshots/20261212-033857-101a3d99/overlay_weakPopulated_en_375_light.png (375px phone: populated sheet is 146.5dp)
- build/screenshots/20261212-033857-101a3d99/overlay_catchUp_en_375_light.png (375px phone: catch-up sheet is 311.5dp)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (WeakAreasSheet.build loading/error/data ~lines 49-53; _buildEmptyState ~lines 89-91; show ~lines 93-105)
- lib/core/widgets/empty_state_widget.dart (expanding Center ~line 27; ConstrainedBox ~line 28; SingleChildScrollView ~line 30)

## Current
Measured from the PNGs (2x, 375x800 and 1200x800 logical), the empty weak-areas sheet is 450dp tall at both widths and in both themes - exactly the default modal bottom-sheet max height (9/16 of the 800dp viewport) - while its content is only a 64dp icon plus the 2-line string `No weak areas found. Keep up the great work!` (`es`: `No se encontraron áreas por mejorar. ¡Siga así!`). The populated sheet in the same run is 146.5dp and the catch-up sheet is 311.5dp, so the empty state is the tallest sheet in the family despite having the least content. Cause: `EmptyStateWidget`'s root `Center` expands to the bounded max height the bottom sheet hands it, and the loading branch (`Center(child: LoadingIndicator())`) does the same. On a phone this covers 56% of the screen with blank surface, and at 1200px the same emptiness is centered in a 640dp-wide sheet.

## Proposed
System-level (sheet-level layout, shared widget support):
- Add a compact variant to `EmptyStateWidget` (e.g. `EmptyStateWidget.compact(...)` or a `compact: true` flag) that replaces the expanding `Center` with `Padding(24) + Column(mainAxisSize: MainAxisSize.min)`.
- Use it in `WeakAreasSheet._buildEmptyState`, and give the loading branch a content-sized box (e.g. `SizedBox(height: 160, child: LoadingIndicator())`).
- Keep the populated path (`SubjectSelectionSheet`) unchanged; it already shrink-wraps.
- Do not change copy, icon or colors.

## Acceptance
- [ ] Phone 375px: `overlay_weakEmpty_*_375_*` sheet height is at most ~180dp (vs 450 today), en and es, light and dark
- [ ] Desktop 1200px+: the same sheet stays content-sized inside the 640dp-wide sheet
- [ ] Populated weak-areas sheet height (146.5dp) and catch-up sheet height (311.5dp) are unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
