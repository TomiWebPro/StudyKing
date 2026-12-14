# Hive boxes are opened untyped first, poisoning all later typed access

Status: claimed by codex-sk at 2026-12-13T02:49:38Z
## Severity
Critical — live symptom on web: flood of `HiveError: The box "X" is already open and of type Box<dynamic>` warnings; typed reads fail and fall into a close-and-reopen recovery loop.

## Audit source
Read-only code audit, data layer (Dec 2026).

## Affected area
`lib/core/data/hive_initializer.dart`, `lib/core/data/repository.dart`, every typed repository (`topic_repository.dart`, `flashcard_repository.dart`, …), `lib/core/data/database_migration.dart`, `lib/main.dart`.

## Description
Hive binds a box's runtime type at first open per process. `HiveInitializer.initialize()` wins that race and opens most boxes **without** a type argument:

```dart
// lib/core/data/hive_initializer.dart:45-51, 64-66, 68
await Hive.openBox(HiveBoxNames.subjects);   // no <T>
await Hive.openBox(HiveBoxNames.topics);
await Hive.openBox(HiveBoxNames.questions);
await Hive.openBox(HiveBoxNames.answers);
await Hive.openBox(HiveBoxNames.sources);
await Hive.openBox(HiveBoxNames.attempts);
await Hive.openBox(HiveBoxNames.lessons);
...
await Hive.openBox(HiveBoxNames.flashcards); // no <T>
await Hive.openBox(HiveBoxNames.studyGuides);
await Hive.openBox(HiveBoxNames.conceptMaps);
await Hive.openBox(HiveBoxNames.learningPreferences);
```

Every later typed access then throws, e.g. `Repository<Topic>.openBox` → `Hive.box<Topic>(topics)` and `Repository<Flashcard>` on `flashcards`. The app only survives because `lib/core/data/repository.dart:32-48` catches the error, closes the box, and reopens it typed:

```dart
if (Hive.isBoxOpen(boxName)) {
  _box = Hive.box<T>(boxName);   // L38 — throws when box is Box<dynamic>
} ...
} on HiveError catch (e) {
  _logger.w('HiveError while opening box "$boxName"; closing and reopening with the requested type', e);
  ...
  await existing.close();
  _box = await Hive.openBox<T>(boxName);
```

Any path that does **not** go through that recovery (e.g. direct `Hive.box<T>` reads) surfaces as `Failed to get all: HiveError: The box "flashcards" is already open`. On web (IndexedDB-backed) the close/reopen churn is slower and far more visible. Related contributors found in the same audit:
- `database_migration.dart:34` — `validateSchema()` opens boxes untyped just to check them, re-poisoning them.
- `main.dart:656,844,853` and widgets open `settings` before the initializer runs, winning the first-open race with the wrong generic.
- `learningPreferences` opened dynamic in the initializer (`hive_initializer.dart:68`) but consumed as `Box<LearningPreference>` (`learning_method_analytics_service.dart:12-13`) — guaranteed conflict.
- Many boxes are never eagerly opened at all (`badges`, `engagement_nudges`, `pending_actions`, `roadmaps`, `student_availability`, `plan_advisor_suggestions`, `lesson_recaps`, `lesson_blocks`, `profile`, `settings`, `agent_memory`, `plan_context`, `llm_*`, `dashboard_layout_prefs`, `student_id`, `db_version`) — first-opener wins the type and concurrent `init()` calls race `isBoxOpen → openBox`.
- `exam_session_service.dart:413,429`, `onboarding_storage.dart:16,32`, `bulk_ingestion_service.dart:276`, `llm_usage_meter.dart:81`, `llm_task_manager.dart:132`, `llm_agent/idle_executor.dart:311`, `instrumentation_service.dart:21` re-`openBox` on hot paths.

## Impact
Warning flood, slower startup on web, fragile recovery path (close invalidates every other holder's `Box` reference; on web the close flushes to IndexedDB asynchronously so reopen can race in-flight reads/writes).

## How to resolve
1. Decide one canonical type per box (audit `answers`/`progress`/`tasks`/`examResults` first — if heterogeneous, pick one and document it).
2. Make `HiveInitializer` the **sole** opener: open the full canonical set once, each with its `<T>` (e.g. `await Hive.openBox<Topic>(HiveBoxNames.topics)`, `await Hive.openBox<Flashcard>(…)`, `await Hive.openBox<LearningPreference>(…)`).
3. Change all repositories to attach-only (never `openBox`); serialize any remaining opens behind a shared per-box `Future` cache.
4. Fix `validateSchema()` to use `Hive.boxExists()`/metadata instead of opening; remove `openBox` calls from `main.dart`, widgets, screens, and hot paths (replace with `Hive.box<T>` + init assertion).
5. Remove (or gate) the close/reopen recovery in `Repository.openBox` — fail loudly once the opener is fixed (see related issue `repository-typeerror-catch-masks-bugs`).

## Acceptance criteria
- [ ] Cold start on web logs zero "already open" warnings.
- [ ] New test `test/core/data/hive_init_test.dart` asserts every `HiveBoxNames` entry is opened exactly once with the expected `<T>` (see related issue on data-layer test gaps).
- [ ] `flutter analyze` clean; full `flutter test` passes.

## Related findings
`database-migration-not-real-and-session-migration-noop`, `repository-base-class-bypass-and-box-lifecycle`, `repository-typeerror-catch-masks-bugs`, Hive-encryption issue (cipher must be passed at the single open site once this lands).
