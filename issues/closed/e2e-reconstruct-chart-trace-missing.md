# ReconstructChartTool has no e2e trace proving AgentLoop reachability
Status: claimed by vision-tracer at 2026-10-20T05:01:31Z
## Vision ref

`docs/vision_next_term.md` §2.2 (Acceptance criteria):
> "Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e trace proving it is reachable from a realistic student utterance."

`docs/vision_next_term.md` §1.1 (visual UI tests) + agent_must_read.md §22 (rich rendering for mathematical and scientific content, including graphs and charts).

## Closeness: DRIFTING

The fake-mode agentic e2e suite traces 26 of 27 registered agent tools through the
real `AgentLoop` parser (`test/integration/agentic_e2e/`). The one exception is
`ReconstructChartTool`, registered at `lib/core/providers/llm_agent_providers.dart:93`
but with no e2e trace. It was recently added (commit `1a7da10 Close ingestion PDF
figures`) and only has a unit test
(`test/features/mentor/services/tools/reconstruct_chart_tool_test.dart`). A student
utterance like "show me what that chart looks like" or "reconstruct the bar chart
from my textbook" is never proven to reach the tool through `AgentLoop`.

## Severity

Minor — the tool exists and is unit-tested, but the e2e acceptance criterion
("every agent tool has a trace") is unmet for this one tool.

## Affected area

- `test/integration/agentic_e2e/`

## Description

`ReconstructChartTool` (name `reconstruct_chart`) is listed in
`llmAgentToolsProvider` alongside the other prep/teaching tools. Every other
tool has either a `tool_trace_coverage_test.dart` entry ("reachable through
AgentLoop from …") or an `agentic_e2e_test.dart` entry. `ReconstructChartTool`
has neither. Its unit test only covers direct `execute()` calls — never the
full `AgentLoop.run` → `TOOL_CALL: reconstruct_chart` → result-feedback path.

## Student impact

A student studying a topic with an image/figure asks the mentor "what does that
bar chart look like?" The mentor agent *might* call `reconstruct_chart`, but
there is no e2e test asserting the parser correctly routes `TOOL_CALL:
reconstruct_chart` to the real tool with parsed arguments and surfaces the
Mermaid spec as feedback. A wiring regression (e.g. a tool-name mismatch, a
parameter-schema drift) would silently break this feature at the student's
request.

## Steps to reproduce

1. Open any dry-run scenario involving source figures (e.g.
   `dry-run-test/scenario_ingestion_pdf_to_knowledge_base.md`).
2. Feed "reconstruct the bar chart showing Q1 revenue" through `AgentLoop` with
   `ReconstructChartTool` registered.
3. Observe: no test asserts the tool was invoked with `chartDescription`.

## Expected per vision vs Actual

- **Expected:** A fake-mode e2e test feeds a realistic student utterance
  ("reconstruct the bar chart showing Q1 revenue") through `AgentLoop` with the
  real `ReconstructChartTool` registered, asserts `toolCalls.first.toolName` is
  `reconstruct_chart`, parsed arguments include `chartDescription`, and the
  result feedback contains `success: true` and a `mermaidSpec`.
- **Actual:** No such trace exists; only unit-level `execute()` tests cover the
  tool directly.

## Code analysis (file:line)

- `lib/core/providers/llm_agent_providers.dart:93` — `ReconstructChartTool` registered.
- `lib/features/mentor/services/tools/reconstruct_chart_tool.dart:44` — `name => 'reconstruct_chart'`.
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart` — does NOT contain a `reconstruct_chart` trace.
- `test/integration/agentic_e2e/agentic_e2e_test.dart` — does NOT contain a `reconstruct_chart` trace.

## Solidification criteria

A fake-mode e2e test in `test/integration/agentic_e2e/tool_trace_coverage_test.dart`
(or `agentic_e2e_test.dart`) feeds "reconstruct the bar chart showing Q1
revenue" through `AgentLoop` with the real `ReconstructChartTool` registered,
asserts `response.toolCalls` contains `reconstruct_chart` with the correct
`chartDescription` argument and a `success: true` result. Student impact: the
chart-reconstruction feature is proven reachable from a natural-language
request.
