# ExamSessionScreen disposes the shared singleton ExamSessionService — crash on second navigation

## Severity
Medium — deterministic debug-mode crash ("ValueNotifier used after being disposed") the second time the exam screen is opened.

## Affected area
Practice — `lib/features/practice/presentation/screens/exam_session_screen.dart` (`initState`, `dispose`); `lib/features/practice/providers/practice_providers.dart` (`examSessionServiceProvider`); `lib/features/practice/services/exam_session_service.dart` (`dispose`).

## Description
`examSessionServiceProvider` is a plain (non-`autoDispose`) `Provider` (`practice_providers.dart:91`), so a single `ExamSessionService` instance lives for the app's lifetime. `ExamSessionService` exposes two `ValueNotifier`s (`timeRemainingNotifier`, `examActiveNotifier` — `exam_session_service.dart:158-159`) and a `dispose()` that disposes them (`exam_session_service.dart:381-384`).

The screen wires itself up and tears the shared service down:
- `initState` (`exam_session_screen.dart:76,80`): `_examService = ref.read(examSessionServiceProvider); _examService.timeRemainingNotifier.addListener(_onTimeChanged);`
- `dispose` (`exam_session_screen.dart:93-96`): `_examService.timeRemainingNotifier.removeListener(_onTimeChanged); _examService.dispose();`

So the first visit disposes the shared notifiers. On re-entry, `initState` calls `timeRemainingNotifier.addListener(_onTimeChanged)` on an already-disposed `ValueNotifier` → `ValueNotifier used after being disposed` FlutterError (debug) / broken listeners (release). The screen must not dispose a service it does not own.

## Steps to reproduce
1. Open an exam (navigates to `ExamSessionScreen`; `initState` adds the listener).
2. Leave the exam screen (`dispose` disposes the shared notifiers).
3. Open an exam again.

**Expected vs Actual**

- **Expected:** the shared `ExamSessionService`/its notifiers outlive the screen; re-entry re-adds the listener to a live notifier.
- **Actual:** the second `initState` calls `addListener` on a disposed `ValueNotifier` → debug assertion crash; release builds silently lose all previous listeners.

## Code analysis
- `lib/features/practice/providers/practice_providers.dart:91` — `examSessionServiceProvider = Provider<ExamSessionService>(...)` (non-autoDispose → singleton).
- `lib/features/practice/services/exam_session_service.dart:158-159` — `timeRemainingNotifier` / `examActiveNotifier` are instance `ValueNotifier`s.
- `lib/features/practice/services/exam_session_service.dart:381-384` — `dispose()` disposes both notifiers.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:80` — `initState` adds `_onTimeChanged` to the shared notifier.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:93-96` — `dispose` disposes the shared service.

## Suggested approach
Do not dispose a provider-owned singleton from a screen. Options:
1. Remove `_examService.dispose()` from the screen's `dispose` (keep only `removeListener`), and let the service reset its notifiers in `startExam`/`finishExam` (it already sets `.value`, so no disposal is needed).
2. Or make `examSessionServiceProvider` an `autoDispose` provider (and `ref.invalidate`/`refresh` on entry) so each screen gets a fresh service — but then the screen still must not call `dispose()` directly (Riverpod owns the lifecycle).
Add a widget test that pushes `ExamSessionScreen`, pops it, pushes it again, and asserts no `ValueNotifier used after being disposed` error.
