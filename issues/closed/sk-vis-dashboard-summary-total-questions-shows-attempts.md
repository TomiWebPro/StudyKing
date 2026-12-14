# Summary "Total Questions" KPI actually counts answer attempts

Status: claimed by sk-fixer-5h at 2026-12-13T21:57:13Z
Shard: dashboard
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_es_375_light.png (375px phone, es)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-044513-5f8eb91d/summary_row_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow, fifth MetricCard ~lines 114-124)
- lib/features/dashboard/data/models/dashboard_models.dart (OverallStats.totalAttempts ~line 45)
- lib/core/services/study_progress_tracker.dart (getOverallStats, totalAttempts ~line 51 and map key ~line 94)
- lib/l10n/app_en.arb ("totalQuestions" ~line 503), lib/l10n/app_es.arb ("totalQuestions" ~line 497)

## Current
The fifth KPI tile reads `1.5K` under "Total Questions" (en) and `1,5 mil`
under "Total de preguntas" (es) in the 1200px goldens; the 375px goldens show
the same tile at half width. The value is `stats.totalAttempts`, and
`StudyProgressTracker.getOverallStats` sets `totalAttempts = attempts.length`
- one entry per submitted answer - so a question answered three times counts
three times. `OverallStats` has no question count at all. The same
substitution exists in `topic_detail_screen.dart` (~line 134), but the shared
`totalQuestions` key is also used for real question counts in the practice
results and exam screens, so it is the dashboard tile, not the key, that is
wrong.

## Proposed
Widget-level fix in `summary_row.dart`: label the tile for what it shows.
Add `totalAttempts`: "Total Attempts" / "Intentos totales" to both ARB files
and use it for the fifth tile, leaving the value unchanged. If the product
wants a real question count instead, add
`distinctQuestionsAttempted: attempts.map((a) => a.questionId).toSet().length`
to the stats map in `study_progress_tracker.getOverallStats` (next to the
existing topics count), expose it on `OverallStats`, and keep the current
label. Do not repurpose the shared `totalQuestions` key.

## Acceptance
- [ ] Phone 375px: the fifth tile's label matches the value it shows in en and es; no overflow at 1.0x/1.5x/2.0x text scale.
- [ ] Desktop 1200px+: the five-across row layout is unchanged and the new label fits on one line at 1.0x in both locales.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n en+es via ARB, locale-aware formatting via number_format_utils, no `toStringAsFixed` for UI)
