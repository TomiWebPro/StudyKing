# ContentPipeline shows hardcoded English user-facing strings (error messages + progress-stage descriptions)
Status: claimed by opencode-fixer at 2026-10-12T10:37:52Z

## Severity
Medium — user-facing strings render in English regardless of locale; violates the AGENTS.md i18n convention.

## Affected area
Ingestion — `lib/features/ingestion/services/content_pipeline.dart` (`userFriendlyError`, and the `onProgress?.call(...)` descriptions); rendered by `lib/features/ingestion/presentation/upload_screen.dart` and `lib/features/ingestion/presentation/source_detail_screen.dart`.

## Description
AGENTS.md i18n conventions: user-facing strings must be localized (the "en invariant" exemption is only for **LLM-facing** strings — prompts, tutor notes — which these are not). Two distinct user-facing surfaces in `ContentPipeline` are hardcoded English:

**1. Error messages — `userFriendlyError` (`content_pipeline.dart:144-165`).**
Returns hardcoded English, e.g.:
```dart
return 'The AI service timed out. Check your internet connection or try a different model.';
return "You've been rate-limited. Please wait a moment and try again.";
return 'Your API key is invalid or expired. Update it in Settings.';
```
These reach the user via two paths:
- `processFullPipeline`'s catch (`content_pipeline.dart:451`) computes `userMsg = userFriendlyError(e)`, persists it to `source.errorMessage` (`:456`) and returns `Result.failure(userMsg)` (`:459`). The Upload screen shows it via `_error = l10n.uploadFailed(result.error ?? '')` (`upload_screen.dart:340`), and `source_detail_screen.dart` renders `source.errorMessage` (`:357-358`).

**2. Progress-stage descriptions — `onProgress?.call(status, '...')`.**
Every stage callback passes a hardcoded English description, e.g. `content_pipeline.dart:232` `onProgress?.call(ProcessingStatus.extracting, 'Extracting text from content...')`, `:260` `'Classifying content topic...'`, `:292` `'Extracting topics from syllabus...'`, `:444` `'Pipeline complete'`. These are stored into `_processingStageDescription` (`upload_screen.dart:330`) and rendered as `'${l10n.progressStageLabel(...)} — $_processingStageDescription'` (`upload_screen.dart:819`) and `Text(_processingStageDescription)` (`upload_screen.dart:838`), and as `Text(_reprocessingStage)` in the source detail screen (`source_detail_screen.dart:321`, fed from `:196`/`:249`). So a localized `"Step 2/5 — "` prefix is glued to an English-only description.

## Steps to reproduce
1. Set the app language to Español (Profile → language).
2. Upload a document that fails (or triggers a rate-limit / timeout) — observe the English error string.
3. Upload a document that succeeds — observe the English progress descriptions during processing and in the source detail screen.

**Expected vs Actual**

- **Expected:** error messages and progress descriptions come from `AppLocalizations` (l10n keys), so they render in the user's language.
- **Actual:** hardcoded English in every locale.

## Code analysis
- `lib/features/ingestion/services/content_pipeline.dart:144-165` — `userFriendlyError` returns hardcoded English.
- `lib/features/ingestion/services/content_pipeline.dart:451,456,459` — `userMsg` persisted to `errorMessage` and returned as the failure error.
- `lib/features/ingestion/services/content_pipeline.dart:232,260,292,307,333,378,396,410,424,444` — `onProgress` descriptions are hardcoded English.
- `lib/features/ingestion/presentation/upload_screen.dart:330,340,819,838` — stores and renders `_processingStageDescription` and the failure `result.error`.
- `lib/features/ingestion/presentation/source_detail_screen.dart:196,249,321,357-358` — renders `_reprocessingStage` and `source.errorMessage`.
- AGENTS.md "i18n / Number Formatting Conventions" + "l10n Null-Coalesce Fallback Pattern": user-facing strings must be localized.

## Suggested approach
Add l10n keys for each user-facing error string and progress-stage description (e.g. `pipelineErrorTimeout`, `pipelineErrorRateLimited`, `pipelineStageExtracting`, `pipelineStageClassifying`, ...). Either pass `AppLocalizations` (or a small set of localized strings) into `ContentPipeline.processFullPipeline`/`processUpload` so `userFriendlyError` and the `onProgress` callbacks can use them, or have the pipeline return stable error/ stage **codes** and let the presentation layer map codes → l10n. Keep LLM-facing prompt strings (if any) in `en` invariant. Add an l10n-coverage assertion for the new keys and widget tests asserting the Spanish strings render for `localeName == 'es'`.
