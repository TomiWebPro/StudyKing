# Empty weak-areas sheet inflates to the 9/16 modal height cap

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-032101-d279eac1/overlay_weakEmpty_en_375_light.png (375px phone)
- build/screenshots/20261212-032101-d279eac1/overlay_weakEmpty_es_375_light.png (375px phone, es)
- build/screenshots/20261212-032101-d279eac1/overlay_weakEmpty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-032101-d279eac1/overlay_weakPopulated_en_375_light.png (375px phone; populated comparison)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (_buildEmptyState ~lines 89-91; showModalBottomSheet without `isScrollControlled` ~lines 97-109)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget: greedy `Center` around a `SingleChildScrollView`, ~lines 29-36)

## Current
The empty weak-areas sheet is exactly 450dp tall at 1200px (9/16 of the 800dp canvas, Flutter's default cap for modal bottom sheets without `isScrollControlled`) and ~445dp at 375px, while the populated state of the same sheet is content-sized at 245dp (1200px) and ~152dp (375px), and the catch-up sheet is ~301/318dp. The empty content is only a 52dp check icon plus a two-line message; because `EmptyStateWidget`'s outer `Center` expands to the maximum sheet constraints, roughly half the screen is blank sheet above and below the message. The sheet height therefore changes by ~300dp depending on whether there are weak topics.

## Proposed
Widget-level: let the empty state shrink-wrap inside the sheet without changing its full-screen behaviour elsewhere. Add an opt-in compact mode to `EmptyStateWidget` (e.g. an `expand` flag, default true, that swaps the outer `Center` for a shrink-wrapping `Align(alignment: Alignment.center, heightFactor: 1)` or a padded `Column(mainAxisSize: MainAxisSize.min)`), and use it from `WeakAreasSheet._buildEmptyState`. Keep the sheet's 640dp max width on desktop and keep the populated sheet capped at 9/16. Do not hand-roll a fourth empty-state style.

## Acceptance
- [ ] Phone 375px: the empty weak-areas sheet is content-sized (no more than ~250dp tall), so it matches the populated sheet's compact feel in en and es
- [ ] Desktop 1200px+: the empty sheet stays 640dp wide and does not occupy the full 450dp cap
- [ ] Full-screen empty states on other screens are visually unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
