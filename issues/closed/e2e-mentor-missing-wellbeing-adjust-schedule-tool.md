# No agent tool for wellbeing-adjust-schedule (bedtime/break reminders) — mentor cannot set wellbeing nudges
Status: claimed by sk-solidifier at 2026-10-17T02:00:19Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

`agent_must_read.md` §Mentor:
> "This mode should help with … wellbeing support related to studying … adjusting study pacing."

Dry-run-test `scenario_overworked_student.md` Step 4 tool audit:
> `wellbeing_adjust_schedule` — NO — "No such tool exists."

## Closeness: MISSING

`ScheduleRestDayTool` is now registered in `llmAgentToolsProvider` (resolving the closed `e2e-mentor-missing-wellbeing-scheduling-tool.md`), and the mentor context builder now injects device status (battery/CPU/offline) via `_buildDeviceStatusLine()` (`mentor_context_builder.dart:216-218`) and late-night warnings (`mentor_context_builder.dart:229-234`). However, **no `wellbeing_adjust_schedule` agent tool exists** — there is no `wellbeing_adjust_schedule_tool.dart` file anywhere in `lib/features/mentor/services/tools/`, and the tool is absent from the 16 entry `registeredToolNames` set in `fakes.dart:128-147`.

The `scenario_validation_test.dart:254-256` explicitly audits for this tool and asserts:
```dart
expect(audit, contains('wellbeing_adjust_schedule -> MISSING'));
expect(audit, contains('1 tool(s) missing'));
```

We are **getting closer** (rest-day scheduling and device-status context were added since the last finding), but the specific wellbeing-adjustment tool — for setting bedtime reminders, break reminders, or pacing adjustments via a conversational tool call — is still entirely absent. The mentor can detect overwork and suggest rest days, but cannot offer concrete wellbeing adjustments (e.g. "I've set a bedtime reminder for 22:00") as an actionable tool call.

## Severity

Minor — the student can still manage wellbeing via Settings UI and rest-day scheduling, but the conversational agent cannot proactively set wellbeing-specific adjustments (bedtime, break reminders), forcing the student to leave the chat for system-level configuration.

## Affected area

- `lib/features/mentor/services/tools/` — no `wellbeing_adjust_schedule_tool.dart` file exists.
- `lib/core/providers/llm_agent_providers.dart:63-134` — 16 tools registered; `wellbeing_adjust_schedule` is not among them.
- `test/integration/agentic_e2e/fakes.dart:128-147` — `registeredToolNames` set has 16 entries; `wellbeing_adjust_schedule` absent.
- `test/integration/agentic_e2e/scenario_validation_test.dart:254-256` — test confirms the tool is MISSING.
- Contrast with `lib/features/mentor/services/tools/schedule_rest_day_tool.dart:14` — `ScheduleRestDayTool` IS registered (`llp_agent_providers.dart:65`).

## Student impact

A student opens mentor chat and says: "I keep studying past midnight. Set a bedtime reminder for 22:00 and force a break at 21:30." The mentor detects the late-night pattern (injected context at `mentor_context_builder.dart:231-234`) but has **no tool to call** to set the reminder — it must instruct the student to navigate to Settings manually, breaking the conversational flow and reducing the chance the student acts on the wellbeing suggestion.

## Steps to reproduce (real student journey)

1. Student studies past 22:00 for multiple consecutive days.
2. Opens mentor chat and says: "I'm exhausted. Set a bedtime reminder for 22:00 and a 5-minute break every hour."
3. The mentor responds conversationally but **cannot invoke any `wellbeing_adjust_schedule` tool** — no such tool is registered in `llmAgentToolsProvider`.
4. The student is told to manually configure reminders in Settings, breaking the agentic flow.

## Expected per vision vs Actual

- **Expected:** A `WellbeingAdjustScheduleTool` (or `wellbeing_adjust_schedule` agent tool) registered in `llmAgentToolsProvider` that lets the mentor set bedtime reminders, break reminders, or pacing adjustments via a tool call, with the change requiring explicit student confirmation (per `agent_must_read.md` §Mentor: "should NOT silently alter schedules").
- **Actual:** No such tool exists. The tool directory has 18 files (including `switch_provider_tool.dart` which is also unregistered), but none for wellbeing adjustment. The mentor context builder can detect late-night sessions and inject device status, but has no actionable tool to set wellbeing reminders.

## Code analysis

- `lib/core/providers/llm_agent_providers.dart:63-134` — tool registry; 16 tools registered (`llmAgentToolsProvider`). `wellbeing_adjust_schedule` absent.
- `test/integration/agentic_e2e/fakes.dart:128-147` — `registeredToolNames` set: `schedule_lesson`, `schedule_rest_day`, `create_plan`, `modify_plan`, `search_questions`, `get_student_stats`, `get_weak_topics`, `get_adherence_trends`, `get_lesson_history`, `create_practice_session`, `get_syllabus_structure`, `generate_lesson_blocks`, `ingest_pdf_to_kb`, `enqueue_question_variants`, `pre_generate_lesson`, `refresh_mastery`. No wellbeing-adjust tool.
- `test/integration/agentic_e2e/scenario_validation_test.dart:240-256` — validates `schedule_rest_day -> HAD` but `wellbeing_adjust_schedule -> MISSING`.
- `test/integration/agentic_e2e/prompt_regression_test.dart:339-357` — independently verifies `switch_provider -> MISSING` in the same audit pattern.
- `lib/features/mentor/services/mentor_context_builder.dart:216-234` — device status and late-night warnings ARE injected; streak-at-risk is NOT (see `scenario-wellbeing-context-not-injected.md`).
- `lib/features/mentor/services/mentor_wellbeing_service.dart` — generates nudges but has no tool interface; `wellbeing_adjust_schedule` is not referenced anywhere in `lib/`.

## Solidification criteria

A student says "I keep studying past midnight — remind me to stop at 22:00," and the mentor calls `wellbeing_adjust_schedule` with `reminderType: 'bedtime'`, `time: '22:00'`, and confirms: "I've set a bedtime reminder for 22:00. You'll get a gentle nudge when it's time to wrap up." The tool persists the reminder to the student's wellbeing schedule and requires explicit confirmation for any timing adjustments. The `registeredToolNames` set in `fakes.dart` includes `wellbeing_adjust_schedule`, and `scenario_validation_test.dart` no longer reports it as MISSING.
