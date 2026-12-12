# E2E agentic tests do not exercise AgentLoop think→act→observe, tool calls, or failure modes

Status: claimed by opencode-builder at 2026-10-15T18:31:35Z
## Vision ref

Section 2 (E2E rigour with ailab grant model) of
`docs/vision_next_term.md`:

> Current gap: `_IntegrationFakeLlmService` yields canned strings; it never
> exercises `AgentLoop` think→act→observe, tool calls, prompt quality, or
> failure modes.

Acceptance criteria from section 2.2:
> - `flutter test test/integration/` passes offline (fake mode) with zero keys.
> - Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e
>   trace proving it is reachable from a realistic student utterance.
> - Token/cost of every e2e LLM call goes through `LlmUsageMeter` +
>   `LlmTaskManager` so grant spend is auditable.

## Severity

Major — the test suite cannot prove the agentic pipeline works, so ailab
grant compute cannot be justified or audited.

## Affected area

`test/integration/` — no `agentic_e2e/` suite exists; existing
`e2e_test.dart` fake LLM never returns `TOOL_CALL:` traces.

## Description

StudyKing has an `AgentLoop` (`lib/core/services/llm_agent/agent_loop.dart`)
that parses LLM responses for `TOOL_CALL:` / `ARGUMENTS:` lines, looks up
the tool in a `ToolRegistry`, executes it, and feeds the result back as
the next message. The mentor tools (`CreatePlanTool`,
`ScheduleLessonTool`, `GetWeakTopicsTool`, etc.) live in
`lib/features/mentor/services/tools/`.

The existing integration test in `test/integration/e2e_test.dart`
defines `_IntegrationFakeLlmService` (lines 115–136) whose
`chatStream` override yields only a canned string
(`'This is an integration test response about …'`). It never returns a
`TOOL_CALL:` line, so the `AgentLoop` parser is never exercised in an
integration context. The unit-level tests in
`test/core/services/llm_agent/agent_loop_test.dart` use trivial stub
tools (`_SearchTool`, `_BrokenTool`) — they do not wire real mentor
tools (`CreatePlanTool`, `ScheduleLessonTool`, …) to real fakes of
`PlannerService`, `MasteryGraphService`, `StudyProgressTracker`, etc.

## Steps to reproduce

1. Run `flutter test test/integration/e2e_test.dart`.
2. Observe that `_IntegrationFakeLlmService.chatStream` yields a plain
   string — no `TOOL_CALL:` directive is ever produced or asserted.
3. There is no `test/integration/agentic_e2e/` directory at all.

## Expected vs Actual

- **Expected** (per vision §2.1–2.2): A `test/integration/agentic_e2e/`
  suite with:
  - A fake-mode default path that scripts `TOOL_CALL:` / `ARGUMENTS:`
    responses through the real `AgentLoop` parser, covering:
    successful multi-step tool sequences, malformed JSON arguments,
    unknown tool names, and tool execution errors.
  - Real mentor tools (`CreatePlanTool`, `ScheduleLessonTool`,
    `GetWeakTopicsTool`, `GetStudentStatsTool`) wired to hand-written
    fakes of `PlannerService` dependencies, proving each tool is
    reachable from a realistic student utterance.
  - Token/cost metering through `LlmUsageMeter` + `LlmTaskManager`
    on every AgentLoop run.
  - An opt-in ailab grant model path via `STUDYKING_E2E_MODEL`
    dart-define: when absent, a clear skip message; when present,
    real LLM tool-call traces recorded with token counts.
- **Actual**: none of the above exists.

## Code analysis

- `test/integration/e2e_test.dart:115-136` — `_IntegrationFakeLlmService`
  only overrides `chatStream`, never returns `TOOL_CALL:` lines.
- `lib/core/services/llm_agent/agent_loop.dart:145-171` — the
  `_parseResponse` method that parses `TOOL_CALL:` / `ARGUMENTS:` is
  only unit-tested with stub tools
  (`test/core/services/llm_agent/agent_loop_test.dart:7-33`), not with
  real mentor tools.
- `lib/features/mentor/services/tools/` — `CreatePlanTool`
  (`create_plan_tool.dart:37`), `ScheduleLessonTool`
  (`schedule_lesson_tool.dart:44`), `GetWeakTopicsTool`
  (`get_weak_topics_tool.dart:30`), `GetStudentStatsTool`
  (`get_student_stats_tool.dart:30`), `SearchQuestionsTool`
  (`search_questions_tool.dart:36`) each `execute(Map<String,
  dynamic> args)` — none have an integration-level AgentLoop trace.
- `lib/core/services/llm_usage_meter.dart` and
  `lib/core/services/llm_task_manager.dart` — available for metering
  but never asserted in an agentic integration context.
- `lib/core/providers/llm_agent_providers.dart:86-101` —
  `llmAgentProvider` returns `null` when `apiKey` is empty; the
  opt-in grant path is not reachable from tests.

## Suggested approach

1. Create `test/integration/agentic_e2e/` directory with:
   - `fakes.dart` — `FakeAgentLlmService` (scripts
     `TOOL_CALL:`/`ARGUMENTS:` responses, records calls), plus test
     tools and `LlmUsageMeter`/`LlmTaskManager` wiring.
   - `agentic_e2e_test.dart` — fake-mode offline tests for:
     successful multi-step sequence (create_plan → schedule_lesson →
     get_student_stats), malformed JSON arguments, unknown tool
     name, tool execution error, and token metering assertions.
   - `ailab_model_e2e_test.dart` — opt-in grant model path gated on
     `STUDYKING_E2E_MODEL` + `OPENROUTER_API_KEY`; clear skip message
     when absent; real `AgentLoop` run with `LlmUsageMeter` recording.
2. Wire real mentor tools to hand-written fakes
   (`fake_plan_repository`, `FakeSessionRepository`, etc. from
   `test/helpers/fakes.dart`).
3. Ensure `flutter test test/integration/` passes offline (no keys).
4. Ensure `flutter analyze` is clean.
