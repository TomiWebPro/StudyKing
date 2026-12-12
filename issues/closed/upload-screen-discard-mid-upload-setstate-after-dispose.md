# Upload screen: "Discard" pops the route mid-upload, then `_processUpload` calls `setState` on the disposed `State`

**Severity:** major
**Affected area:** Ingestion — `lib/features/ingestion/presentation/upload_screen.dart` (`_processUpload`); `lib/features/ingestion/services/content_pipeline.dart` (`cancel`)
**Reported by:** codebase audit

## Description

`_processUpload` awaits the (potentially minutes-long) `pipeline.processFullPipeline(...)` / `pipeline.processUpload(...)` calls and then calls `setState` on **every** completion path with **no `mounted` check**:

- `upload_screen.dart:314` → `await pipeline.processFullPipeline(...)` → failure path `setState` at `upload_screen.dart:335-338`
- `upload_screen.dart:352` → `await pipeline.processUpload(...)` → failure path `setState` at `upload_screen.dart:358-361`
- shared tail: `setState(() { _success = ...; _titleController.clear(); _contentController.clear(); })` at `upload_screen.dart:372-379`

Meanwhile the screen's `PopScope` (`upload_screen.dart:468-469`, `canPop: !_isUploading`) deliberately offers a **"Discard"** button while an upload is in flight. The discard handler (`upload_screen.dart:493-505`) calls `pipeline.cancel()` and then `navigator.pop()` **while the upload future is still pending**.

`ContentPipeline.cancel()` (`content_pipeline.dart:77-79`) only flips the chunked processor's cancellation flag — it does **not** complete or cancel the in-flight `processFullPipeline`/`processUpload` future (the pending LLM HTTP call / Hive writes run to completion). When the future eventually completes, `_processUpload`'s continuation runs and calls `setState` on the already-disposed `State` → `setState() called after dispose()` FlutterError (and `_titleController.clear()`/`_contentController.clear()` on disposed controllers at `upload_screen.dart:378-379`).

Note the asymmetry: the `onProgress` callback *is* guarded (`if (mounted) setState(...)` at `upload_screen.dart:327-328`) — the completion paths are not. `flutter analyze` stays silent because `use_build_context_synchronously` only flags intra-procedural context use, and `setState` after `await` is not flagged at all.

## Steps to reproduce

1. Open the content upload screen and start a **full-pipeline** upload (paste text, enable "generate questions"/"generate lessons", pick a model) — or any upload whose `processUpload` awaits Hive writes.
2. Press back while "Upload in progress" is showing.
3. Tap **Discard** in the upload-in-progress dialog (this pops the route; the pipeline future keeps running).
4. Wait for the in-flight LLM call / Hive writes to finish.

**Expected vs Actual**

- **Expected:** every `setState` after the first `await` in `_processUpload` is guarded by `if (!mounted) return;` (or the method returns early when the route is gone), so a discarded upload terminates silently.
- **Actual:** guaranteed `setState() called after dispose()` FlutterError once the discarded upload's future completes.

## Code analysis

- `lib/features/ingestion/presentation/upload_screen.dart:314` — `final result = await pipeline.processFullPipeline(...)` (long-running: LLM classification + question/lesson generation).
- `lib/features/ingestion/presentation/upload_screen.dart:335-338` — unguarded `setState` on the failure path.
- `lib/features/ingestion/presentation/upload_screen.dart:352` — `final result = await pipeline.processUpload(...)` (awaits `_findDuplicateByHash` + `_sourceRepository.create` Hive writes, `content_pipeline.dart:82-131`).
- `lib/features/ingestion/presentation/upload_screen.dart:358-361` — unguarded `setState` on the failure path.
- `lib/features/ingestion/presentation/upload_screen.dart:372-379` — unguarded final `setState` (success tail), also touching disposed text controllers.
- `lib/features/ingestion/presentation/upload_screen.dart:468-469` — `PopScope(canPop: !_isUploading)`.
- `lib/features/ingestion/presentation/upload_screen.dart:493-505` — discard handler: `pipeline.cancel()` (line 496) + `navigator.pop()` (line 502) while the upload future is pending.
- `lib/features/ingestion/services/content_pipeline.dart:77-79` — `cancel()` only delegates to `_chunkedProcessor.cancel()`; it does not complete the pending `processFullPipeline`/`processUpload` future.

## Suggested approach

Guard every post-`await` `setState` in `_processUpload` with `if (!mounted) return;` (the pattern already used for `onProgress` at line 327), or track a "discarded" flag set by the discard handler and bail out of the continuation before any `setState`. Optionally make `ContentPipeline.cancel()` complete the in-flight future (e.g. via a `Completer` raced in `processFullPipeline`) so the continuation runs promptly after discard instead of whenever the LLM call happens to return.
