# Practice activity tile labelled "Weekly Activity" actually shows the day streak

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200x2.0_light.png (1200px desktop, 2.0x text scale)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (`_buildActivitySection` third `StatTile`, ~lines 1174–1180; `_practiceStreak` assigned from `computePracticeStreak` at ~lines 269–273 and 285)
- lib/l10n/app_en.arb (`currentStreakLabel` line 2349, `weeklyActivity` line 2902)
- lib/l10n/app_es.arb (`currentStreakLabel` line 2349, `weeklyActivity` line 2902)

## Current

The activity card's third stat reads `Weekly Activity` (es: `Actividad Semanal`) above the value `0 days` (`0 días`) in every flows golden at every size and text scale. The value is `l10n.daysCount(_practiceStreak)` where `_practiceStreak` comes from `computePracticeStreak(...)`, while the middle tile already shows the real weekly activity (`25`, via `formatCompactNumber(_weeklyActivity)`). So one card presents two weekly metrics and the days value contradicts its label. The same label is already used elsewhere for a genuine weekly count (`weekly_chart.dart:55`), so the wording is ambiguous by design.

## Proposed

Widget-level: change the third `StatTile` label to the existing `l10n.currentStreakLabel` ("Current Streak" / "Racha Actual", already defined in both arb files and used by `session_analytics.dart:136`) and keep `l10n.daysCount(_practiceStreak)` as the value. If the product intent is truly weekly activity, the alternative is to keep the label and show `formatCompactNumber(_weeklyActivity)` instead of the streak - but the `days` unit makes the streak the correct interpretation. No new arb key is required for the primary fix.

## Acceptance

- [ ] Phone 375px: activity card shows "Current Streak" (en) / "Racha Actual" (es) above "0 days" / "0 días"; no days value is labelled "Weekly Activity"/"Actividad Semanal" (verified in regenerated practice goldens en+es, light+dark)
- [ ] Desktop 1200px+: same label/value pair at 1.0x and 2.0x text scale, no wrap-induced misalignment of the three stat columns
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (regenerate `practice_screen` goldens; no existing test asserts the old label)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
