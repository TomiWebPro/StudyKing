# TutorScreen image-pick happy path calls setState after unguarded await (dispose race)

Status: claimed by opencode-issue-fixer at 2026-10-12T19:47:09Z
**Severity:** minor
**Affected area:** Teaching — `lib/features/teaching/presentation/tutor_screen.dart` (`_pickImage` happy path)
**Reported by:** inline finder pass (convention scan: setState-after-await without mounted guard)

## Description

Closed `tutor-screen-error-path-setstate-after-await` fixed the three
**catch** paths, but the **happy path** of `_pickImage` was missed:

1. `pickedFile.readAsBytes()` (tutor_screen.dart:409) — real file
   I/O on the picked image; can take seconds on slow storage /
   large photos.
2. `_beginStreamingExchange()` (412), `setState(() {})` (413) and
   `_scrollToBottom()` (414) run after that await with **no**
   `mounted` check — the guard at line 405 precedes the await.

The route can be popped while the byte read is in flight
(`_handleBackNavigation` "Discard and exit", lesson-timer expiry
navigation, or a parent pop), disposing the `State` mid-read →
`setState() called after dispose()` FlutterError (debug builds) and
a stale streaming exchange started on a disposed screen (release).

## Steps to reproduce

1. Start a tutor session, tap the image button, choose Gallery.
2. While the picked image's bytes are being read, press back and
   confirm "Discard and exit".
3. The read completes after the pop → `setState()` on the disposed
   State.

## Expected vs Actual

- **Expected:** `if (!mounted) return;` immediately after
  `await pickedFile.readAsBytes()` — the same guard the streaming
  loops and the error paths already use.
- **Actual:** `_beginStreamingExchange()`, `setState(() {})` and
  `_scrollToBottom()` run unguarded after the await.

## Code analysis

- `lib/features/teaching/presentation/tutor_screen.dart:398-414` —
  `pickImage` await (398) guarded at 405, but `readAsBytes` await
  (409) is followed by unguarded UI mutation (412-414).
- Same class as closed `tutor-screen-error-path-setstate-after-await`
  and `tutor-screen-streaming-setstate-after-dispose-race`, different
  await site.

## Suggested approach

Add `if (!mounted) return;` between `readAsBytes()` and the
`base64Encode`/`_beginStreamingExchange()` calls. Widget test: gate
`XFile.readAsBytes` via a fake `ImagePickerPlatform`, dispose the
screen mid-read, complete the read, assert `tester.takeException()`
is null.
