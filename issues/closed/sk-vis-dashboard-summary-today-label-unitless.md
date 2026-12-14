# Summary "Today" KPI shows a count with no unit

Status: claimed by sk-fixer-5h at 2026-12-13T21:56:39Z
Shard: dashboard
Screenshots:
- build/screenshots/20261213-024214-88de2320/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261213-024214-88de2320/summary_row_es_375_light.png (375px phone, es)
- build/screenshots/20261213-024214-88de2320/summary_row_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-024214-88de2320/summary_row_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/dashboard/presentation/widgets/summary_row.dart (SummaryRow, MetricCard "dailyActivity" ~line 98)
- lib/l10n/app_en.arb ("dailyActivity": "Today", ~line 3037; "questionsToday": "Questions Today", ~line 5804)
- lib/l10n/app_es.arb ("dailyActivity": "Hoy", ~line 3031; "questionsToday": "Preguntas hoy", ~line 5789)
- lib/core/services/study_progress_tracker.dart (getOverallStats, "dailyActivity": dailyAttempts, ~lines 65 and 100)

## Current
The third metric tile renders a compact number under the label "Today" (en) / "Hoy" (es): in the 1200px golden it reads `1.2K` over `Today` (`1,2 mil` over `Hoy`), and the 375px goldens show the same tile at half width. The number is `OverallStats.dailyActivity`, which `StudyProgressTracker.getOverallStats` fills from `dailyAttempts` (question attempts recorded today), but the label names only the time period, not what is counted. Nothing on the tile says whether `1.2K` means questions, cards, minutes or sessions, and the tile's Semantics label (`'$label $value'` in `MetricCard`) is read out as "Today 1.2K" for the same reason. An accurate, already-translated string (`questionsToday`: "Questions Today" / "Preguntas hoy") exists in both ARB files but is never used by a widget.

## Proposed
Widget-level change in `summary_row.dart`: label the tile with `l10n.questionsToday` (or a new, equally explicit key such as "Questions today") instead of `l10n.dailyActivity`, keeping the value and its `formatCompactNumber` formatting unchanged. Do not change the other four tiles. If the product intent is a generic "activity" score rather than an attempt count, the value should be changed to a score with a matching label instead; the current pairing of "Today" + attempt count is the defect.

## Acceptance
- [ ] Phone 375px: the third tile's label states the unit in en and es, and the label stays inside the tile at 1.0x/1.5x/2.0x text scale (no overflow; row heights stay equalized).
- [ ] Desktop 1200px+: the five-across row is unchanged, and the third tile's label fits on one line at 1.0x in both locales.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n en+es via ARB, locale-aware formatting via number_format_utils)
