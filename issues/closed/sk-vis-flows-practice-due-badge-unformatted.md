# Spaced-repetition due badge shows raw digits instead of the locale-aware count

Status: claimed by codex-dec13 at 2026-12-13T00:10:39Z
Shard: flows
Screenshots:
- build/screenshots/20261212-225006-bb71af13/practice_screen_en_375_light.png (375px phone; corner badge "8")
- build/screenshots/20261212-225006-bb71af13/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-225006-bb71af13/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/practice_mode_card.dart (badge StatusBadge, ~lines 96-107; label at line 102; semantics label ~lines 40-42)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (badge value ~lines 183-186; subtitle ~lines 252-257)
- lib/features/practice/presentation/screens/practice_screen.dart (summary "Due for Review" tile, ~line 1125: formatCompactNumber)
- lib/core/utils/number_format_utils.dart (formatCompactNumber)

## Current
The same due total is formatted three different ways on one screen: the summary tile uses `formatCompactNumber(totalDue, localeName)` ("8"), the spaced-repetition card subtitle uses the localized phrase `dueQuestionsCount(totalDue)`, and the corner badge passes `badge.toString()` (line 102) with the raw number also interpolated into the semantics label. At the current count of 8 all three read "8", so the goldens look fine, but at 1,000+ the badge would show "1234" with no grouping, no compact form and no locale digits, while the tile directly above it shows "1.23K" (en) / "1,23 mil" (es). The badge also grows unbounded: measured in `practice_screen_en_375_light.png` (2x DPR) it is 46x40 device px (23x20 dp) for "8", and each extra digit adds ~7 dp inside the card's fixed 8 dp top-right inset. AGENTS.md requires locale-aware helpers for every user-facing numeric display.

## Proposed
Widget-level change: format the badge with `formatCompactNumber(badge!, AppLocalizations.of(context)!.localeName)` and reuse the same formatted string in the semantics label instead of `$badge`. No layout change; the compact form also keeps the badge small for large due counts.

## Acceptance
- [ ] Phone 375px: with a >=1000 due-count fixture the badge text equals the summary tile's compact, locale-formatted value (en and es) instead of "1234"
- [ ] Desktop 1200px+: same badge value, and its semantics label uses the formatted value; the card icon/title stay uncluttered
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
