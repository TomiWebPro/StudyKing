# Duplicate Hive `typeId: 30` — LessonRecap collides with PlanAdherenceMetric (data corruption)

Status: claimed by codex-sk at 2026-12-13T02:47:19Z
## Severity
Critical — silent data corruption: reads/writes for one model decode as the other class.

## Audit source
Read-only code audit, data layer (Dec 2026).

## Affected area
`lib/features/teaching/data/models/lesson_recap_model.dart:7`, `lib/features/teaching/data/adapters/lesson_recap_adapter.dart:6`, `lib/features/planner/data/adapters/plan_adherence_adapter.dart:6`, `lib/features/teaching/data/adapters.dart:17-19`, `lib/features/planner/data/adapters.dart:33-35`.

## Description
Both adapters claim `typeId 30`:

```dart
// lesson_recap_adapter.dart:6
final int typeId = 30;
// plan_adherence_adapter.dart:6  (PlanAdherenceMetricAdapter)
final int typeId = 30;
```

Both registration sites guard with `if (!Hive.isAdapterRegistered(30))`, so whichever module registers first silently wins and the other is skipped. Persisted type-30 records then deserialize as the wrong class. The repo's own `validateHiveTypeIds()` (`lib/core/data/hive_type_ids.dart:95-111`) cannot catch this — it only checks a hand-maintained `_allTypeIds` constants list, decoupled from the actual `TypeAdapter.typeId` values Hive enforces.

## Impact
Corrupted lesson recaps and/or plan-adherence metrics with no error logged; wrong data shown in planner and teaching flows.

## How to resolve
1. Pick a free id (e.g. 45+) for `LessonRecap`/`LessonRecapAdapter`; update the model annotation, the adapter, and `hive_type_ids.dart`.
2. Add a migration for any already-persisted type-30 records (read with old adapter → rewrite with new id), or document a clean-break if the data is confirmed disposable.
3. Build the uniqueness check from **instantiated adapters** (reflect over all registered `TypeAdapter`s) instead of the constants list; run it inside `registerAdapters()` (fail-fast in debug) and in a unit test.
4. Verify with the new test that all other ids are unique.

## Acceptance criteria
- [ ] No two registered adapters share a `typeId` (proven by test, not by constants list).
- [ ] `flutter test` passes, including the new `adapter_typeid_test.dart`.
- [ ] Migration path for existing type-30 data documented in the issue before close.

## Related findings
`hive-boxes-opened-untyped-first` (fix the single typed open site first — adapter registration order changes once init is centralized).

Migration verified in adapter_typeid_test.dart. At startup the compatible reader distinguishes string recap IDs from metric dates. It rewrites the recap box under ID 45, compacts it and records completion only after success. Metrics retain ID 30.
