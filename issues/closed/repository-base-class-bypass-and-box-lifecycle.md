# Repository layer bypasses, leaks, and silent fallbacks around Hive boxes

Status: claimed by codex-sk at 2026-12-13T02:52:57Z
## Severity
Major (bundle of related minor/major data-layer defects; fix together after the single-opener change).

## Audit source
Read-only code audit, data layer (Dec 2026).

## Affected area
`lib/core/data/repository.dart:42-56`, `lib/features/practice/data/repositories/topic_dependency_repository.dart:9-13`, `lib/features/focus_mode/data/repositories/focus_session_repository.dart:12-16`, `lib/features/practice/data/repositories/mastery_graph_repository.dart:54-64`, `lib/features/planner/data/repositories/plan_context_repository.dart:10,23-25`, `prep_budget_repository.dart:36-38`, `lib/features/settings/data/repositories/settings_repository.dart:14-15,37-38`, `lib/features/teaching/data/repositories/lesson_feedback_repository.dart:67-109`, `lib/features/settings/services/data_backup_service.dart:82`, `lib/features/sessions/services/session_migration_service.dart:63-86`, `lib/main.dart:844,853`, plus `page_metadata.dart:224` (the only `close()` in the codebase).

## Description
1. **Unguarded opens bypass the safe base class.** `TopicDependencyRepository` (`late Box<TopicDependency> _box; _box = await Hive.openBox<Topic…>` unguarded, `init()` swallows errors) and `FocusSessionRepository` (same shape) throw `HiveError: already open` on a second `init()` (hot restart, provider rebuild, test), violating the `Result<T>` convention and crashing init flows.
2. **Close/reopen recovery is unsafe** (`repository.dart:42-56`, duplicated for `HiveError` and `TypeError`): closing a box invalidates every other holder's reference; on web the close flushes to IndexedDB asynchronously, so reopen can race in-flight reads/writes; concurrent callers can both pass `isBoxOpen == false` and double-open.
3. **Raw `Box?` holders** (`plan_context_repository.dart`, `prep_budget_repository.dart`, `settings_repository.dart`) bypass the typed base class — future typing reintroduces the untyped-first bug piecemeal; `planContext` is never eagerly opened.
4. **`MasteryGraphRepository` re-attaches unsafely** (`:54-64` overrides `openBox`, then `attachBox(Hive.box<MasteryState>(masteryStates))` assuming open+typed) and the facade is already marked "Scheduled for removal in v2.0" — delete it or make `init()` return `Result`.
5. **Silent-empty fallbacks mask init failures**: `LessonFeedbackRepository.getByStudent/getByLesson/…` return `success([])` when the box isn't open; `DataBackupService:82` silently skips closed boxes — callers can't distinguish "no data" from "never opened", and backups silently omit boxes.
6. **No box is ever closed** (only `page_metadata.dart:224`), so type-version changes require the violent recovery of (2); tests/hot-restart/logout never release boxes.
7. `main.dart:844,853` opens `settings` via `.then((box)…)` continuations outside the initializer ordering.

## How to resolve
1. Route `TopicDependencyRepository`/`FocusSessionRepository` through `Repository<T>.openBox` (or add the `isBoxOpen` guard + `Result<void>` return like `TopicRepository.init`).
2. Remove close/reopen: fail loudly (`.e()` + rethrow in debug) once the single-opener issue lands; at minimum serialize opens behind a shared per-box `Future` and never close a shared box except logout/test-teardown.
3. Type the raw-`Box?` repositories (`Box<String>`/`Box<SettingsBox>`) and open them in the initializer.
4. `LessonFeedbackRepository` getters: return `Result.failure('box not open')` with `.w` log instead of `success([])`; backup must report skipped boxes.
5. Add `HiveInitializer.closeAll()` used by tests and sign-out only; document "open once, never close".
6. Session-migration casts: validate required fields, `continue`/count skipped rows (see migration issue).

## Acceptance criteria
- [ ] Double `init()` on every repository is safe (test it).
- [ ] No `openBox` outside `HiveInitializer` (grep-enforced); no silent `success([])` on closed boxes.
- [ ] Full `flutter test` passes.

## Related findings
`hive-boxes-opened-untyped-first`, `database-migration-not-real-and-session-migration-noop`, `repository-typeerror-catch-masks-bugs`.
