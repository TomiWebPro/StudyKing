# `throw` in UI event handlers and unsafe `!` on nullable injected services

Status: open

## Severity
Major — control-flow-via-exception on the UI thread and configuration mistakes surfacing as runtime `TypeError` crashes.

## Audit source
Read-only code audit, error handling (Dec 2026).

## Affected area
- `lib/features/subjects/presentation/subject_selection_screen.dart:119-123` — widget-state event handler (Save tap) does `_logger.w(...); throw Exception('Hive topics box not open');` for an expected, already-logged condition, just to reach the `catch` below.
- `lib/features/ingestion/services/bulk_ingestion_service.dart:553-557` — public `void cancelJob(String jobId)` does `firstWhere(..., orElse: () => throw StateError('Job not found: $jobId'))`. Job tiles render Cancel/Retry per job while the job list mutates (completion, auto-remove, another screen cancelling) — tapping a stale button throws on the UI callback path instead of no-op'ing. (Independently corroborated by the UI audit.)
- `lib/features/planner/services/planner_service.dart:649,733` — `lessonAgentService!.generateLesson(...)`: nullable optional dependency force-unwrapped on a network path. Same pattern recurs in `tutor_service.dart` (`_manager!`, `_llmAgent!` ~10×) and `voice_service.dart` (`_speech!`, `_tts!`); planner is highest-risk (network call).

## How to resolve
1. `subject_selection_screen`: replace `throw` with early return + user-visible handling (`_showSaveError('Seed topics skipped: topics store unavailable', null)` or equivalent); keep the `_logger.w`.
2. `cancelJob`: return early when absent (`final i = _jobs.indexWhere(...); if (i == -1) { _logger.w('cancelJob: unknown job $jobId'); return; }`), or return `Result<void>` (`Result.failure('Job not found: $jobId')`). Never `throw` across a UI callback boundary.
3. `planner_service` (and later `tutor_service`, `voice_service`): early-return `Result.failure('LessonAgentService unavailable')` with `_logger.w` when the service is null, or make the dependency non-nullable via constructor injection.
4. Add tests: cancel unknown job id (no throw), save-tap with closed topics box (error UI, no throw), planner schedule with null agent service (clean `Result.failure`).

## Acceptance criteria
- [ ] No `throw` in the three sites; `!` on injected services eliminated or guarded.
- [ ] New tests pass; full `flutter test` passes.

## Related findings
`public-io-services-return-raw-futures`, UI-audit dropdown/setState issues (`dropdown-value-sanitization-family`, `setstate-after-await-and-canceljob-firstwhere`).
