# Icon-only buttons have no semantic label (pagination chevrons, canvas close, star rating)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)

Source:
- lib/features/teaching/presentation/tutor_screen.dart (`_DrawingCanvasDialogState`, close IconButton ~line 1425)
- lib/features/teaching/presentation/widgets/lesson_feedback_widget.dart (five star IconButtons, ~line 142; widget is used by tutor_screen)
- lib/features/lessons/presentation/widgets/lesson_block_card.dart (previous/next page IconButtons, ~lines 592 and 616)

## Current
Several icon-only buttons provide neither `tooltip:` nor `Semantics(label:)`, so
TalkBack/VoiceOver announce only "button":
- The close button of the drawing-canvas dialog (`Icon(Icons.close)`) - the
  dialog opened from the tutor composer's "open drawing canvas" button shown in
  the tutor golden.
- The five star-rating buttons in the lesson feedback widget: five identical
  unlabeled buttons (they are also constrained to 36x36dp, below 48dp; the size
  half is covered by `sk-vis-system-icon-button-touch-targets`).
- The previous/next page chevrons in the lesson block carousel, which are
  direction-aware visually but unlabeled.

`l10n.previous`, `l10n.next` and `l10n.close` already exist, so this is purely
a missing-label defect. Distinct from `sk-vis-system-duplicate-semantics-labels`
(labels repeated) and `sk-vis-system-tutor-voice-output-label` (wrong label).

## Proposed
Widget-level:
- Add `tooltip: l10n.close` to the canvas dialog close button.
- Add `tooltip: l10n.previous` / `tooltip: l10n.next` to the two pagination
  chevrons.
- For each star, wrap in `Semantics(label: l10n.starRating(starValue), button: true, selected: ...)`
  (or add a `tooltip:`) so the five buttons are distinguishable; add a new
  `starRating` ARB key in en/es if needed. Also bump their constraints from
  36x36 to >=48x48.
- Keep all labels localized (no hardcoded English).

## Acceptance
- [ ] Phone 375px: with a `SemanticsTester`/`tooltip` assertion, each listed icon-only button exposes a non-empty localized label; the five stars are individually distinguishable
- [ ] Desktop 1200px+: no layout regression in the feedback row or lesson carousel from the added tooltips/larger targets
- [ ] en and es both resolve the labels (no hardcoded English)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
