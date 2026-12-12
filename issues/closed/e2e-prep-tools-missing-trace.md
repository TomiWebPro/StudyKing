# Prep agent tools lack e2e trace coverage — 4 of 15 tools untraced in the agentic suite

Status: claimed by sk-budget-filer at 2026-10-16T07:34:11Z
## Vision ref

`docs/vision_next_term.md` §2.2 (Acceptance criteria):
> "Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e
> trace proving it is reachable from a realistic student utterance."

`docs/vision_next_term.md` §2.1 (Harness rules):
> "Fake mode (default CI): deterministic fakes that still exercise the
> `AgentLoop` parser (`TOOL_CALL:`/`ARGUMENTS:`)"

## Closeness: DRIFTING

The `test/integration/agentic_e2e/` suite is solid and closing on the §2.1
acceptance criteria: fake mode runs offline with zero keys
(`agentic_e2e_test.dart`, `fakes.dart`), the real `AgentLoop._parseResponse`
parser is exercised with `TOOL_CALL:`/`ARGUMENTS:` including malformed/unknown/
multi-step sequences, `LlmUsageMeter` + `LlmTaskManager` are audited on every
run, and `tool_trace_coverage_test.dart` explicitly traces 11 mentor tools
reachable from realistic student utterances.

However, the 4 off-period prep tools that were registered into
`llmAgentToolsProvider` (commit `673eb51`) — `IngestPdfToKbTool`,
`EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`, `RefreshMasteryTool` —
have **no e2e trace** in the agentic suite. `tool_trace_coverage_test.dart:521`
asserts `expect(allToolNames, hasLength(11))` and lists exactly 11 tool names
(lines 525–541, 547–559); the 4 prep tools are absent. No test in
`agentic_e2e_test.dart` or `ailab_model_e2e_test.dart` exercises them through
`AgentLoop`. We are getting closer on e2e coverage of interactive mentor tools,
but the prep toolset that realises the "preparation dominates tokens" thesis
(§4.1/§4.3) is completely untraced end-to-end.

## Severity

Medium — the 4 prep tools have unit tests (`ingest_pdf_to_kb_tool_test.dart`,
`enqueue_question_variants_tool_test.dart`, `pre_generate_lesson_tool_test.dart`,
`refresh_mastery_tool_test.dart`) and budget/wiring integration in
`llm_agent_providers.dart`, but no fake-mode e2e trace proves they are
reachable from a student utterance ("parse my textbook", "refresh my mastery
after today's practice"). A regression that breaks their registration or
`AgentLoop` discoverability would be silently missed.

## Affected area

- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:521-561` —
  asserts exactly 11 tools traced; does not include the 4 prep tools.
- `test/integration/agentic_e2e/agentic_e2e_test.dart` — no test group for
  `IngestPdfToKbTool`, `EnqueueQuestionVariantsTool`, `PreGenerateLessonTool`,
  or `RefreshMasteryTool`.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart` — no transcript or
  tool-call trace involving any prep tool.
- `lib/core/providers/llm_agent_providers.dart:105-131` — all 4 prep tools are
  registered in `llmAgentToolsProvider`, but no e2e test verifies that
  `AgentLoop` can discover and invoke them.

## Student impact

A student says to the mentor: "I uploaded my IB Chemistry textbook — parse it
into a knowledge base." The mentor *can* call `ingest_pdf_to_kb` (the tool is
registered), but there is no e2e test proving the `AgentLoop` parser extracts
the `TOOL_CALL: ingest_pdf_to_kb` directive, resolves the tool from the
registry, passes the correct arguments, and surfaces the result back to the
student. If registration breaks or argument parsing regresses, the student's
upload sits unprocessed with no test catching it.

## Steps to reproduce

1. `grep -rn "IngestPdfToKb\|EnqueueQuestionVariants\|PreGenerateLesson\|RefreshMastery" test/integration/agentic_e2e/`
2. Observe: 0 matches — none of the 4 prep tools are exercised by any e2e test.
3. `grep -n "hasLength(11)" test/integration/agentic_e2e/tool_trace_coverage_test.dart`
4. Observe: the trace-coverage audit counts only 11 tools; the 4 prep tools are
   not included in the `allToolNames` set or `realToolNames` set.

## Expected per vision vs Actual

- **Expected:** Each of the 4 prep tools has a fake-mode e2e test that feeds a
  realistic student utterance through `AgentLoop`, asserts the correct
  `TOOL_CALL:` / `ARGUMENTS:` is parsed, the tool is resolved from the
  `ToolRegistry`, and the result surfaces to the final `AgentResponse.content`.
  The `tool_trace_coverage_test.dart` audit is updated to `hasLength(15)` and
  includes `ingest_pdf_to_kb`, `enqueue_question_variants`,
  `pre_generate_lesson`, `refresh_mastery` in both the `allToolNames` set and
  the `realToolNames` cross-check.
- **Actual:** All 4 pre-tool tools have unit tests but zero e2e traces. The
  coverage audit at `tool_trace_coverage_test.dart:543` still asserts 11 tools.

## Code analysis

- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:521` — test name
  "all 11 mentor tools are traced across the suite" explicitly excludes prep tools.
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:543` —
  `expect(allToolNames, hasLength(11))`; adding the 4 prep tools would break
  this assertion.
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:547-559` —
  `realToolNames` set lists 11 entries; prep tool names absent.
- `lib/core/providers/llm_agent_providers.dart:105-131` — all 4 prep tools
  registered in `llmAgentToolsProvider`.
- `lib/features/mentor/services/tools/ingest_pdf_to_kb_tool.dart:17` —
  `class IngestPdfToKbTool extends PrepTool` (extends `AgentTool`).
- `lib/features/mentor/services/tools/enqueue_question_variants_tool.dart:17` —
  `class EnqueueQuestionVariantsTool extends PrepTool`.
- `lib/features/mentor/services/tools/pre_generate_lesson_tool.dart:15` —
  `class PreGenerateLessonTool extends PrepTool`.
- `lib/features/mentor/services/tools/refresh_mastery_tool.dart:19` —
  `class RefreshMasteryTool extends PrepTool`.
- `lib/features/mentor/services/tools/prep_tool.dart:19` — `abstract class
  PrepTool extends AgentTool`, confirming these are agent tools.
- `test/features/mentor/services/tools/ingest_pdf_to_kb_tool_test.dart:40` —
  unit test exists (17 test cases) but no e2e trace.
- `test/features/mentor/services/tools/refresh_mastery_tool_test.dart:12` —
  unit test exists (15+ test cases) but no e2e trace.
- `test/features/mentor/services/tools/enqueue_question_variants_tool_test.dart:86`
  — unit test exists (17+ test cases) but no e2e trace.
- `test/features/mentor/services/tools/pre_generate_lesson_tool_test.dart:93` —
  unit test exists but no e2e trace.

## Solidification criteria

Each of the 4 prep tools has a fake-mode e2e test in
`test/integration/agentic_e2e/agentic_e2e_test.dart` (or a new trace file) that:
feeds a realistic student utterance (e.g. "Parse my Chemistry textbook PDF" →
`ingest_pdf_to_kb`, "Generate question variants" → `enqueue_question_variants`,
"Pre-build tomorrow's lesson" → `pre_generate_lesson`, "Refresh my mastery" →
`refresh_mastery`), runs it through the real `AgentLoop` with a `FakeAgentLlmService`
and the real tool registered, and asserts the correct `toolName`, parsed arguments,
and result. The `tool_trace_coverage_test.dart` audit is updated to assert
`hasLength(15)` and cross-check all 4 prep tool names against `llmAgentToolsProvider`.
