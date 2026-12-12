# Localized strings cached in `State` fields go stale after a locale switch (12 screens/widgets beyond ProfileScreen)
Status: claimed by opencode-builder at 2026-10-12T11:33:22Z

**Severity:** minor
**Affected area:** i18n — Session history/tracker, Content library, Upload, Source detail, Subject detail, Question bank, Study plan tab, and question-card widgets
**Reported by:** codebase audit (AGENTS.md "i18n Locale Switching Gotcha")

## Description

AGENTS.md documents the gotcha: *"any screen that caches `l10n = AppLocalizations.of(context)!` in a local variable (not inside `build`) will display stale strings until the screen is re-entered"* when the user changes language in the Profile screen (`ref.read(localeProvider.notifier).state = Locale(value)`, `lib/features/settings/presentation/profile_screen.dart:453`).

The open issue `profile-screen-error-text-stale-after-locale-switch.md` covers `profile_screen.dart` only. The **same defect** — a localized `String` resolved once and stored in a `State` field, then rendered from that field — exists in 11 more files. When `localeProvider` changes, `MaterialApp` rebuilds with the new locale but every `State` object survives (the app uses per-tab `Navigator`s — `lib/main.dart:512-513, 642-675` — and all these screens/widgets live inside a tab's navigator stack, so they stay mounted across tab switches), so the cached string keeps displaying in the old language until the screen is re-entered or the field is re-set.

The locale change is reachable from anywhere: the bottom nav always shows the Settings tab (root: `SettingsScreen`, which pushes `ProfileScreen` at `settings_screen.dart:154`), and the Dashboard header also pushes `/settings` (`dashboard_header.dart:45`). So the user can switch language while any of these screens/widgets remain mounted in another tab's stack.

**Verified stale-cache sites (field assignment → rendered from field):**

| File | Assignment (localized string cached) | Rendered |
|---|---|---|
| `lib/features/sessions/presentation/session_history_screen.dart` | `:77` `_error = AppLocalizations.of(context)!.somethingWentWrong;` | `:341-342` `_buildErrorState(theme)` |
| `lib/features/sessions/presentation/session_tracker_screen.dart` | `:132` same pattern | `:296` |
| `lib/features/ingestion/presentation/content_library_screen.dart` | `:84` same pattern | `:273-274` `ErrorRetryWidget(message: _error!, ...)` |
| `lib/features/ingestion/presentation/upload_screen.dart` | `:213` `fillRequiredFields`, `:247` `modelNotConfigured`, `:340`/`:365` `uploadFailed(...)`, `:430` `uploadFailed('')` | `:711-727` `Text(_error!, ...)` |
| `lib/features/ingestion/presentation/source_detail_screen.dart` | `:95` `sourceNotFound ?? 'Source not found'`, `:130` `somethingWentWrong` | `:268-273` |
| `lib/features/subjects/presentation/subject_detail_screen.dart` | `:480`, `:498` `somethingWentWrong` | `:509-521` `Text(_error!, ...)` |
| `lib/features/questions/presentation/question_bank_screen.dart` | `:135` `somethingWentWrong` | `:1277-1278` `ErrorRetryWidget(message: _error!, ...)` |
| `lib/features/planner/presentation/widgets/study_plan_tab.dart` | `:80` `_subjectsError = AppLocalizations.of(context)!.somethingWentWrong;` | `:235-244` `Text(_subjectsError!, ...)` |
| `lib/features/practice/presentation/widgets/practice_session_question_card.dart` | `:286` `_visionError = l10n.visionInterpretationFailed;`, `:294` same via `AppLocalizations.of(context)!` | `:339` `_visionError!` |
| `lib/features/questions/presentation/widgets/question_card_widget.dart` | `:419` `_visionError = l10n.visionInterpretationFailed;`, `:427` same via `AppLocalizations.of(context)!` | `:377` `_visionError!` |
| `lib/features/questions/presentation/widgets/graph_drawing_widget.dart` | `:400` `_saveMessage = l10n.drawingSaved;`, `:407` `_saveMessage = l10n.failedToSaveDrawing;` | `:151` `Text(_saveMessage!, ...)` |
| `lib/features/questions/presentation/widgets/canvas_drawing_widget.dart` | `:595` `_saveMessage = l10n.drawingSaved;`, `:602` `_saveMessage = l10n.failedToSaveDrawing;` | `:265` `Text(_saveMessage!, ...)` |

Note: `lib/features/settings/presentation/settings_screen.dart:1916,1925` (`_AiModelLoadingSheetState._error`) has the same pattern but is **not** listed — that sheet is a modal `showModalBottomSheet`, so the user cannot reach Profile to switch language while it is open, making staleness unreachable there.

## Steps to reproduce

1. On any supported locale, trigger an error/message state on one of the listed surfaces, e.g.:
   - History tab → open Session History (`/sessionHistory`) while the session repository fails (corrupt/closed Hive box) → "Something went wrong" appears in the current language; or
   - Practice tab → answer a canvas question, tap save → "Drawing saved" message; or
   - Content library → force a source-load failure.
2. Switch to the Settings tab (bottom nav) → open Profile → change the language (e.g. English → Español) → `ref.read(localeProvider.notifier).state = Locale('es')`.
3. Switch back to the tab holding the screen (per-tab `Navigator`s keep the route and its `State` alive).

**Expected vs Actual**

- **Expected:** the error/message text re-resolves against the new locale on the next build (resolve the string inside `build`, or store an error *key* and localize at render time, or `ref.watch(localeProvider)` at the widget root to force re-resolution).
- **Actual:** the previously localized string is still displayed in the old language until the screen is re-entered or the message is re-triggered.

## Code analysis

- `lib/main.dart:404,413-414` — `localeProvider` feeds `MaterialApp.locale`; changing it rebuilds the tree but preserves `State` objects.
- `lib/main.dart:642-675` — six per-tab `TabNavigator`s (`GlobalKey<NavigatorState>` each); pushed routes and their `State`s survive tab switches, which is what keeps the cached strings alive across a locale change.
- Each site follows the identical shape: `setState(() => _field = l10n.someKey)` / `_field = AppLocalizations.of(context)!.someKey` inside an async callback or catch block, then `Text(_field!)` / `ErrorRetryWidget(message: _field!)` in `build`.
- The same class is already acknowledged for `profile_screen.dart:89` in the open issue `profile-screen-error-text-stale-after-locale-switch.md`; this issue covers the remaining instances.

## Suggested approach

Apply one consistent fix to all 12 sites (matching the guidance in AGENTS.md's "i18n Locale Switching Gotcha"):

1. Preferred: don't store localized text in `State`. Store an error *key*/flag (e.g. `String? _errorKey` or an enum) and resolve `AppLocalizations.of(context)!.key` inside `build` (all these widgets already call `AppLocalizations.of(context)!` in `build`, so the text will follow the locale automatically).
2. Alternatively, make the affected widgets read `ref.watch(localeProvider)` (they are `ConsumerStatefulWidget`s) so the framework marks them dirty on locale change and re-resolve the message in `build` from stored raw data.
3. For the transient widget messages (`_saveMessage`, `_visionError`), clearing the field when the locale changes (or resolving in `build`) is sufficient.
4. Add a widget test that pumps the screen with an error state, then changes `localeProvider` and asserts the rendered text matches the new locale (the pattern the profile-screen fix should also get).
