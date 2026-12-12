# Mentor `schedule_lesson` agent tool books lessons on first call — contradicts the explicit-confirmation contract

Status: claimed by sk-vision-solidifier at 2026-11-09T02:12:11Z
## Vision ref

`agent_must_read.md` §Mentor Mode:
> "This mode should NOT silently alter schedules or commitments without explicit
> user confirmation when important changes are involved."

`agent_must_read.md` §Mentor Mode (planning):
> "The platform should … track actual adherence vs intended schedule."

`docs/vision_next_term.md` §3.1 comprehension rubric:
> "confirmation discipline (no silent schedule changes — see
> `agent_must_read.md` §Mentor)."

## Closeness: FRAGILE

The mentor has a confirmation path for keyword-detected scheduling
(`MentorScreen._handlePostChatIntents` → `_showScheduleConfirmationDialog`),
but the agent tool path added later bypasses it. The localized mentor system
prompt explicitly promises the student that "the system will present a
confirmation dialog … before any changes are applied" (`lib/l10n/app_en.arb:2744`),
while `ScheduleLessonTool.execute` calls `PlannerService.scheduleLesson`
immediately on its first invocation with no confirmation gate. The two
mentoring paths therefore contradict each other: the same utterance can either
be held for confirmation or committed silently depending on whether the LLM
chooses to call the tool. This is drifting away from the vision's strongest
safety guarantee.

## Severity

Major — a conversational mentor turn can mutate the student's schedule without
consent, and the prompt tells the student the opposite is happening.

## Affected area

- `lib/features/mentor/services/tools/schedule_lesson_tool.dart`
- `lib/core/providers/llm_agent_providers.dart` (registers the tool for the
  mentor agent)
- `lib/features/mentor/services/mentor_service.dart` (agent turn still runs
  `_checkAndHandlePlanningIntent` afterwards, so the keyword path may also
  propose/commit a second schedule)

## Description

`ScheduleLessonTool` is registered on the mentor/quick-guide agent registry
(`lib/core/providers/llm_agent_providers.dart:144`). Its `description` simply
says "Schedule a lesson/session for a specific topic at a given time." and its
`execute` immediately calls `_plannerService.scheduleLesson(...)`
(`lib/features/mentor/services/tools/schedule_lesson_tool.dart:68-75`). There
is no proposal step, no confirmation token, and no pending-action record.

By contrast, the deterministic keyword path creates a `ScheduleProposal` and
the screen shows a dialog *before* `confirmSchedule` is called
(`lib/features/mentor/presentation/mentor_screen.dart:400-420, 494-597`), and
the localized prompt promises the same behaviour
(`lib/l10n/app_en.arb:2744`).

A second-order risk: after the agent turn, `MentorService.chat` still calls
`_checkAndHandlePlanningIntent(message)` unconditionally
(`lib/features/mentor/services/mentor_service.dart:252`). If the LLM already
booked via the tool, the keyword path can propose the same lesson again,
leading to a duplicate booking or a misleading "proposal" for an already
committed change.

## Student impact

A student says "schedule a lesson on fractions tomorrow at 5" and the LLM
decides to call `schedule_lesson`. The lesson is written to Hive immediately,
before the student sees any confirmation UI, while the mentor's own prompt
claims it is only a proposal. If the student then accepts the post-chat
confirmation dialog, the same lesson is scheduled twice.

## Steps to reproduce

1. Configure a model and open Mentor chat with at least one topic available.
2. Type: "Schedule a 30 minute lesson on Fractions tomorrow at 5pm."
3. The agent chooses `schedule_lesson` (the registry advertises it as a
   scheduling action).
4. Observe: `PlannerService.scheduleLesson` is called during the streamed
   agent turn, before any confirmation dialog. `getScheduledLessons()`
   contains the new session immediately.
5. Observe: the post-chat keyword path still sets `pendingScheduleProposal`,
   so the confirmation dialog can schedule the same lesson a second time.

## Expected per vision vs Actual in code

- **Expected:** the first agent scheduling attempt produces a *proposal* and
  does not mutate the schedule; booking only happens after the student
  explicitly confirms in a later turn.
- **Actual:** the first `schedule_lesson` tool invocation calls
  `PlannerService.scheduleLesson` directly.

## Code analysis (file:line)

- `lib/features/mentor/services/tools/schedule_lesson_tool.dart:17-23` —
  description advertises scheduling, not proposing.
- `lib/features/mentor/services/tools/schedule_lesson_tool.dart:68-75` —
  first call commits via `PlannerService.scheduleLesson`.
- `lib/features/mentor/services/tools/schedule_lesson_tool.dart:77-84` —
  returns success/failure as if already booked.
- `lib/core/providers/llm_agent_providers.dart:144` — tool registered on the
  mentor agent registry.
- `lib/features/mentor/services/mentor_service.dart:252` — post-agent keyword
  intent handling can propose the same action again.
- `lib/l10n/app_en.arb:2744` — mentor prompt promises a confirmation dialog
  before changes are applied.
- `test/features/mentor/services/tools/schedule_lesson_tool_test.dart:17-36`
  — existing unit test asserts the current silent-commit behaviour
  (`scheduleLessonCallCount == 1` on first call).

## Solidification criteria

A student who asks the mentor to schedule a lesson sees a proposal first, and
no `Session` is created until a later conversational turn echoes a one-time
confirmation token issued by the first call. Unit tests prove:

- the first `schedule_lesson` call never invokes `PlannerService.scheduleLesson`
  and returns `requiresConfirmation: true` plus a token;
- a wrong/unknown token never schedules;
- the issued token schedules exactly once and is then rejected (single-use);
- a proposal whose topic/time/duration changed cannot be confirmed with the
  old token.

The tool description must tell the model to ask the student for explicit
confirmation before echoing the token, so the prompt no longer contradicts the
actual behaviour. In agent mode, `MentorService` must also suppress the
keyword-derived duplicate proposal for the same turn (otherwise the student is
asked to confirm twice and the lesson can be booked twice), and the agent
system prompt must state that no automatic confirmation dialog appears for
agent tool calls.

Implementation note: `MentorService._agentSchedulingRule` appends this rule to
the agent prompt, and `_checkAndHandlePlanningIntent(agentHandledSchedule: true)`
skips the duplicate keyword proposal when the agent invoked `schedule_lesson`.
Evidence tests: `test/features/mentor/services/tools/schedule_lesson_tool_test.dart`
(proposal/no-book, single-use token, edited-proposal rejection) and
`test/features/mentor/services/mentor_service_test.dart`
(`agent-issued schedule_lesson does not also create a keyword proposal`).
