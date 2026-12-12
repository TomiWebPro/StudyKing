# Exam/Practice session screens call `setState` and show dialogs on a deactivated context after `await` (no `mounted` guard)

**Severity:** major
**Affected area:** Practice — `lib/features/practice/presentation/screens/exam_session_screen.dart` (`_loadQuestions`), `lib/features/practice/presentation/screens/practice_session_screen.dart` (`_loadQuestions`, `_loadOrderedQuestions`, `_loadSrDueQuestions`)
**Reported by:** codebase audit

## Description

Both session screens kick off async question loading in `initState` and then touch `context` / call `setState` after the `await` **without checking `mounted`**. During loading, both screens' `build` returns a plain `Scaffold` with a `LoadingIndicator` and **no `PopScope`** (the `PopScope(canPop: false)` only wraps the active-session branches: `exam_session_screen.dart:370`, `practice_session_screen.dart:691`). The user can therefore press back / back-gesture while the repository call is in flight. After the route pops, the `State` is disposed and:

- `setState(...)` throws `setState() called after dispose()` (FlutterError), and
- `_showNoQuestionsDialog()` / `_showErrorDialog()` do `AppLocalizations.of(context)!` + `showDialog(context: context)` on a deactivated element — "Looking up a deactivated widget's ancestor is unsafe" (hard FlutterError in debug; throws in release).

The analyzer stays silent because `use_build_context_synchronously` is intra-procedural — the context use is inside the called `_show*Dialog()` methods.

## Steps to reproduce

1. Open an exam for a subject (`exam_session_screen.dart:74-81` — `initState` calls `_loadQuestions`), or start a practice session (`practice_session_screen.dart:96-114`).
2. While the loading `Scaffold` is shown, press Android back / swipe-back (or tap a question-count chip at `exam_session_screen.dart:715-721`, which re-runs `_loadQuestions` while the config screen — also PopScope-free — is up).
3. If the repo call completes after the pop: debug console shows the FlutterError; the dialog path throws when it tries `AppLocalizations.of(context)!`.

**Expected vs Actual**

- **Expected:** every `setState` and dialog call after the first `await` is guarded by `if (!mounted) return;` (as the codebase already does elsewhere, e.g. `mentor_screen.dart:133-141`).
- **Actual:** unguarded `setState` (`exam_session_screen.dart:126,133,141`; `practice_session_screen.dart` guarded for setState but see below) and unguarded dialogs (`exam_session_screen.dart:136,146`; `practice_session_screen.dart:151,160,181,191,211,250`).

## Code analysis

- `lib/features/practice/presentation/screens/exam_session_screen.dart:109-148` — `_loadQuestions`: `await _questionRepo.getBySubject(...)` (line 111) → `setState` (126, 133, 141) and `_showNoQuestionsDialog()` (136) / `_showErrorDialog()` (146), none guarded.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:151-175` — `_showErrorDialog` / `_showNoQuestionsDialog` use `AppLocalizations.of(context)!` and `showDialog(context: context)`.
- `lib/features/practice/presentation/screens/exam_session_screen.dart:350-357` — loading branch returns plain `Scaffold` (no `PopScope`); config branch `_buildConfigScreen` (line 513) has none either.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:135-227` — `_loadQuestions`: `if (mounted) setState(...)` is guarded, but `_showNoQuestionsDialog()` at 151/160/181/191/211 is not; same in `_loadOrderedQuestions` / `_loadSrDueQuestions` and `_restartSession` (250).
- `lib/features/practice/presentation/screens/practice_session_screen.dart:261-263` — `_showNoQuestionsDialog`: `final l10n = AppLocalizations.of(context)!; showDialog(context: context, ...)`.
- `lib/features/practice/presentation/screens/practice_session_screen.dart:666-674` — loading branch returns plain `Scaffold` (no `PopScope`).

## Suggested approach

1. In `exam_session_screen.dart:_loadQuestions`, add `if (!mounted) return;` immediately after `await _questionRepo.getBySubject(...)` (and after the catch's log, before `_showErrorDialog`).
2. In `practice_session_screen.dart`, guard all six `_showNoQuestionsDialog()` call sites (and any `_showErrorDialog`) with `if (!mounted) return;` / `if (!mounted) { ... }`.
3. Optionally wrap the loading scaffolds in `PopScope(canPop: false)` so back is disabled during load — matching the active-session branches.
