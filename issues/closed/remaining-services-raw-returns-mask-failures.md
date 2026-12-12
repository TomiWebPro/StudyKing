# Remaining services return raw types and mask repository failures as empty data (`Result<T>` convention)
Status: claimed by opencode-fixer at 2026-10-12T07:49:01Z

**Severity:** minor
**Affected area:** Teaching / Practice services — `lib/features/teaching/services/tutor_service.dart`, `lib/features/practice/services/practice_data_service.dart`, `lib/features/teaching/services/conversation_manager.dart`
**Reported by:** codebase audit

## Description

AGENTS.md: *"Public repository and service method return types must be `Result<T>`."* and the closed `services-mask-failed-result-as-success.md` issue established that `result.data ?? []` in a raw-return service **masks storage failures as success with empty data**. The big scanner sweep (`closed/scanner-public-methods-return-raw-types.md`) covered many services but missed these files, which still expose raw public returns:

**`lib/features/teaching/services/tutor_service.dart`**
- `getLessonHistory` (line 620) → `Future<List<TutorSession>>`, `result.data ?? []`
- `getSessionMessages` (line 626) → `Future<List<ConversationMessage>>`, `result.data ?? []`
- `getStats` (line 633) → `Future<Map<String, dynamic>>`, `result.data ?? {}`
- `saveMessage` (line 639) → `Future<void>` — **ignores the repository `Result` entirely**; a failed message save is silently lost with no log
- `getActiveSession` (line 643) → `Future<TutorSession?>`, `result.data ?? []`

**`lib/features/practice/services/practice_data_service.dart`**
- `fetchSubjects` (line 25) → `Future<List<Subject>>`, `result.data ?? []`. Consumer `practice_screen.dart:112-121` (`_loadSubjects`) treats the empty list as a *successful* load (`_loadError = null`), so a subject-repository failure renders as an empty subject list with **no error and no retry** — the `catch` at `practice_screen.dart:122` is unreachable because `fetchSubjects` never throws.

**`lib/features/teaching/services/conversation_manager.dart`**
- `generateLessonPlan` (line 137) → `Future<LessonPlan>` instead of `Future<Result<LessonPlan>>` (it falls back to `buildDefaultPlan()` on LLM failure, so behavior is benign today, but the signature violates the convention and gives callers no way to distinguish "LLM failed, default plan" from a real plan).

These files do not appear in any open or closed issue (the closed scanner issue lists `lesson_service`, `exam_session_service`, `llm_task_service`, `lesson_agent_service`, `focus_practice_service`, `readiness_scorer`, `session_export_service`, `data_backup_service`, `study_timer_service`, `progress_export_service`, `engagement_scheduler`, `plan_adherence_orchestrator`, `mastery_graph_service` — but not `tutor_service` getters, `practice_data_service`, or `conversation_manager.generateLessonPlan`).

## Steps to reproduce

1. Make the subject repository fail (e.g. Hive box not open / corrupted box) and open the Practice home screen.
2. Observe: subjects list is empty, no error message, no retry affordance (`practice_screen.dart:112-121` sets `_loadError = null`).
3. Same for the tutor history/stats surfaces fed by `TutorService.getLessonHistory`/`getStats`: a storage failure shows "no history" instead of an error. A failed `saveMessage` (line 639) is lost without any log line.

**Expected vs Actual**

- **Expected:** `Future<Result<List<Subject>>>`, `Future<Result<List<TutorSession>>>`, etc., with failures logged (`.w(...)`) and propagated as `Result.failure` so callers can show an error/retry — matching `session_query_service.dart`, `study_timer_service.dart` (post-fix) and the rest of the codebase.
- **Actual:** raw returns; failures silently become empty collections (or are dropped entirely in `saveMessage`).

## Code analysis

- `lib/features/teaching/services/tutor_service.dart:620-624` — `getLessonHistory`: `return result.data ?? [];`
- `lib/features/teaching/services/tutor_service.dart:626-631` — `getSessionMessages`: `return result.data ?? [];`
- `lib/features/teaching/services/tutor_service.dart:633-637` — `getStats`: `return result.data ?? {};`
- `lib/features/teaching/services/tutor_service.dart:639-641` — `saveMessage`: `await _database.conversationRepository.saveMessage(message);` — return value discarded, no logging.
- `lib/features/teaching/services/tutor_service.dart:643-648` — `getActiveSession`: `result.data ?? []`.
- `lib/features/practice/services/practice_data_service.dart:25-28` — `fetchSubjects`: `final result = await _subjectRepo.getAll(); return result.data ?? [];`
- `lib/features/practice/presentation/screens/practice_screen.dart:112-121` — consumer treats the masked-empty list as success (`_loadError = null`).
- `lib/features/teaching/services/conversation_manager.dart:137` — `Future<LessonPlan> generateLessonPlan({...})`.

## Suggested approach

Convert the listed methods to `Future<Result<T>>`: log repository failures with `_logger.w(...)` and return `Result.failure(...)` (or `Result.success([])` only for genuinely-empty *successful* queries after distinguishing the two). Have `practice_screen._loadSubjects` surface `Result.failure` as `_loadError` + retry. Make `saveMessage` return `Result<void>` and at minimum log failures. `generateLessonPlan` should return `Future<Result<LessonPlan>>` with the default-plan fallback expressed as a success value the caller can branch on.
