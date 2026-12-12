# Question input widgets call setState after awaits without mounted guards
Status: claimed by ling-fix-agent at 2026-10-12T06:24:18Z

**Severity:** minor
**Affected area:** Questions presentation widgets — `audio_recording_widget.dart`, `file_upload_widget.dart`, `question_card_widget.dart`
**Reported by:** codebase audit

## Description

Three question-answer input widgets call `setState()` after `await`ing platform-channel calls (file picker, audio recorder start/stop/permission, vision interpretation) with no `mounted` check. If the widget is disposed while the asynchronous call is in flight (user navigates to the next question, pops the screen, or the OS file picker returns after the screen was removed), `setState` is invoked on a disposed `State`, which Flutter reports as a "setState() called after dispose()" error.

The codebase already fixes this class of bug elsewhere (e.g. exam/practice session screens guard every post-await `setState` with `if (!mounted) return;`), but these three widgets were missed.

## Steps to reproduce

1. Open a practice/tutoring session with a `graphDrawing`/`fileUpload`/`audioRecording` question.
2. Trigger the file picker / audio record toggle / vision pick, and navigate away (next question or back) while the platform call is still in flight.
3. Observe the Flutter error log when the awaited call completes.

**Expected vs Actual**

- **Expected:** post-await `setState` calls are guarded with `if (!mounted) return;`, matching `exam_session_screen.dart` and `session_tracker_screen.dart`.
- **Actual:** `setState` runs unconditionally after the await; on a disposed widget this throws/logs "setState() called after dispose()".

## Code analysis

- `lib/features/questions/presentation/widgets/audio_recording_widget.dart:53-81` — `_toggleRecording()`:
  - line 54 `await _audioRecorder.stop()` → line 58/60 `setState(...)` unguarded;
  - line 69 `await _audioRecorder.hasPermission()` and line 71 `await _audioRecorder.start(...)` → line 72/75 `setState(...)` unguarded;
  - catch blocks at lines 65/81 also `setState` unguarded.
- `lib/features/questions/presentation/widgets/file_upload_widget.dart:41-52` — `_pickFile()`: line 43 `await FilePicker.pickFiles()` → line 48 `setState(() => _localAnswer = answer)` unguarded (no `mounted` check anywhere in the method).
- `lib/features/questions/presentation/widgets/question_card_widget.dart:401-419` — `_interpretImage()`: line 403 `await FilePicker.pickFiles(...)` → line 407 `setState(...)` unguarded; line 409 `await ...interpretImage(bytes)` → lines 412-418 `setState(...)` in both success and failure branches unguarded (only the outer `catch` at line ~420 checks `mounted`).
- Reference implementations that do it correctly: `lib/features/practice/presentation/screens/exam_session_screen.dart:112-113` (`if (!mounted) return;` immediately after the await), `lib/features/sessions/presentation/session_tracker_screen.dart:67-69`.

## Suggested approach

Add `if (!mounted) return;` after each `await` (and before each `setState`) in `_toggleRecording`, `_pickFile`, and `_interpretImage`. Widget tests that dispose the widget mid-flight (e.g. pump, start the pick, dispose, then complete the fake picker future) would catch the regression.
