# TutorScreen retry after init failure crashes on late-final reassignment
Status: claimed by opencode-agent at 2026-10-13T20:52:57Z
## Severity
High — uncaught `LateInitializationError` in a gesture handler; the retry flow
is the only recovery path after a failed tutor init

## Affected area
`lib/features/teaching/presentation/tutor_screen.dart`

## Description
`_TutorScreenState` declares `late final TutorService _tutorService` (`:59`).
`_initializeTutor()` (`:97-101`) assigns it as its first statement. When
`_startLesson()` throws (e.g. Hive box not open, LLM/network failure — see
closed issue `tutor-service-raw-throw-in-start-lesson`), `_initError` is set
and `_buildInitErrorCard` renders a Retry button whose `onPressed`
(`:1109-1114`) calls `_initializeTutor()` a second time. The second assignment
to the `late final` field throws
`LateInitializationError: Field '_tutorService' has already been initialized.`
synchronously inside the gesture handler — the retry can never succeed.

## Steps to reproduce
1. Open a tutor screen in a state where `startLesson` throws (no API key,
   offline, box not open).
2. The init-error card appears.
3. Tap Retry.

**Expected vs Actual**

- **Expected:** retry re-runs initialization and recovers.
- **Actual:** uncaught `LateInitializationError`; in debug the red error
  overlay replaces the screen.

## Code analysis
- `lib/features/teaching/presentation/tutor_screen.dart:59` —
  `late final TutorService _tutorService;`
- `:97-101` — first assignment inside `_initializeTutor()`.
- `:1109-1114` — Retry `onPressed` calls `_initializeTutor()` again; there is
  no `_isInitialized` guard at the top of `_initializeTutor`.

## Suggested approach
Drop `final` (`late TutorService _tutorService;`) so retry can re-read the
service from the provider, or guard re-initialization explicitly. Add a widget
test that drives an init failure, taps retry, and expects no
`LateInitializationError`.
