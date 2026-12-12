# TutorService.startLesson Uses Raw throw in Public Method

Status: claimed by sk-fixer-agent at 2026-10-12T16:22:09Z
**Severity:** major (fails the project architecture gate: `flutter test` is red)
**Affected area:** Teaching — TutorService lesson start
**Reported by:** inline finder pass (sk-fixer)

## Description

`TutorService.startLesson` (a public service method) contains a raw
`throw StateError(...)` statement. `AGENTS.md` error-handling
conventions state: "`throw` is only allowed in private helper methods
or config validation at startup." The project's own architecture gate
(`test/architecture/architectural_constraints_test.dart`, group
"Service/Repository throw statements") scans every file under
`lib/**/services/` and `lib/**/repositories/` and fails on any line
starting with `throw ` that is not in its allowlist. `tutor_service.dart`
is not allowlisted, so the whole test suite reports 1 failure
(12398 passing, 1 failing).

## Steps to reproduce

1. Run `flutter test test/architecture/architectural_constraints_test.dart`.
2. Observe failure: `Raw throw violations in services/repositories (1):
   lib/features/teaching/services/tutor_service.dart: 1 throw(s)`.
3. Run the full `flutter test` — the suite is red because of this one site.

## Expected vs Actual

- Expected: no `throw` statement anywhere in
  `lib/features/teaching/services/tutor_service.dart`; a failed lesson
  start still rolls the session back (tutor session marked cancelled,
  scheduled session restored to planned) and propagates the error to
  the caller, exactly as today.
- Actual: `startLesson` does `throw StateError(lessonPlanResult.error
  ?? 'Lesson plan generation failed')` on the lesson-plan failure path,
  tripping the convention and the architecture gate.

## Code analysis

- `lib/features/teaching/services/tutor_service.dart:194-196` — the
  raw `throw StateError(...)` inside the public `startLesson` try block.
- `lib/features/teaching/services/tutor_service.dart:220-240` — the
  catch block that rolls back (cancelled status + scheduled-session
  restore) and `rethrow`s; `rethrow` is fine (does not match the
  gate's `startsWith('throw ')` check).
- `lib/features/teaching/services/conversation_manager.dart:137-181` —
  `generateLessonPlan` never returns `Result.failure` (it falls back to
  a default plan or lets the LLM exception propagate), so the failure
  branch is defensive; the propagation contract must be kept regardless.
- `test/architecture/architectural_constraints_test.dart:204-264` —
  the gate that fails.

## Suggested approach

Replace the inline `throw` with convention-compliant propagation:
extract the rollback (cancelled status + scheduled-session restore +
log) into a private helper shared by the catch block, and on the
lesson-plan failure path roll back and propagate the `StateError` via
`return Future.error(...)` (no `throw` statement). Behavior is
unchanged for callers: same error type reaches `tutor_screen.dart`'s
catch, same rollback side effects. Add a regression test in
`test/features/teaching/services/tutor_service_test.dart` asserting
that a failed lesson start rolls the session back to cancelled and
still propagates the error.
