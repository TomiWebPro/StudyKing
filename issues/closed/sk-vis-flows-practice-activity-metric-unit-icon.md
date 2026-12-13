# Practice activity row: unitless "This Week" value and fire icon on the wrong tile

Status: claimed by codex at 2026-12-12T19:20:06Z
Shard: flows
Screenshots:
- build/screenshots/20261212-111035-b3466b63/practice_screen_en_375_light.png (375px phone, activity row "80% / 25 / 0 days")
- build/screenshots/20261212-111035-b3466b63/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-111035-b3466b63/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildActivitySection metric cards, ~lines 1161-1180)
- lib/l10n/app_en.arb / app_es.arb (thisWeek, currentStreak, accuracy, daysCount)

## Current

The three activity tiles read Accuracy "80%", This Week "25", Current Streak "0 days". The middle value is a bare integer with no unit while both neighbours carry one, and nothing says what 25 counts - especially confusing because the weekly-activity card below is also labelled "This week" but shows "0 sessions • 0 min". The icons also contradict the labels: `local_fire_department` (fire) is on This Week while Current Streak gets `star`, although fire conventionally means streak.

## Proposed

Give the This Week tile an explicit, localized unit (e.g. an ARB plural "25 questions" or reuse an existing questions-count string) and swap the icons so Current Streak uses `local_fire_department` and This Week uses a neutral icon (calendar/trending_up). Screen-level change in `practice_screen.dart` plus ARB strings; no layout change intended.

## Acceptance

- [ ] Phone 375px en+es: the This Week value includes a localized unit; no overflow or wrap-induced misalignment of the three columns
- [ ] Desktop 1200px+ at 1.0x and 2.0x text scale: same, columns stay aligned
- [ ] Icons: Current Streak uses the fire icon; This Week no longer does
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules, locale-aware number formatting)
