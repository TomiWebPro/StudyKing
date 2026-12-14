# Dashboard cards report provider failures as healthy empty/success states

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-074816-c9d8aa4d/dashboard_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261214-074816-c9d8aa4d/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261214-074816-c9d8aa4d/dashboard_empty_en_375_light.png (375px phone, empty-state surface)
Source:
- lib/features/dashboard/presentation/widgets/next_up_card.dart (NextUpCard.build ~45-50; `_dashboardWeakTopicsProvider` ~23-28)
- lib/features/dashboard/presentation/dashboard_screen.dart (due-reviews card ~439-465; `_buildSourcesCard` ~657-677; `_buildRemainingLessonsCard` ~722-740)
- lib/features/dashboard/providers/dashboard_data_providers.dart (dashboardDueReviewsProvider ~268-271; dashboardSourceCountProvider ~274-287; dashboardMasteryRemainingLessonsProvider ~410-420)

## Current
The PNGs show the healthy empty visuals: Content Library reads "No sources available"
with a muted icon, and the due-reviews card reads "All caught up!". The same visuals are
what render when the data fails: every one of these providers catches its error, logs it,
and returns an empty value (`0`, `null` or `RemainingLessonsEstimate(0, 0)`), so no
`AsyncError` ever reaches the widgets.

- `NextUpCard` computes `dueCount`/`upcomingLessons`/`weakCount` with `?? 0` / `?? []`
  (`next_up_card.dart:45-47`) and takes the green-check "All caught up!" branch when all
  are empty - which is also the state while all three providers are still loading, and
  after any failure (`_dashboardWeakTopicsProvider` maps a failed mastery query to `0`,
  line 27).
- Due Reviews: `dashboardDueReviewsProvider` returns `null` on failure
  (`dashboard_data_providers.dart:268-271`), so `dueReviewsData != null && totalDue > 0`
  is false and the else branch renders `l10n.allCaughtUp`; the `errorWidget`/`onRetry`
  passed in `dashboard_screen.dart:444-447` can never appear.
- Remaining lessons: the estimator failure is folded into `(0, 0)`
  (`dashboard_data_providers.dart:410-420`), so the card shows "No lessons left to reach
  mastery" with an empty progress bar and a dead `errorWidget`.
- Content Library: `count = sourceCountAsync.valueOrNull ?? 0` plus `isZero` mutes the
  icon and shows `l10n.noSourcesAvailable` after an I/O failure, inviting the user to
  re-upload material that already exists.

A student with a broken Hive read or mastery service is told everything is done, and
there is no way to retry from any of these cards.

## Proposed
Keep logging the failures, but surface them instead of folding them into empty values:
- Provider-level: return the error (`AsyncError`) or an explicit failure flag from the
  four providers instead of `0`/`null`/`(0, 0)`.
- Widget-level (`NextUpCard`): show a compact skeleton/spinner while all three sources
  are pending, and an error row with Retry when any fails; only show "All caught up!"
  for a successful all-empty result.
- Screen-level (the three `DashboardCard`s): render a localized compact error row with a
  Retry that invalidates the provider, keeping the `SectionHeader`; keep the existing
  empty copy for successful empty results only.

## Acceptance
- [ ] Phone 375px: with failing repository/service overrides, Next Up, Due Reviews, Remaining lessons and Content Library each show a localized error message + Retry (en and es) - never "All caught up", "No lessons left to reach mastery" or "No sources available"
- [ ] Desktop 1200px+: same, and each card keeps its SectionHeader in empty, error and data states
- [ ] With a successful empty result the existing empty copy still renders
- [ ] Retry re-runs the fetch (verified with a fake that fails once then succeeds)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Result<T> error handling, logged catches, Riverpod overrides, hand-written fakes, i18n rules)
