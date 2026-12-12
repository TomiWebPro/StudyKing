# `BadgeRepository.create` returns `Future<void>` and discards `save()`'s `Result` — failed badge writes masked as unlocked

## Severity
Medium — a failed Hive write is swallowed and the user still sees a "badge unlocked" notification for a badge that was never persisted; violates the `Result<T>` convention.

## Affected area
Dashboard — `lib/features/dashboard/data/repositories/badge_repository.dart` (`create`); caller `lib/core/services/badge_service.dart` (`checkAndUnlockBadges`).

## Description
AGENTS.md: *"Public repository and service method return types must be `Result<T>`."*
`BadgeRepository.create` (lines 16-18) returns `Future<void>` and discards the `Future<Result<void>>` returned by `Repository.save` (`lib/core/data/repository.dart:63-65` → `put` at `:67-75`). Because `save`/`put` never throw (they catch internally and return `Result.failure`), a failed Hive write is swallowed: `create` returns normally and its caller cannot detect the failure.

The caller, `BadgeService.checkAndUnlockBadges`, awaits `create`, then unconditionally adds the badge to `newlyUnlocked` and fires the "badge unlocked" notification (`badge_service.dart:72-79`) — so a failed persist is reported to the user as a successfully unlocked badge, and the badge is not actually stored.

This is the **write-method** counterpart of the closed `badge-repository-raw-return-types.md` issue, which fixed only the *read* methods (`getByStudent`/`hasBadge`/`getBadgeMap`/`getBadgeCount`); `create` was not in that issue's list.

## Steps to reproduce
1. Make the `badges` Hive box unwritable (box closed/corrupted, or disk full) so `Repository.put` returns `Result.failure`.
2. Trigger a badge unlock (an action that satisfies a `BadgeDefinition`).
3. Observe the "badge unlocked" notification even though the badge was not persisted.

**Expected vs Actual**

- **Expected:** `Future<Result<void>>`; `checkAndUnlockBadges` skips the notification / newly-unlocked list when the write fails and logs the failure.
- **Actual:** `Future<void>`; write failures are silently dropped and the badge is reported as unlocked.

## Code analysis
- `lib/features/dashboard/data/repositories/badge_repository.dart:16-18` — `create` returns `Future<void>` and discards `save(badge.id, badge)`'s `Future<Result<void>>`.
- `lib/core/data/repository.dart:63-75` — `save`/`put` return `Future<Result<void>>` and never throw (catch → `Result.failure`).
- `lib/core/services/badge_service.dart:72-79` — `await _repository.create(badge)` then `newlyUnlocked.add(badge)` + `showBadgeUnlocked(...)` regardless of write outcome.
- `issues/closed/badge-repository-raw-return-types.md` — fixed the read methods only; `create` (a write) is out of its scope.

## Suggested approach
Change `create` to `Future<Result<void>>`:
```dart
Future<Result<void>> create(BadgeModel badge) async {
  final r = await save(badge.id, badge);
  if (r.isFailure) _logger.w('Failed to create badge ${badge.id}', r.error);
  return r;
}
```
Update `BadgeService.checkAndUnlockBadges` (`badge_service.dart:72`) to branch on `isFailure` (log with `_logger.w`, skip `newlyUnlocked.add` and the notification on failure). Add a unit test with a fake/handled repository whose `save` returns `Result.failure`, asserting `create` propagates the failure and `checkAndUnlockBadges` does not report the badge as unlocked.
