# StudyKing Conventions

## Model decisions (binding, #3589)

- Invoke a model for grading, intent, classification, interpretation and other semantic decisions. Use Jev for supported decisions with LLM fallback, or call the configured LLM directly. Use Whisper/ASR for speech and a capable multimodal or live model for visual and audiovisual understanding. Send the actual content through the configured provider.
- Never infer a verdict locally, even as a shortcut or fallback. This includes exact answer matches, keyword lists, regex intent rules, word overlap, similarity thresholds, transcript matching, filenames and payload presence. A transcript alone cannot establish what appeared on screen.
- Local code may validate structure, permissions, model response schemas and confidence, route requests and compute metrics from confirmed outcomes. When a model fails or is uncertain, preserve an unknown outcome and offer retry or review. Never write a guessed grade to mastery.
- Test model invocation with injected clients, including exact matches, contradictory evidence, missing configuration, and unavailable or uncertain results.

## Test File Placement

Every source file in `lib/features/*/` must have a corresponding test file following this convention:

| Source Location | Test Location |
|---|---|---|
| `lib/features/*/services/*.dart` | `test/features/*/services/*_test.dart` |
| `lib/features/*/data/repositories/*.dart` | `test/features/*/data/repositories/*_test.dart` |
| `lib/features/*/data/adapters/*.dart` | `test/features/*/data/adapters/*_test.dart` |
| `lib/features/*/providers/*.dart` | `test/features/*/providers/*_test.dart` |
| `lib/features/*/presentation/*.dart` | `test/features/*/presentation/*_test.dart` |
| `lib/features/*/presentation/widgets/*.dart` | `test/features/*/presentation/widgets/*_test.dart` |
| `lib/features/*/data/models/*.dart` | `test/features/*/data/models/*_test.dart` |
| `lib/core/services/*.dart` | `test/core/services/*_test.dart` |
| `lib/core/providers/*.dart` | `test/core/providers/*_test.dart` |
| `lib/core/utils/*.dart` | `test/core/utils/*_test.dart` |
| `lib/core/data/**/*.dart` | `test/core/data/**/*_test.dart` |

## Provider Test Coverage Bar

Every provider test file must include at least one **behavioral assertion** beyond construction checks (`isA<...>()` or `isNotNull`). Acceptable behavioral assertions include:
- Verifying dependency wiring via overrides (e.g., a fake repo injected through a provider is used by a downstream service).
- Testing fallback logic (e.g., when a config value is empty, the provider falls back to a default).
- Verifying singleton behavior (same instance across reads).
- Testing that error states are handled gracefully.

## Unit vs Widget Tests

- **Unit tests** (pure logic, no UI): test services, providers, models, and repositories.
- **Widget tests** (UI rendering): test screens and widgets.
- Keep unit tests and widget tests in **separate files** — never mix them in the same file.

## Test Patterns

- Use hand-written fake classes (not `mockito`/`mocktail`) for dependency stubbing.
- Use `ProviderScope` with `overrides` for Riverpod provider stubbing in widget tests.
- Prefer `fixedStudentId` over `StudentIdService` singleton in widget tests to avoid Hive I/O dependencies.
- Use `pumpAndSettle` for widget tests that involve async operations.
- Use `NavigatorObserver` for verifying navigation behavior.

## MentorService Dependencies

When writing tests for `MentorService` or `MentorScreen`, provide these fakes:

| Parameter | Provider | Fake class |
|---|---|---|
| `plannerService` | `plannerServiceProvider` | `FakePlannerService` (override `loadExistingPlan`, `loadRoadmaps`, `loadPendingActions`, `getScheduledLessons`, `checkAdherence`, `hasSchedulingConflict`, `scheduleLesson`) |
| `nudgeRepo` | `mentorEngagementNudgeRepoProvider` | Fake `EngagementNudgeRepository` (override `init`, `create`, `getRecentByStudent`, `getTodayCount`) |
| `sessionRepository` | `mentorSessionRepositoryProvider` | Fake `SessionRepository` (override `getAll`, `getByDate`, `getTodayDurationMs`) |
| `masteryService` | `masteryGraphServiceProvider` | `FakeMasteryGraphService` (override `getWeakTopics`, `getAtRiskQuestions`) |
| `progressTracker` | `mentorProgressTrackerProvider` | `FakeProgressTracker` (override `getOverallStats`, `getRecommendations`, `getBadges`) |

`MentorService.checkWellbeingAndGenerateNudges()` can be called independently for proactive engagement.

## Error Handling Conventions

- **Public repository and service method return types must be `Result<T>`**.
- `throw` is only allowed in private helper methods or config validation at startup.
- Use `SpacedRepetitionErrorCode` enum (from `lib/core/errors/spaced_repetition_error_codes.dart`) for spaced repetition error codes instead of string literals.
- Empty `catch (_) {}` blocks are forbidden. Every catch must log the error with a descriptive message.

## Logger Conventions

- All Logger instances must be `static final` at class level.
- Exception: a module-level `final _logger = const Logger('Name');` is allowed only when the logger is used from top-level functions/providers (or shared by several top-level entry points) and no single class owns it. This inventory is pinned by `test/architecture/logger_convention_guard_test.dart`; adding a module-level Logger requires an allowlist entry there with its reason.
- Inline `const Logger('Name').e(...)` is forbidden.
- `.e()` should only be used for unexpected exceptions that require immediate investigation.
- `.w()` should be used for caught exceptions in expected error paths (e.g., box not open, item not found).

## Barrel File Convention

- Do not create barrel files unless they are imported by production code.

## String Normalization Convention

- Use the `.normalized` extension (from `lib/core/utils/string_extensions.dart`) instead of `.trim().toLowerCase()` or `.toLowerCase().trim()`.

## i18n / Number Formatting Conventions

- **Never use `toStringAsFixed()` for user-facing numeric displays.** It always produces a period decimal separator (e.g. `"85.5%"`), which is incorrect for comma-decimal locales (Spanish `es`, French, German, etc.).
- Instead, use the locale-aware helpers in `lib/core/utils/number_format_utils.dart`:
  - `formatDecimal(value, localeName, ...)` — plain decimals
  - `formatPercent(value, localeName, ...)` — percentages (takes 0–100 range)
  - `formatCompactNumber(value, localeName)` — compact token counts (1.5K, 2.3M)
  - `formatHours(totalSeconds, localeName)` — hours from seconds
  - `formatCurrency(value, localeName, ...)` — dollar amounts
- All helpers accept `localeName` (from `AppLocalizations.of(context)!.localeName`) so they render correctly for every locale.
- **CSV exports** should remain in invariant `en` format (CSV is data, not display).
- **PDF exports** should use the user's locale (they are user-facing documents).
- **LLM-facing** strings (prompts, tutor notes) can stay in `en` invariant format.

## l10n Null-Coalesce Fallback Pattern

Widgets and utilities that run before `AppLocalizations` is guaranteed to be available should use the `l10n?.key ?? 'English fallback'` pattern. This ensures graceful degradation during startup screens or error states. Core files using this pattern:
- `lib/core/widgets/dialog_utils.dart` (confirm/cancel labels)
- `lib/core/utils/error_boundary.dart` (error messages, retry label)
- `lib/core/widgets/shimmer_widget.dart` (loading semantics label)
- `lib/core/utils/time_utils.dart` (unknown/today/yesterday labels)

When extending these, keep the fallback pattern to avoid crashes during early startup.

## i18n Locale Switching Gotcha

When the user changes their language in the Profile screen (`ref.read(localeProvider.notifier).state = Locale(value)`), any screen that caches `l10n = AppLocalizations.of(context)!` in a local variable (not inside `build`) will display stale strings until the screen is re-entered. To avoid stale text:

- Always read `l10n` inside the `build` method or use `Consumer`/`ConsumerWidget` that re-reads on every build.
- If stale text is observed after a locale switch, refactor to ensure `context` is fresh (e.g., via `Navigator.pushAndRemoveUntil` or by using `ref.watch(localeProvider)` at the widget root).

## Issues on GitHub (Builders MUST do this)

GitHub Issues is the single source of truth for StudyKing issues:
`TomiWebPro/StudyKing` — https://github.com/TomiWebPro/StudyKing/issues
(use `gh` with `--repo TomiWebPro/StudyKing`). Local `issues/open/*.md`
files are retired (migrated to GitHub on 2026-12-14, issues #205–304,
label `migrated-local`); `issues/closed/` remains on disk only as a
pre-migration archive — never create, claim, or close issues as local
files, and never use `issues/claim.py` again (see `issues/README.md`).

One agent owns ONE issue per run — open → claimed → done:

- BEFORE editing any code, claim exactly one open GitHub issue. First check
  it is unclaimed (`gh issue view <n> --json state,assignees,labels` — no
  assignee and no `claimed` label), then claim it:
  `gh issue edit <n> --add-assignee @me --add-label claimed`
  plus a comment `Claimed by <owner>`. If it already has an assignee or the
  `claimed` label, pick a different issue — never work an issue you have
  not claimed.
- If you stop without fixing, release it:
  `gh issue edit <n> --remove-assignee @me --remove-label claimed`
  plus a release comment.
- Finders file NEW issues only on GitHub, and only after searching first
  (`gh issue list --search "<keywords>" --state all`) so open and closed
  issues are never re-filed:
  `gh issue create --title "<title>" --body-file <file>`

## Closing GitHub Issues (Builders MUST do this)

When you (a builder) finish fixing an issue AND have verified the reported bug no longer happens:

1. Confirm the fix is real: the new/changed tests pass and the issue is actually resolved (do NOT treat "code changed" as "done").
2. Close it on GitHub with evidence (release the claim first, then close):
   `gh issue edit <n> --remove-assignee @me --remove-label claimed`
   `gh issue close <n> --comment "<what was fixed, tests run, results>"`
3. An issue left open on GitHub is considered NOT DONE. Never leave a verified fix sitting open. If no real change was made, leave it open and report that.
