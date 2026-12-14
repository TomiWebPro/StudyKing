# ErrorRetryWidget's Retry width depends on whether an unrelated secondary action exists

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-035135-f4211e14/lessons_error_en_375_light.png (375px phone - Retry 107dp wide)
- build/screenshots/20261213-035135-f4211e14/practice_error_en_375_light.png (375px phone - Retry 107dp wide)
- build/screenshots/20261213-035135-f4211e14/planner_error_en_375_light.png (375px phone - Retry 107dp wide)
- build/screenshots/20261213-035135-f4211e14/mentor_error_en_375_light.png (375px phone - Retry 311dp wide, secondary action present)
- build/screenshots/20261213-035135-f4211e14/tutor_error_en_375_light.png (375px phone - Retry 311dp wide, secondary action present)
- build/screenshots/20261213-035135-f4211e14/lessons_empty_en_375_light.png (375px phone - empty-state CTA 311dp wide in the same body slot)
- build/screenshots/20261213-035135-f4211e14/lessons_error_es_375x2.0_light.png (375px phone, 2x text - Retry 200dp)
- build/screenshots/20261213-035135-f4211e14/lessons_empty_en_375x2.0_light.png (375px phone, 2x text - CTA 311dp)
Source:
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, `if (secondaryAction == null) return retry;` ~line 78; stretched Column ~lines 79-85; Expanded Row ~lines 86-96)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, action `SizedBox(width: 320)` ~lines 61-71)

## Current

The primary Retry action in the shared `ErrorRetryWidget` has no width contract of its own; its width is decided by whether the caller also supplied an optional `secondaryAction`. Measured from the current run (button fill pixels, logical dp):

- No secondary action: `lessons_error`, `practice_error` and `planner_error` all render Retry as a 107dp pill hugging its label (48dp tall, centred in the 311dp content column).
- With a secondary action: `mentor_error` and `tutor_error` render Retry at 311dp (the full content column), stacked above an equally wide outlined secondary.
- At 2x text the same branch difference persists: Retry is 200dp in `lessons_error_es_375x2.0_light` (es label) while the empty-state CTA is 311dp in `lessons_empty_en_375x2.0_light`.
- The sibling `EmptyStateWidget`, which occupies the same body slot on the same screens, always uses a 320dp-capped action (311dp at phone width).

So the same primary action is ~3x narrower on the error surface than on the empty surface next to it, and adding an unrelated secondary button silently triples its width. The earlier `sk-vis-widgets-error-retry-action-reflow` covered only the two-action row order/widths and `sk-vis-widgets-empty-state-action-width-split` only EmptyStateWidget's own branches; the single-action branch of ErrorRetryWidget was never covered.

## Proposed

Widget-level fix in `error_retry_widget.dart`: give the primary Retry one width contract in every branch, independent of `secondaryAction`. Recommended: wrap it in `ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320))` with `SizedBox(width: double.infinity)` inside, so it is 311dp at phone width (matching `EmptyStateWidget`) and capped at 320dp on desktop instead of spanning the 520dp content column. Keep the existing branch for stacking vs row when a secondary action is present, and keep the retry/loading state, copy and callbacks unchanged. Do not change the empty-state widget.

## Acceptance

- [ ] Phone 375px en and es: Retry is the same width (±2dp) in `lessons_error`, `practice_error`, `planner_error`, `mentor_error` and `tutor_error`, and matches the empty-state CTA in the same slot
- [ ] Desktop 1200px+: the primary action is capped (320dp) in both branches and never spans the full 520dp content column
- [ ] At 2x text scale the Retry label wraps inside the button in en and es with no overflow stripe
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)


## Gate verdict

**BLOCKED.** The 1200px acceptance requires the Retry action to be 320dp in both branches. The single-action branch gives Retry 320dp at `lib/core/widgets/error_retry_widget.dart:78–87`. The two-action row at lines 89–97 splits the available width equally. At 1200px, the 520dp outer cap minus 64dp padding and 12dp spacing leaves 444dp, so Retry gets 222dp. The assertion at `test/core/widgets/error_retry_widget_test.dart:77` accepts this undersized button.

Give Retry a 320dp slot in the wide row and let the secondary action use the remaining width. Keep the existing phone stack. Assert an exact 320dp primary width in both desktop branches and check the en and es layouts at 2× text scale. Inspect the error golden diffs and refresh the affected baselines after the rendered layouts meet the acceptance criteria.

Scoped `flutter analyze` reported `No issues found!`. The Retry widget tests passed. The combined widget and visual-state golden run exited 1 with 102 passed and six failed. Flutter reported these failures.

```text
Golden "test/goldens/practice_error_es_375x2.0_light.png": Pixel test failed, 2.34%, 28056px diff
detected.
Golden "test/goldens/practice_error_es_1200_light.png": Pixel test failed, 0.91%, 34816px diff
detected.
Golden "test/goldens/planner_error_en_375_light.png": Pixel test failed, 3.27%, 39258px diff
detected.
Golden "test/goldens/planner_error_en_1200_light.png": Pixel test failed, 1.07%, 40986px diff
detected.
Golden "test/goldens/planner_error_es_375_light.png": Pixel test failed, 2.76%, 33088px diff
detected.
Golden "test/goldens/planner_error_es_1200_light.png": Pixel test failed, 0.91%, 34816px diff
detected.
#0      LocalFileComparator.compare (package:flutter_test/src/_goldens_io.dart:108:5)
#1      expectVisualGolden.<anonymous closure> (file:///home/tomi/StudyKing/test/helpers/visual_goldens.dart:232:16)
#3      expectVisualGolden (file:///home/tomi/StudyKing/test/helpers/visual_goldens.dart:225:19)
```

Golden diff images are under `failures/`.
