# `TutorScreen` streaming loops call `setState` after the route can be popped (no `mounted` guard)

**Severity:** minor
**Affected area:** Teaching — `lib/features/teaching/presentation/tutor_screen.dart` (`_beginStreamingExchange` greeting path, `_sendMessageToTutor`, image path)
**Reported by:** codebase audit

## Description

Three `await for` streaming loops call `setState(() {})` on every chunk without a `mounted` check:

- `tutor_screen.dart:197-202` — initial greeting stream
- `tutor_screen.dart:252-257` — student message stream
- `tutor_screen.dart:411-416` — image interpretation stream

`PopScope(canPop: !_isInitialized)` (line 806-807) blocks casual back-presses, but `_handleBackNavigation()` (lines 544-587) pops the route after the user confirms "discard" or "save & exit". `TutorService.cancelActiveSession()` (tutor_service.dart:650) only persists a cancelled session status — it does **not** cancel the in-flight `ConversationManager` stream, so the `await for` loop keeps receiving chunks after the pop and calls `setState(() {})` on the disposed `State` → `setState() called after dispose()` FlutterError (and `_updateStreamingMessage` mutates `_displayMessages` on a dead state).

## Steps to reproduce

1. Start a tutor session and send a message that produces a multi-chunk stream.
2. While the tutor is still streaming, press back and confirm "Discard and exit" (or "Save and exit").
3. The route pops; remaining chunks still arrive → `setState() called after dispose()`.

**Expected vs Actual**

- **Expected:** `if (!mounted) return;` (or `break`) inside the `await for` loop before `setState`, so a popped screen stops consuming the stream.
- **Actual:** unguarded `setState(() {})` at lines 200, 255, 414.

## Code analysis

- `lib/features/teaching/presentation/tutor_screen.dart:197-202` — greeting loop: `await for (final chunk in _manager!.sendMessage(greeting)) { buffer.write(chunk); _updateStreamingMessage(buffer); setState(() {}); _scrollToBottom(); }`.
- `lib/features/teaching/presentation/tutor_screen.dart:252-257` — same in `_sendMessageToTutor`.
- `lib/features/teaching/presentation/tutor_screen.dart:411-416` — same in the image path.
- `lib/features/teaching/presentation/tutor_screen.dart:571-580` — "discard" path: `_cancelClosingGraceTimer(); await _tutorService.cancelActiveSession(); _manager = null; if (mounted) Navigator.of(context).pop();` — pop happens while the stream loop is still active.
- `lib/features/teaching/services/tutor_service.dart:650-660` — `cancelActiveSession` saves a cancelled `TutorSession`; no stream cancellation.

## Suggested approach

Add `if (!mounted) return;` at the top of the `await for` body (or convert the loops to check `mounted` before `setState`), and/or have `cancelActiveSession` close/cancel the active `ConversationManager` stream so the loop terminates on session cancellation.
