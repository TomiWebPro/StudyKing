# EngagementNudgeRepository discards inner write Results — nudge updates fail silently as success

Status: claimed by fixer-1791918736 at 2026-10-13T19:12:16Z
## Severity
Low-medium — `markActedUpon` and `deleteOld` await `super.put`/`super.delete` inside `Result.capture` closures and discard the returned `Future<Result<void>>`. `Repository.put`/`delete` catch internally and return `Result.failure` (never throw), so both methods return `Result.success(null)` even when the Hive write failed: acted-upon flags are never persisted and old nudges are never deleted.

## Affected area
Core data — `lib/core/data/repositories/engagement_nudge_repository.dart` (`markActedUpon` lines 54-61, `deleteOld` lines 83-90).

## Description
```dart
Future<Result<void>> markActedUpon(String id) async {
  return Result.capture(() async {
    final nudge = box.get(id);
    if (nudge != null) {
      await super.put(                                      // line 56 — Result discarded
          id, nudge.copyWith(wasActedUpon: true, actedUponAt: DateTime.now()));
    }
  }, context: 'markActedUpon');
}
```
`Result.capture` only converts thrown exceptions; the inner write failure is swallowed. Callers (engagement/mentor flows marking nudges acted upon) therefore report success while the nudge keeps `wasActedUpon: false` and can be re-surfaced. Same defect in `deleteOld` (line 86: `await super.delete(n.id);` discarded in a loop).

Note: the closed `engagement-scheduler-discards-nudge-save-results` and `mentor-wellbeing-service-discards-nudge-create-results` issues fixed the service layer; the repository-level masking below them remains.

## Steps to reproduce
1. Make the engagement nudges Hive box unwritable.
2. Act on an engagement nudge.
3. Observe: `markActedUpon` returns success, but `getUnactedByStudent` still lists the nudge.

**Expected vs Actual**

- **Expected:** `markActedUpon`/`deleteOld` propagate the write Result.
- **Actual:** write failures are masked as success.

## Code analysis
- `lib/core/data/repositories/engagement_nudge_repository.dart:54-61` — `markActedUpon` discards `super.put`'s Result.
- `lib/core/data/repositories/engagement_nudge_repository.dart:83-90` — `deleteOld` discards each `super.delete`'s Result.
- `lib/core/data/repository.dart:67-75,97-105` — base write methods return `Result.failure` without throwing.

## Suggested approach
Await the super call, log on failure with the original error, and return its Result (the pattern already used by `BadgeRepository.create` and `SourceRepository.create`).
