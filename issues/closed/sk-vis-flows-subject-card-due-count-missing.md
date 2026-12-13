# Subject cards repeat the generic "Practice available" label instead of the per-subject due counts

Status: claimed by codex at 2026-12-12T19:32:06Z
Shard: flows
Screenshots:
- build/screenshots/20261212-194700-1f1b4e98/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-194700-1f1b4e98/practice_screen_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-194700-1f1b4e98/practice_screen_en_1200_dark.png (1200px desktop, dark)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSubjectSection, ~1464; `_dueCounts` declared ~110, used ~943/~952, never passed to the card)
- lib/features/practice/presentation/widgets/subject_practice_card.dart (SubjectPracticeCard, quiz-icon row ~62-84)

## Current
Every subject row shows the same static subtitle: "Practice available" (es: "Práctica disponible"). The screen has already loaded per-subject due counts (`{'1': 5, '2': 3}` in the golden fixture) and shows the total in the summary row ("Due for review 8") and as the Spaced Repetition badge, but Mathematics (5 due) and Physics (3 due) are visually indistinguishable in the "Your Subjects" list.

## Proposed
Widget-level change: add an optional `dueCount` parameter to `SubjectPracticeCard` and render it in the existing quiz-icon row using the already-localized `l10n.dueQuestionsCount(n)` ("5 due" / "5 pendientes") when `n > 0`, falling back to the current `practiceAvailable` label when zero (no "0 due", no new ARB keys needed). Pass `_dueCounts[subject.id] ?? 0` from `_buildSubjectSection`. Keep the chevron trailing.

## Acceptance
- [ ] Phone 375px: each subject row shows its own count (e.g. "5 due" / "3 due", es "5 pendientes" / "3 pendientes") on one line beside the quiz icon at 1.0x; at 2.0x the label wraps without overflowing the card or pushing the chevron off-card.
- [ ] Desktop 1200px+: the counts render inside the row; a subject with zero due still shows "Practice available" (never "0 due").
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass; follows AGENTS.md (hand-written fakes, Riverpod overrides, i18n rules - reuse the existing pluralized `dueQuestionsCount`).
