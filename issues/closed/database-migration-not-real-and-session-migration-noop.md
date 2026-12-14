# Migrations don't migrate: version always stamped 1, session migration silently no-ops

Status: claimed by codex-sk at 2026-12-13T02:51:27Z
## Severity
Major — old installs silently "succeed" without migrating; data never moves.

## Audit source
Read-only code audit, data layer (Dec 2026).

## Affected area
`lib/core/data/database_migration.dart:10-17,34`, `lib/features/sessions/services/session_migration_service.dart:23-39,63-86`.

## Description
`runMigrations()` unconditionally writes the current version with no comparison and no per-version steps:

```dart
// database_migration.dart:10-17
if (!Hive.isBoxOpen(versionBoxName)) { await Hive.openBox(versionBoxName); }
await Hive.box(versionBoxName).put('version', currentVersionNum);
```

There is no version-gated upgrade path and no backfill for the `sessions` → `sessionsTyped` split. Separately, `SessionMigrationService`:

```dart
// session_migration_service.dart:34-39
if (!Hive.isBoxOpen(HiveBoxNames.focusSessions)) return;      // silent skip
final focusBox = Hive.box<String>(HiveBoxNames.focusSessions); // assumes <String>
...
final sessionsBox = Hive.box<Session>(HiveBoxNames.sessionsTyped); // assumes open+typed
```

`focusSessions` is never opened in `HiveInitializer` (only lazily by `FocusSessionRepository` as `Box<String>`), so the migration usually returns early having moved zero rows while reporting success (`_migrated = true`). When it does run, unguarded `Hive.box<T>` throws the same "already open" error as the untyped-first-open bug. There is no completion flag in storage (only a static), so it retries every cold start, and `_convertFocusSession` (L63-86) does unchecked casts (`json['actualSeconds'] as int`, `DateTime.parse`) that abort one row at a time.

## Impact
Users upgrading across versions keep stale schemas; focus sessions never merge into the typed store; every launch pays a doomed migration attempt.

## How to resolve
1. `DatabaseMigration`: read stored version, switch/upgrade step-by-step to `currentVersionNum`, write the version only on success; open the version box with an explicit type.
2. `SessionMigrationService`: ensure `focusSessions` (`Box<String>`) and `sessionsTyped` (`Box<Session>`) are open (open-if-needed with correct `<T>`) before migrating.
3. Persist a `focus_migrated_v1` flag in the version box; delete/archive migrated focus keys on success; make re-runs no-ops.
4. Make conversion null-safe (`tryParse`, `is int` checks, validate required fields, count skipped rows).
5. Add `database_migration_test.dart` + `session_migration_service_test.dart`: seed legacy boxes, run, assert moved + flagged + second run is a no-op.

## Acceptance criteria
- [ ] Version-gated upgrades with tests proving round-trip, idempotency, and source cleanup.
- [ ] No unguarded `Hive.box<T>` assumptions; no per-launch retry after success.
- [ ] Full `flutter test` passes.

## Related findings
`hive-boxes-opened-untyped-first`, data-layer test-gap issue.
