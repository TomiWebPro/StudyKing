# Missing e2e traces for 7 of 11 agent tools — coverage gap blocks agentic verification

Status: claimed by e2e-builder at 2026-10-16T01:51:42Z
## Vision ref

`docs/vision_next_term.md` §2.2 (Acceptance criteria):
> "Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e trace proving it is reachable from a realistic student utterance."

`docs/vision_next_term.md` §2.1:
> "Scenario-driven: plan → schedule → teach → practice → nudge, end to end."

## Closeness: DRIFTING

The fake-mode e2e suite (`test/integration/agentic_e2e/agentic_e2e_test.dart`)
traces exactly **4 of 11** registered mentor tools through the real `AgentLoop`
parser — `CreatePlanTool`, `ScheduleLessonTool`, `GetStudentStatsTool`,
`GetWeakTopicsTool`. The remaining **7 tools** (`SearchQuestionsTool`,
`GenerateLessonBlocksTool`, `ModifyPlanTool`, `GetAdherenceTrendsTool`,
`GetLessonHistoryTool`, `CreatePracticeSessionTool`, `GetSyllabusStructureTool`)
have **no e2e trace** proving they are reachable from a realistic student
utterance. The suite uses `RecordingTool` (a generic stub) for parser-level tests,
but never invokes the real tools in those 7 cases.

We are getting closer (the 4 traced tools + parser error handling are solid),
but the gap means half the agent's tool surface is unverified end-to-end, so a
student utterance like "Create a practice session on my weak topics" or "Show
me my lesson history" is never proven to reach its tool through `AgentLoop`.

## Severity

Major — half the agent's tool surface is unverified; a regression in any of the
7 tools would not be caught by the e2e suite.

## Affected area

`test/integration/agentic_e2e/agentic_e2e_test.dart` — imports only
`CreatePlanTool`, `GetStudentStatsTool`, `GetWeakTopicsTool`,
`ScheduleLessonTool` (lines 34–37). The other 7 tools from
`llmAgentToolsProvider` (`lib/core/providers/llm_agent_providers.dart:45-83`)
are absent.

## Student impact

A student says "Search my question bank for acids" or "Modify my plan to 60
days" or "Show my lesson history." The agent *might* call the right tool, but
there is **no e2e test** proving the `AgentLoop` parser correctly routes the
`TOOL_CALL:` to that tool and feeds the result back. A wiring regression (e.g.
a tool name mismatch, a missing argument) would silently fail at the student's
request.

## Steps to reproduce

1. Open any dry-run scenario (e.g. `dry-run-test/scenario_longterm_user_accelerates.md`
   Step 2: "switch subject").
2. The tool/context audit lists `modify_plan` / `get_syllabus_structure` as needed.
3. Trace through `test/integration/agentic_e2e/agentic_e2e_test.dart`:
   no test invokes `ModifyPlanTool` or `GetSyllabusStructureTool` through `AgentLoop`.
4. Verify: `grep -c "Tool" agentic_e2e_test.dart` shows only 4 real tools imported.

## Expected per vision vs Actual

- **Expected:** Every `AgentTool` registered in `llmAgentToolsProvider` has at
  least one e2e test in `test/integration/agentic_e2e/` that feeds a realistic
  student utterance through `AgentLoop` and asserts the correct tool was called
  with parsed arguments.
- **Actual:** Only 4 of 11 tools are traced. The remaining 7 (SearchQuestions,
  GenerateLessonBlocks, ModifyPlan, GetAdherenceTrends, GetLessonHistory,
  CreatePracticeSession, GetSyllabusStructure) have no e2e trace.

## Code analysis

- `test/integration/agentic_e2e/agentic_e2e_test.dart:34-37` — imports only
  CreatePlanTool, GetStudentStatsTool, GetWeakTopicsTool, ScheduleLessonTool.
- `test/integration/agentic_e2e/agentic_e2e_test.dart:492-743` — the "real
  mentor tools" group traces only those 4.
- `lib/core/providers/llm_agent_providers.dart:45-83` — 11 tools registered;
  7 are never exercised through `AgentLoop` in any e2e test.
- `test/integration/agentic_e2e/fakes.dart:73-114` — `RecordingTool` is used as
  a generic stub for parser tests but does not represent a real mentor tool.

## Solidification criteria

A student utterance for each of the 7 missing tools (e.g. "Search for fraction
questions", "Modify my plan to 60 days", "Show my lesson history", "Find my
weak topics", "Create a practice session", "Give me syllabus structure",
"Generate lesson blocks") is fed through `AgentLoop` in a fake-mode e2e test
that asserts the correct tool name, parsed arguments, and result feedback. All
11 tools are traced.
