# AdvisorSuggestionsRepository.markApplied discards inner put Result — applied flag update fails silently

Status: claimed by opencode-agent at 2026-10-13T17:06:07Z
## Severity
Low-medium — `markApplied` awaits `super.put(...)` inside a `Result.capture` closure and discards the returned `Future<Result<void>>`. `Repository.put` catches internally and returns `Result.failure` (never throws), so `markApplied` returns `Result.success(null)` even when the write failed and the suggestion keeps `applied: false`.

## Affected area
Planner data — `lib/features/planner/data/repositories/advisor_suggestions_repository.dart` (`markApplied`, lines 38-44).

## Description
```dart
Future<Result<void>> markApplied(String id) async {
  return Result.capture(() async {
    final existing = box.get(id);
    if (existing != null) {
      await super.put(id, existing.copyWith(applied: true));  // line 42 — Result discarded
    }
  }, context: 'AdvisorSuggestionsRepository.markApplied');
}
```
`Result.capture` only converts thrown exceptions into failures; the inner `super.put` failure is swallowed, so callers (plan advisor flows that mark suggestions applied) report success while the suggestion remains unapplied and can be re-surfaced.

## Steps to reproduce
1. Make the advisor suggestions Hive box unwritable.
2. Apply a plan advisor suggestion.
3. Observe: `markApplied` returns success, but `getUnappliedByStudent` still lists the suggestion.

**Expected vs Actual**

- **Expected:** `markApplied` propagates the `super.put` Result.
- **Actual:** write failures are masked as success.

## Code analysis
- `lib/features/planner/data/repositories/advisor_suggestions_repository.dart:38-44` — inner `super.put` Result discarded.
- `lib/core/data/repository.dart:67-75` — `put` returns `Result.failure` without throwing.

## Suggested approach
Await `super.put`, log on failure, and return its result (the same pattern already used by `BadgeRepository.create` and `SourceRepository.create`).
