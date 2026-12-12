# Practice text-scale sweep stops above the mode grid it guards

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x1.0_light.png (1200px desktop, 1.0x)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x1.5_light.png (1200px desktop, 1.5x)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x)
Source:
- test/features/practice/presentation/screens/practice_screen_golden_test.dart (text-scale sweep test, canvas `Size(1200, 800)`, ~lines 517-546)
- lib/features/practice/presentation/screens/practice_screen.dart (PracticeScreen, `_buildBody` ~lines 1312-1386)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (PracticeModeGrid)

## Current
The practice text-scale sweep renders the screen on a fixed 1200x800 canvas.
At 1.0x the four mode cards ("Quick Practice", "Spaced Repetition", "Topic
Focus", "Weak Areas") are inside the frame. At 1.5x and 2.0x the "Practice
Modes" heading sits on the bottom edge of the capture and none of the mode-card
labels appear in the PNG (verified by OCR), i.e. the grid starts below the
viewport. The sweep therefore cannot detect overflow or clipping in the exact
widgets it was added to guard, at the exact scales where they break. The extra
modes grid and "Your Subjects" section are also never captured at any scale.

## Proposed
Golden-coverage scope (test-level fix, no production layout change required):
- Either render only `PracticeModeGrid` (with the same localized fixture data)
  for the 1.0/1.5/2.0 sweep, or raise the sweep canvas height until the full
  mode grid is in frame at 2.0x (verify by OCR/inspection, not by assuming).
- Keep the width sweep as-is; this issue is only about the text-scale sweep's
  vertical extent.
- If the grid genuinely overflows at 2.0x once fully visible, file the widget
  overflow separately instead of draining the exception silently.

## Acceptance
- [ ] Phone 375px: not applicable to this sweep (desktop-width canvas), but
      the width matrix goldens remain unchanged.
- [ ] Desktop 1200px+: at 1.0x, 1.5x and 2.0x the mode-card labels are all
      visible in the generated PNG (no content below the fold).
- [ ] No `flutter analyze` warnings; affected golden tests pass.
- [ ] Follows AGENTS.md (hand-written fixtures, golden placement conventions).
