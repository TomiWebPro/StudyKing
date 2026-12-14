# `Repository.openBox` catches `TypeError` and silently reopens the box (masks programming bugs)

Status: claimed by codex-sk at 2026-12-13T02:49:12Z
## Severity
Major — hides data-shape bugs behind an automatic recovery that can corrupt data.

## Audit source
Read-only code audit, error handling (Dec 2026).

## Affected area
`lib/core/data/repository.dart:49-56`.

## Description
```dart
} on TypeError catch (e) {
  _logger.w('TypeError while opening box ...');
  ... _box = await Hive.openBox<T>(boxName);
}
```

`TypeError` (wrong generic cast — e.g. a box opened as `Box<dynamic>` vs `Box<T>`) is a programming/configuration bug, not an expected Hive failure. Catching it and silently reopening the box masks the real bug and risks data-shape corruption. (The `on HiveError` recovery branch is the expected-platform-error path; only the `TypeError` branch is at issue — though if the *reopen itself* throws, that is also unhandled.)

## How to resolve
1. Delete the `on TypeError` recovery branch; log as `.e()` (unexpected, needs investigation) and rethrow so it fails fast.
2. Add a regression test that opens a box with the wrong type and asserts a loud failure instead of silent recovery.
3. Long-term: remove close/reopen entirely once the single-typed-opener issue lands (see related).

## Acceptance criteria
- [ ] No `on TypeError` recovery in `repository.dart`; wrong-type opens are loud.
- [ ] Regression test passes; full `flutter test` passes.

## Related findings
`hive-boxes-opened-untyped-first`, `repository-base-class-bypass-and-box-lifecycle`.
