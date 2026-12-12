# Empty lessons-needing-review card renders as an untitled sentence

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_768_light.png (768px tablet, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/dashboard/presentation/widgets/lessons_needing_review_card.dart (LessonsNeedingReviewCard, empty branch ~line 44)

## Current

When there is nothing to review, the dashboard card shows only the sentence `No lessons flagged for review` (`es`: `No hay lecciones marcadas para revisión`) in body text, with no title, icon or action. It sits between cards that do keep their identity (`Content Library`, `Question Bank`, `Study Planner`), so the empty state reads as a stray paragraph rather than a section saying what is empty (confirmed by OCR of the 768 en/es and 1920 en PNGs, and by the empty branch in source).

## Proposed

Screen-level fix in `LessonsNeedingReviewCard`:

- Keep the same header row as the populated state (flag icon + section title) and render the empty message below it in `onSurfaceVariant` `bodyMedium`.
- Optionally add a small `TextButton` ("Browse lessons") that opens the lesson list, matching the upload action used by other empty dashboard cards.
- Use the same `Card` padding/radius as sibling dashboard cards, and let the title wrap in `es` rather than truncating.

## Acceptance

- [ ] Phone 375px: the empty review card shows a title row plus the empty message, fully readable in `en` and `es`, without overflow.
- [ ] Desktop 1200px+: the card keeps the dashboard max width and its header aligns with the sibling cards' headers.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
