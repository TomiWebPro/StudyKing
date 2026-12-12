# Recent-session rows hide the subject, so equal scores are indistinguishable

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildActivitySection recent-session rows, ~1215-1264; row text ~1252)
- lib/core/data/models/session_model.dart (Session.subjectId, ~96)
- lib/core/data/models/subject_model.dart (Subject.name / Subject.color)

## Current

The Recent Sessions list renders each row as `'$date — $score'` only (e.g.
"1/3/2025 — 80%", "1/1/2025 — 80%"), preceded by the same generic check icon for
every row. The golden fixture deliberately seeds two sessions from different
subjects (Mathematics `subjectId: '1'` and Physics `subjectId: '2'`) that both
score 80%, so in the PNG the two rows are distinguishable only by date; the
subject - already loaded into `_subjects` on the same screen - is never shown.
This is a screen-level information/layout gap in practice_screen.dart, not a
fixture artefact.

## Proposed

Resolve `Subject` by `session.subjectId` from `_subjects` and surface it in the
row (widget-level change inside `_buildActivitySection`):

- Suggested row: `[8px subject-colour dot] [Subject name, bodySmall,
  onSurfaceVariant, Expanded, maxLines: 1, ellipsis] [date, bodySmall] [8px]
  [score, bodySmall, FontFeature.tabularFigures]`.
- Keep the check icon only when the subject cannot be resolved (fallback to
  today's layout); otherwise the colour dot carries the visual identity and
  matches the subject-card list further down.
- No new l10n strings: subject names are data and the separator can be a
  neutral "·" or plain spacing. Keep `formatPercent` and `formatDate`.
- Row is direction-aware, so RTL keeps the dot leading and score trailing.

## Acceptance

- [ ] Phone 375px: each Recent Sessions row shows subject, date and score on one line with no overflow; the two 80% fixture rows read as different subjects (Mathematics / Physics)
- [ ] Phone 375px `es`: same single-line layout, score never ellipsized, date stays locale-formatted (e.g. 3/1/2025)
- [ ] Desktop 1200px+: rows stay single-line, left-aligned with the "Recent Sessions" header, score aligned consistently across rows
- [ ] 1200px textScale 2.0: no RenderFlex overflow; the subject name ellipsizes before the date/score
- [ ] Subject with null/unknown `subjectId` falls back to the current icon + date row
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
