# Six-worker subsystem audit (Dec 2026, HEAD 71ff5e42)

Status: open

## Audit source

Six parallel codebase workers + `flutter analyze`, HEAD `71ff5e42`
(`fix(audit): Hive encryption/type-ids, secure API keys, real migrations…`).
Pulled `8e5e9876 → 71ff5e42`; local WIP stashed, `flutter pub get` clean,
`flutter analyze`: 1 warning + 1 style info + ~477 `material.dart → material_ui`
infos from this machine's custom Flutter `[user-branch] 3.50.3` (not app code).
i18n explicitly excluded from this audit.

## Worker 1 — Learning loop (teaching / practice / flashcards / questions)

### Well
- Clean `services / repositories / models / adapters / providers / presentation` split; services depend on repos, not Hive.
- `Result<T>` discipline in `spaced_repetition_service.dart`, `mastery_recorder.dart`
  (`needsManualReview` for unevaluatable answers), `mistake_review_service.dart`,
  `exercise_evaluator.dart`, `flashcard_review_service.dart`, `question_variant_service.dart`.
- Real SM-2 (ease floor 1.3, 200-day cap, DST-safe day diff, forgetting curve,
  variant-family dedup) + `ReadinessScorer` (urgency/readiness/recency/confidence-gap,
  wrong-variant boost). Lesson-end persists exercises into SM-2; `mounted` guards +
  double-submit guard in session screens. Broad test mirror.

### Potential issues
- `tutor_service.dart:410 rethrow`, `:418 Future.error`; `conversation_manager.dart:484,583 rethrow`;
  `practice_screen.dart:246-280 throw StateError` in a locally-caught loader.
- `!` hotspots: `question_variant_service.dart:88 llmResult.data!`,
  `question_repository.dart:145 q.markscheme!`, `question_card_widget.dart:420+ result.data!/_localAnswer!`,
  flashcard generators `result.data!.trim()` / `saveResult.error!`.
- Deprecated binary-grade paths (`updateNextReview`, `_masteryLevelToGrade`) still callable;
  `getQuestionsDueForReview` sorts whole box + mutable `dueWindowTolerance`;
  `ReadinessScorer` load-errors swallowed, non-atomic `_loading`.
- `FlashcardReviewService:132-141` drops `reviewLog` on save — per-card history lost across restarts.

### Missing vs vision
Voice output-only (no STT closed loop); canvas is a question widget, no live "grade my
strokes inline" tutor path; no multi-turn guide-don't-tell scaffolding or in-lesson retry loop;
no per-student FSRS fitting; no single scheduler fusing overdue+weak+variant-novel;
no "remaining lessons to mastery" count.

## Worker 2 — Planning & mentorship (mentor / planner / dashboard / sessions / focus)

### Well
- `Result<T>` + `static final` loggers + `.w()` for expected paths across `MentorService`,
  `PlannerService`, `DashboardService`, `StudyTimerService`, `ActionExecutor`.
- Override-friendly providers (`planner_providers.dart:23-34`, `mentor_providers.dart:80-102`).
- `scheduleLesson` saves session first, then off-period prep via `IdleExecutor.enqueuePrepTool`;
  re-read-before-write protects `lessonReady`; conflict check reused by mentor handler;
  `addCalendarDays`/UTC-midnight diffs DST-correct.
- Two-phase `requiresConfirmation` + single-use arg-bound `confirmationToken` on
  schedule/modify/rest-day tools + keyword-path dialog. Wellbeing capped at 5/day,
  best-effort, never throws into chat. Dense tool tests (28) + planner/adherence suites.

### Potential issues
- `!`/`parse` hotspots: `mentor_context_builder.dart:249 _focusService!, 747 _systemMonitor!,
  791 _llmConfig!, 1077 pageStart!, 1069 double.parse(confidence!)`;
  `mentor_wellbeing_service.dart:77,96,135 data!`; `review_mistakes_tool.dart:159 markscheme!`;
  `mentor_screen.dart:673 plan.goal!, 1022 _suggestedAction!, 1346 reportResult.data!`;
  `suggestNextAction` unchecked `as String` cast.
- Clock drift: several `PlannerService` getters + `todayAdherenceProvider` use `DateTime.now()`
  instead of injected `clockProvider`; `MentorScheduleHandler` seeds wall-clock +1h (DST-unsafe).
- Non-atomic: `ActionExecutor._executeReschedule` cancels before re-booking;
  `cancelLesson` marks `completed:true` (inflates completion/streaks); fuzzy title miss books
  `topicId ?? ''` orphans; `getConsecutiveStudyDays` counts `duration>0` even if not completed;
  inactivity nudges mistyped as `overwork`.
- `focus_timer_screen` per-second `setState` + unguarded stacked dialogs; fire-and-forget
  `_recordAdherence/_loadStats`.

### Missing vs vision
Only recalled fact is `wellbeing_fatigue_level` — no evolving student model; nudges fire only
post-chat/on-init (no background/push, no streak-at-risk/pre-lesson pushes); adaptation is manual
with no auto-proposal; overwork only works if a daily cap is set (default 0 = off); no fatigue
intervention or stress check-in loop.

## Worker 3 — Content pipeline (ingestion / lessons / subjects / extraction)

### Well
- Hand-written PDF parser, Office extractors, Readability-style HTML, ML-Kit + LLM-fallback OCR,
  25 MB / 30 s-chunk frame-aware ASR with cleanup.
- `ContentPipeline.processFullPipeline` staged with SHA-256 dedup, per-stage save, URL-as-content
  guard, `failedChunkCount`; caps (250k chars/source, 3k/chunk, K=8/M=48, backoff retries);
  `BulkIngestionService` persisted jobs + resume + transient-only retry; artefacts start
  `ValidationStatus.pending`; bounded `searchChunks` excerpts.

### Potential issues
- `content_pipeline.dart:500-508` ignores `generateLessonFromSource` result — failure only logged,
  job still `completed` (slides/flashcards are checked — inconsistent).
- `LessonAgentService.generateLesson/generateLessonFromSource → Future<Lesson?>`; `null`
  conflates LLM/parse/save failure — violates `Result` rule.
- `SubjectRepository.addTopicToSubject` returns `success(null)` when missing;
  `LessonRepository.addBlock` discards `save()`; `getBlocksForLesson` returns `success([])` on missing.
- `document_extractor.dart:280 readAsBytesSync()` with no pre-read size check; web `file://` path
  stores path string as text; `WebScraper` no SSRF/redirect/content-type guard; YouTube ID misses
  shorts/embed/live; `_transcribeUrl` sends URL string to LLM as transcript; OCR-error path returns
  file path as `text`.
- `UploadScreen` maps xlsx/pptx/odt/rtf/csv/txt → `externalResource` and picker omits them →
  supported formats unreachable; `cancelJob` cancels *all* jobs; single `delete` failure aborts
  pipeline; `_validateGeneratedQuestions` only checks empty.

### Missing vs vision
No screenshot capture path; no structured bank import (CSV/GIFT/QTI); classification is
normalized-substring single-topic only; `pending` validation has no review-queue UI and
`QuestionValidator` never wired; generated `Lesson` has no `sourceId`; no variant
expansion/difficulty calibration/online enrichment; retrieval is substring-only, no embeddings.

## Worker 4 — Persistence (Hive / repos / migrations / adapters)

### Well
- `hive_initializer.dart:70-144` canonical `Box<T>` registry + type-mismatch `throw` +
  concurrent-open dedup; `validateHiveTypeIds()` fails fast; typeId-30 collision handled.
- `FlutterSecureStorage` key provisioning, refuse-open on loss, `HiveAesCipher`,
  two-phase `sk_staging` copy. `repository.dart` wraps CRUD in `Result`; double-init safe
  (proven by `repository_lifecycle_test`). Test mirror + hand-written fakes. Backup stages to
  temp then `rename`; restore pre-validates.

### Potential issues
- ~14 `dynamic` boxes (`agentMemory, answers, lessonBlocks, planAdherenceMetrics, progress,
  settings, profile, tasks, llmTasks, llmUsageRecords, examResults, studentId,
  dashboardLayoutPrefs, idleTasks, bulkIngestionJobs`) — corruption surfaces only at cast sites.
- `question_model.dart:72-74` says `srDataJson` is "not a Hive field" but `question_adapter.dart`
  persists it as field 20 — codegen re-run would drop it.
- Direct-cast adapters, catch-all `SrDataCodec` → default, skipped undecodable entries — availability
  over schema-rot detection. Unawaited `box.put` in `main.dart`, `settings_screen`, `onboarding_storage`.
- `Repository._requireBox` bypasses type guard; `TopicDependencyRepository late Box` →
  `LateInitializationError`; `linkVariant` and `applyRestore putAll-before-deleteAll` non-atomic;
  session-move silently `skipped++` on collision.

### Missing
`collectAllBoxData`/`clearStudyData` silently skip unopened boxes; backup-box sets omit
`dbVersion/studentId/llmResponseCache` / `settings/profile`; `_openBackupBox` untyped for
tasks/answers/progress/metrics/lessonBlocks; no checksums/versioned record migrations; web
unsupported. Migrations mostly no-ops. No indexes — full-box scans, `getQuestionsWithMarkschemes`
ignores `subjectId`. Tests never prove duplicate-typeId detection, post-key-loss unreadability,
or closed-box backup skip.

## Worker 5 — AI platform (LLM / agent / budgets / memory / tracing)

### Well
- Provider-agnostic `LlmService` (openRouter/ollama/openAI/custom, chat/stream/multimodal,
  Ollama keyless fast-path); no baked keys (`fromEnvironment()` empty, `SecureApiKeyService` +
  redacted `ApiCredential`); `isAllowedEndpoint` https-only enforced in `_baseUrl` + model listing.
- Retry 3× transient-only, stream `hasEmitted` guard, backup usage propagation; `LlmUsageMeter` +
  `TaskManager` with `taskType/sessionId`, `fromFeature()` ordering, prep↔meter aggregates,
  double-count guard, per-call `_recordCompletion`; prep budgets, quiet-hours/load/subject/budget
  gates with `PrepDeferralReason`, portal queue, `PrepTool` estimates; `AgentLoop` progressive
  `TOOL_CALL` buffering, prep deferral, arg-bound `ConfirmationGate`; mentor context injects
  sources/RAG/recaps/readiness/mistakes/device/wellbeing best-effort.

### Potential issues
- `api_config_screen _testConnection:336-353` raw `http.post` with typed key to typed URL —
  bypasses allowlist/meter/tracing (typo/malicious URL gets the live key).
- `SwitchProviderTool` accepts LLM-supplied key/baseUrl/model and persists; only baseUrl
  allowlisted, no key validation, no confirmation gate.
- Non-stream `_trackUsage` records 0 tokens when `usage==null`; stream/Ollama `len~/4` heuristic;
  idle bridge `total~/2` split; generic pricing not per-model; `feature='agent'` → `unknown` bucket;
  embeddings + model-listing single-shot, unmetered/untraced.
- `LongTermMemory.generateAndStoreSummary → ''`, `IngestPdfToKbTool → success('')`,
  `_resolveTitle → ''`, agent JSON-arg failure → `{}`-and-continue, mentor context failure →
  empty context sent. `_baseUrl()` throws `FormatException` from chat path. Fragile
  `TOOL_CALL`/`ARGUMENTS` regex; most tools `as String? ?? ''` coerce model type errors.

### Missing vs vision
`ModelRouter`/task-model config exists but tutor/conversation/mentor consume single
`selectedModel` — no per-task routing by default; tutor lacks weak-topic/readiness injection;
streams not interruptible (no cancel token; global 500 ms throttle + uncleared `_userBuckets`);
pregen tools have no freshness/TTL contract with live readers — likely regenerate.

## Worker 6 — App shell (main / routes / providers / theme / widgets / settings / onboarding)

### Well
Splash-first `runApp` then `_runAppInitialization` (Hive → services → `preloadSettings` →
locale/keys → scheduler/mentor → notifier); global `PlatformDispatcher.onError` +
`AppErrorWidget`; hourly auto-backup + resume check. 25 typed routes + `_errorRoute`;
per-tab `Navigator`s; `NavigationBar`/`NavigationRail` switch; centralized transition timeouts;
Esc-to-close. Full light/dark/high-contrast themes honoring font/clamp/bold/reduce-motion/
touch-targets, clamped text scaling, `Semantics`, `ResponsiveUtils`. AES-GCM PBKDF2-600k `.skbak`
v3 + legacy fallback, traversal guard, atomic staging rename, restore validation,
settings-exclusion, auto-backup opt-in. Exemplary `static final Logger` + `.w()`-for-handled.
Onboarding `PageView` with Semantics/reduce-motion/mounted guards; `ErrorBoundary` null-safe.

### Potential issues
Init hang = dead splash (no timeout/error UI, `_appInitNotifier` unconsumed, fire-and-forget
backup check); `databaseProvider` builds fresh un-`init()`ed service pre-init; two scheduler
instances (one undisposed); direct `Hive.box()` in UI handlers
(`main.dart:74,634,821,829`, `settings_screen:119,780,903,913,754`); pervasive
`AppLocalizations.of(context)!` (`main.dart:716,787,855`, ~25 settings sites) — `:716` crashes
if null where `:670` early-returns; `settingsResult.data!`/`result.data!` asserts brittle;
manual full export can ship keys in plaintext JSON/GZip to temp + `SharePlus`.

### Missing vs vision
Width-only breakpoints (no foldable/height handling, no extended rail at `lg`, fixed 360px
onboarding height can overflow); no user-facing per-subject CSV/PDF progress export from Settings;
strict null-assert lints would flag `appEntry`, duplicate scheduler, `data!`, `child!`.

## Cross-cutting top risks (suggested fix order)

1. Secret exfil via typed-URL test-connection + LLM-supplied provider switch (Worker 5).
2. Plaintext full-DB/manual exports + temp-file lingering (Workers 4/6).
3. Non-atomic cancel-then-rebook / putAll-before-delete / unawaited puts (Workers 2/4).
4. `!`/`parse`/`as` on LLM/Hive/model data across tutor/mentor/question/UI paths (Workers 1/2/5/6).
5. Raw-`Future`/`null`-means-failure lesson/transcription/LTM/onboarding APIs + `rethrow`/`Future.error` (Workers 1/3/5).
6. Silent-success masks: discarded lesson/variant/slide/save results, `success(null/[]/'')`, swallowed scorer/context failures (Workers 1/3/4/5).

## Acceptance criteria

- [ ] New tests for each fixed site; full `flutter test` passes; `flutter analyze` clean
  (excluding the machine-specific `material_ui` infos).
- [ ] Issues split into per-fix files and closed via `issues/claim.py` with evidence.
