# Recent Sessions rows give subject, date and score the same weight and ink

Status: open
Shard: flows
Screenshots:
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261214-063017-15273ab8/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261214-063017-15273ab8/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (PracticeScreen._buildActivitySection: `detail` style ~lines 1157-1158; recent-session rows ~lines 1247-1319, single-line row text ~1291-1315, stacked large-text row ~1270-1289)

## Current

The Recent Sessions row renders its subject name, date and score with one
style: `detail` = `labelLarge` forced to `FontWeight.w600` in `onSurface`
(practice_screen.dart:1157-1158), reused at lines 1303-1312. "Mathematics",
"1/3/2025" and "80%" therefore have the same size, weight and ink, so the
result of the session carries no more emphasis than its date and the row
reads as three peers. At 768px the subject is the row's only `Expanded`
child, so its metadata is pushed to the opposite edge (~538dp of blank space
for a short subject name) and the row reads as two unrelated groups. The
stacked large-text variant used below 600px at 1.5x/2.0x (lines 1270-1289)
still styles the date and score identically. Applies to en/es, light/dark.

## Proposed

Screen-level change in `_buildActivitySection`:
- Keep the subject as the primary label (`bodyMedium`, `onSurface`, ellipsis)
  and demote the date to `labelMedium`/`bodySmall` in
  `colorScheme.onSurfaceVariant`.
- Render the score in `labelMedium` w600 with `FontFeature.tabularFigures()`
  (keep it `onSurfaceVariant` if no semantic accuracy color is available) so
  the result is the emphasised element.
- At `sm`+ keep the three parts visually grouped: constrain the row's content
  (e.g. `Flexible` subject instead of `Expanded`, or a `Wrap`/max-width row)
  so the metadata follows the subject rather than being pushed to the far
  edge; leave the 375px layout as-is if right alignment is preferred there.
No new l10n strings are needed (subject names and dates are data).

## Acceptance

- [ ] Phone 375px at 1.0x and 2.0x (en/es, light/dark): subject reads as primary, date as secondary, score as the emphasised result; the score is never truncated and the row does not overflow.
- [ ] Tablet 768px and desktop 1200px+: the label and metadata form one visual group (metadata starts in the left half of the row) and the hierarchy matches the phone.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
