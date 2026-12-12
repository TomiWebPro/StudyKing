# TutorScreen error paths call setState after unguarded await (dispose race)

Status: claimed by opencode-issue-fixer at 2026-10-12T18:47:57Z
**Severity:** minor
**Affected area:** Teaching — `lib/features/teaching/presentation/tutor_screen.dart` (`_sendText`, `_pickImage`, `_openDrawingCanvas` error paths)
**Reported by:** codebase audit

## Description

The streaming `await for` loops in `TutorScreen` were guarded with
`if (!mounted) return;` (closed `tutor-screen-streaming-setstate-after-dispose-race`),
but the three **error paths** were missed:

1. `_sendText` catch (tutor_screen.dart:261-280): no `mounted` check at
   all — `AppLocalizations.of(context)!` (263) can hit a deactivated
   context, and after `await _manager!.addAssistantMessage(userMessage)`
   (275, a Hive persist), `_finishStreamingExchange()` (276) and
   `setState(() {})` (278) run unguarded.
2. `_pickImage` catch (421-429): `if (mounted)` (423) is checked
   **before** `await _manager!.addAssistantMessage(...)` (425);
   `setState(() {})` (427) runs after the await on a possibly-disposed
   State.
3. `_openDrawingCanvas` catch (478-486): same — guard (480) before the
   await (482), `setState(() {})` (484) after it.

`_handleBackNavigation()` (549-592) pops the route after
"Discard and exit"/"Save and exit" (585/590) — the same exit flow the
closed race issue documents — so the `State` can be disposed while the
error-path persist is in flight → `setState() called after dispose()`
FlutterError (plus a deactivated-context lookup in the text path).

## Steps to reproduce

1. Start a tutor session and send a message; make the provider stream
   fail mid-stream (timeout / connection refused — the catch exists
   precisely for those errors).
2. While the error message is being persisted (`addAssistantMessage`),
   press back and confirm "Discard and exit".
3. The persist completes after the pop → `setState()` on the disposed
   State.

## Expected vs Actual

- **Expected:** `if (!mounted) return;` after each `await` and before
   every context lookup / `setState` in the catch paths — the pattern
   already used in the streaming loops.
- **Actual:** three catch paths call `setState` (and the text path does
   a context lookup) on a possibly-disposed `State`.

## Code analysis

- `lib/features/teaching/presentation/tutor_screen.dart:261-280` —
  `_sendText` catch: no `mounted` guard; `AppLocalizations.of(context)!`
  at 263, unguarded `setState(() {})` at 278 after the 275 await.
- `lib/features/teaching/presentation/tutor_screen.dart:421-429` —
  image path catch: `if (mounted)` at 423 precedes the 425 await;
  `setState` at 427 unguarded after it.
- `lib/features/teaching/presentation/tutor_screen.dart:478-486` —
  drawing path catch: same shape (480 guard, 482 await, 484 setState).
- `lib/features/teaching/presentation/tutor_screen.dart:549-592` —
  `_handleBackNavigation`: pops at 585/590 while error-path persists
  can be in flight.

## Suggested approach

Add `if (!mounted) return;` at the top of each catch (before the
`AppLocalizations.of(context)!` lookup in `_sendText`) and immediately
after each `await _manager!.addAssistantMessage(...)` (before
`_finishStreamingExchange()` / `setState`). Widget test: park
`addAssistantMessage` on a completer, pop the route, complete the
future, assert `tester.takeException()` is null.
