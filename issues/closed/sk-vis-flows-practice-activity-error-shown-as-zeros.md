# Practice activity block renders a load failure as real zero stats

Status: claimed by codex-dec13 at 2026-12-13T00:09:13Z
Shard: flows
Screenshots:
- build/screenshots/20261212-225006-bb71af13/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-225006-bb71af13/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-225006-bb71af13/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_loadActivity catch, ~lines 293-296; _buildActivitySection, ~lines 1141-1294; sibling error path ~lines 1367-1382)

## Current
`_loadDueCounts` and `_loadQuestionCount` failures set `_dueCountsLoadFailed` / `_questionCountLoadFailed` and the screen renders the shared error card with a retry (lines 1367-1382). `_loadActivity` is the odd one out: its catch only logs and clears `_isLoadingActivity` (lines 293-296), so `_weeklyAccuracy`, `_weeklyActivity` and `_practiceStreak` keep their initial 0s, and the mastery chips and recent-session rows simply disappear. The block then renders "0%" / "0 questions" / "0 days" exactly as it does for genuinely empty data (the current goldens already show the "0 days" streak state), so a failed `getOverallStats` is indistinguishable from a real empty week and the user is shown fabricated stats with no way to retry.

## Proposed
Screen-level change in `practice_screen.dart`: add an `_activityLoadFailed` flag, set it in the catch, and in `_buildActivitySection` return the same `ErrorRetryWidget` used by the other two loaders (title `practiceLoadFailed`, retry clears the flag and calls `_loadActivity()` again) instead of the metric column. Keep the success layout untouched. This makes all three loaders on the screen behave consistently.

## Acceptance
- [ ] Phone 375px: when `getOverallStats` throws, the activity block shows the retry error card instead of "0%" / "0 questions" / "0 days"; tapping retry re-runs `_loadActivity` and restores the metrics
- [ ] Desktop 1200px+: same state, using the same error-card style as the due-count failure
- [ ] No `flutter analyze` warnings; widget test with a throwing fake asserts the error card is shown and the zero metrics are not; affected golden updated
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
