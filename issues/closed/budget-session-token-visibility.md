# SessionHistoryScreen does not display per-session token usage — students cannot see token spend per lesson

Status: claimed by sk-solidifier at 2026-10-20T15:12:34Z (took over from sk-builder, stale)
## Vision ref

`docs/vision_next_term.md` §0 (Token principle):
> "Token principle: preparation of courses must take the majority of tokens, not live chat.
> Students must be able to see and steer where tokens go."

`docs/vision_next_term.md` §4.2 (Student-adjustable expenditure):
> "Live counters: tokens + est. cost per category."

`agent_must_read.md` §102:
> "It should track LLM token usage for different tasks and have a task manager-like portal to view actively running inferencing task and for what purpose."

`agent_must_read.md` §89–96 (tracking):
> "The platform should track: study hours by subject, syllabus progress, performance history, lesson completion, practice behavior, weak/strong topic areas, adherence to planned study schedules."

## Closeness: DRIFTING

Per-session token data is now **accurate** — the `onTokenUsage` callback in `ConversationManager` (`conversation_manager.dart:155-164`) records actual API-returned input/output token counts, replacing the previous `chars/4` heuristic (`teaching-session-tokens-estimated-not-actual.md`, now closed). `TutorService.endLesson()` (`tutor_service.dart:452-460`) saves this accurate count into `Session.tutorMetadata.totalTokensUsed`, and the `SessionAdapter` (`session_adapter.dart:43,72,84`) persists it to the `sessions` Hive box. The `LlmTaskManagerScreen` independently shows aggregate token bars and a prep-vs-live allocation ratio.

However, the **student-facing session history UI** never reads or displays `tutorMetadata.totalTokensUsed`. The `SessionHistoryScreen` (`session_history_screen.dart`) builds `ListTile`s showing only session number, date, questions answered, correct answers, and duration — it iterates `tutorMetadata` nowheres in its `build` or `_buildSessionsList` methods. There is no token column, no token subtitle, no per-session token drill-down. A student reviewing their completed lessons has no way to see which tutorial consumed 3.2K tokens vs. 150 tokens. This blocks the §0 thesis ("students must be able to see where tokens go") at the per-session level, even though the data exists and is accurate.

This is distinct from the open `budget-usage-record-lacks-session-id.md`, which concerns `LlmUsageRecord.sessionId` not being threaded through `LlmChatService._recordCompletion` for task-manager-level attribution. That issue is about joining usage *records* to sessions for the task portal; this issue is about the `SessionHistoryScreen` UI simply not rendering the `totalTokensUsed` field that `TutorMetadata` already stores and persists.

## Severity

Medium — the data is collected and stored accurately, but never surfaced to the student in the session history view. A student cannot answer "how expensive was that Chemistry lesson?" without navigating to the separate LLM Task Manager. This undermines the §0 transparency promise at the most natural point of inquiry: reviewing past lessons.

## Affected area

- `lib/features/sessions/presentation/session_history_screen.dart:341-466` — `build()` method; renders summary stats (session count, total time, average time) and a session list, but no token usage.
- `lib/features/sessions/presentation/session_history_screen.dart:570-692` — `_buildSessionsList()` `ListTile` builder; the `trailing` slot shows duration + delete button, the `subtitle` shows date + questions + correct-answers — no `totalTokensUsed`.
- `lib/core/data/models/session_model.dart:11` — `final int totalTokensUsed;` field exists in `TutorMetadata`.
- `lib/core/data/models/session_model.dart:55` — `totalTokensUsed` is set from `session.totalTokensUsed` in the `TutorMetadata` factory.
- `lib/features/teaching/services/tutor_service.dart:452-460` — `endLesson()` saves `totalTokensUsed: session.totalTokensUsed` into `TutorMetadata`.
- `lib/core/services/conversation_manager.dart:119,155-164` — `totalTokensUsed` is accumulated from actual API counts via `onTokenUsage` callback (no longer `chars/4`).
- `lib/features/sessions/data/adapters/session_adapter.dart:43,72,84` — `tutorMetadata` (including `totalTokensUsed`) is serialized to the `sessions` Hive box.

## Description

The `SessionHistoryScreen` loads `Session` objects from `SessionRepository` (line 64: `final sessionsResult = await _sessionRepository.getAll()`) and displays them in a `ListView.separated` (line 572). Each `ListTile` shows:

- **title:** session number + session-type icon
- **subtitle:** date + questions count + correct answers
- **trailing:** session duration + delete icon

The `session.tutorMetadata` object — which contains `totalTokensUsed` (now accurate via `onTokenUsage`), `totalMessages`, `confidenceRating`, `tutorNotes`, `topicsCovered` — is never inspected or rendered. The screen does not even check whether `tutorMetadata != null` before building each tile.

The `LlmTaskManagerScreen` (`llm_task_manager_screen.dart`) does surface aggregate token data (total tokens, total cost, prep-vs-live ratio via `_buildTokenAllocation`), but it requires the student to navigate to Settings → LLM Task Manager and does not connect aggregates back to specific lessons. The `LlmTaskManagerScreen` has a session filter dropdown (`_SessionFilterDropdown`, line 128) that filters `LlmTask` records by `sessionId`, but this is on a different screen and only shows task-level records, not the `TutorMetadata.totalTokensUsed` stored on the `Session` itself.

## Student impact

A student completes a 45-minute tutoring lesson on "Stoichiometry" and later reviews their session history to understand where their API budget went. They open Session History, scroll through past lessons, and see session number, date, questions asked, and duration — but **no token count anywhere**. They cannot tell whether the Stoichiometry lesson consumed 3,200 tokens (heavy diagram analysis) or 150 tokens (light text chat). To find out, they must navigate to Settings → LLM Task Manager, filter by task type, and mentally correlate tasks to sessions — if the task IDs even carry a `sessionId` (see companion open issue `budget-usage-record-lacks-session-id.md`). This makes it impossible for the student to verify the §0 thesis ("students must be able to see where tokens go") at the per-lesson level.

## Steps to reproduce (real student journey)

1. Student completes a tutoring lesson on "Newton's Laws" with 8 LLM turns (lesson plan generation, diagram analysis, explanation, exercises). The `ConversationManager` accumulates `totalTokensUsed` via the `onTokenUsage` callback (`conversation_manager.dart:162-164`), now recording actual API token counts.
2. Student ends the lesson. `TutorService.endLesson()` (`tutor_service.dart:367,452-460`) saves the session as a `Session` with `tutorMetadata.totalTokensUsed = <accurate count>` and persists it via `SessionAdapter` to the `sessions` Hive box.
3. Student navigates to Session History (the clock icon on the dashboard or the Sessions tab).
4. Observe: each session row shows session number, date, questions, correct answers, and duration. There is **no token usage displayed** — neither as a subtitle line, a trailing stat, nor a summary section. The `tutorMetadata` object's `totalTokensUsed` field (e.g. 3247) is never read for UI rendering.
5. Compare: opening Settings → LLM Task Manager shows aggregate token bars, but no per-session drill-down within the session history UI.

## Expected per vision vs Actual in code

- **Expected (vision §0):** The student reviewing their session history sees per-session token usage on each lesson row — e.g. "3.2K tokens" displayed alongside the duration. The §4.2 "live counters" vision extends to per-session granularity so the student can see which lessons consumed the most tokens and verify that prep-dominated spend aligns with off-period work.
- **Actual:** `SessionHistoryScreen._buildSessionsList` (`session_history_screen.dart:596-692`) builds `ListTile`s from `Session` objects, but the `ListTile`'s `subtitle` and `trailing` slots only reference `session.startTime`, `session.questionsAnswered`, `session.correctAnswers`, and `session.actualDuration` — never `session.tutorMetadata?.totalTokensUsed`.

## Code analysis (file:line)

- `lib/features/sessions/presentation/session_history_screen.dart:634-653` — the `subtitle` `Column` builds: `Text(date + questions)` (line 638-642) and `Text(correctAnswers)` (line 643-652). No reference to `tutorMetadata`.
- `lib/features/sessions/presentation/session_history_screen.dart:655-683` — the `trailing` `Row` builds either a stale-session dismiss button (line 659-663) or duration + delete icon (lines 665-681). No token display.
- `lib/features/sessions/presentation/session_history_screen.dart:346-349` — `totalMs` aggregate (total study time) is computed, but no `totalTokens` aggregate.
- `lib/features/sessions/presentation/session_history_screen.dart:442-451` — three `_buildSummaryStat` calls (sessions count, total time, average duration). No token summary stat.
- `lib/core/data/models/session_model.dart:11,20,30,42,52,64,79,89` — `TutorMetadata.totalTokensUsed` field exists, is serialized, and is correctly populated.
- `lib/features/teaching/services/tutor_service.dart:459` — `totalTokensUsed: session.totalTokensUsed` saved into `TutorMetadata` on lesson end.
- `lib/core/services/conversation_manager.dart:155-164` — `onTokenUsage` callback records actual API token counts (not `chars/4`); `totalTokensUsed` is now accurate.
- `lib/features/sessions/data/adapters/session_adapter.dart:43,72,84` — `tutorMetadata.totalTokensUsed` is persisted in the `sessions` Hive box.

## Solidification criteria

A student reviews their session history and sees, on each tutoring lesson row, the token usage for that specific session — e.g. "3.2K tokens" shown alongside the duration in the trailing slot, or as a subtitle line below the questions/correct counts. The summary stat row at the top includes a "Total tokens" aggregate across displayed sessions. Tapping a session shows a detail view with per-session token breakdown (input vs output, model used, cost estimate).

Concretely:
1. In `SessionHistoryScreen._buildSessionsList`, add `session.tutorMetadata?.totalTokensUsed` to each `ListTile` — either as a trailing stat (using `formatCompactNumber` for readability) alongside duration when `tutorMetadata != null`, or as a subtitle line.
2. Add a "Total tokens" `_buildSummaryStat` to the summary row (`session_history_screen.dart:442-451`), summing `tutorMetadata?.totalTokensUsed` across `_filteredSessions`.
3. When `tutorMetadata` is null (practice/focus sessions), render nothing (graceful degradation).
4. A widget test on `SessionHistoryScreen` with a `FakeSessionRepository` seeded with a session whose `tutorMetadata.totalTokensUsed = 3247` asserts that the text "3.2K" (or the locale-formatted compact form) appears in the rendered session row and the summary stat shows the aggregate.
5. The `formatPercent` / `formatCompactNumber` helpers from `lib/core/utils/number_format_utils.dart` are used (never `toStringAsFixed`), respecting the locale.
