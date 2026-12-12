# BadgeService unlock guard checks the definition id, but the badge map is keyed by the full badge id

Status: claimed by opencode-agent at 2026-10-14T05:18:47Z
**Severity:** medium
**Affected area:** Dashboard — `lib/core/services/badge_service.dart`, `lib/features/dashboard/data/repositories/badge_repository.dart`
**Reported by:** inline finder pass (sk-finder rules)

## Description

`BadgeRepository.getBadgeMap()` returns a map keyed by
`BadgeModel.id` (`badge_repository.dart:52` —
`{for (final b in badges) b.id: b}`). Badges are created with ids of
the form `'${definition.id}_$studentId'` (`badge_service.dart:70`).
But both `checkAndUnlockBadges` (`badge_service.dart:64`) and
`getLockedBadges` (`badge_service.dart:176`) test
`existing.containsKey(definition.id)` — the bare definition id, which
never exists as a map key.

## Steps to reproduce

1. Call `checkAndUnlockBadges('student-1')` with stats that satisfy
   a definition (e.g. `{'totalAttempts': 1}` for `first_attempt`).
2. Call it a second time with the same stats.

**Expected vs Actual**

- **Expected:** the first call unlocks the badge; the second call
  sees it already unlocked and returns an empty `newlyUnlocked` list
  and shows no notification.
- **Actual:** the `containsKey` guard is always false, so the badge
  is re-created (Hive `put` overwrites the same key) and returned in
  `newlyUnlocked` on **every** call, and a duplicate
  "badge unlocked" notification is shown after every focus session
  (`focus_timer_screen.dart:221-228` → `checkAndUnlockBadges`).
  `getLockedBadges` likewise reports every definition as locked even
  when earned.

## Code analysis

- `badge_service.dart:55` — `existing = (await
  _repository.getBadgeMap(studentId)).data!` (keyed by `BadgeModel.id`).
- `badge_service.dart:64` — `if (existing.containsKey(definition.id))
  continue;` — never true.
- `badge_service.dart:70` — badge ids are `'${definition.id}_$studentId'`.
- `badge_service.dart:176` — `getLockedBadges` repeats the same
  wrong-key check.
- `test/core/services/badge_service_test.dart:313-322` seeds
  `_badgeMap` with the definition id key, which the real repository
  never produces — the test masks the bug.

## Suggested approach

Check the full badge id instead:
`existing.containsKey('${definition.id}_$studentId')` in both
`checkAndUnlockBadges` and `getLockedBadges`. Fix the test seeding
to use the same key format, and add a regression test that a second
`checkAndUnlockBadges` call with unchanged stats returns an empty
`newlyUnlocked` list and shows no second notification.
