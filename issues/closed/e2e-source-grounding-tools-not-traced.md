# read_source_content & revisit_sources have no e2e AgentLoop trace — coverage audit falsely claims completeness
Status: claimed by e2e-fixer at 2026-10-17T22:56:27Z
## Vision ref

`docs/vision_next_term.md` §2.2 (Acceptance criteria):
> "Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e
> trace proving it is reachable from a realistic student utterance."

`docs/vision_next_term.md` §3.1 (Tool/context audit per scenario):
> "List tools the agent *needed* vs tools it *had* (gap → new-tool issue)."
…and §3.2:
> "Every `FAIL/PARTIAL` maps to one `issues/open/*.md`".

`docs/vision_next_term.md` §3.1 scenario library: "where does my textbook discuss X?" — source-grounding journey that relies on `search_sources` / `revisit_sources` / `read_source_content`.

## Closeness: DRIFTING → closer on tooling, but e2e coverage audit is a false positive

`ReadSourceContentTool` and `RevisitSourcesTool` are registered in the real
agent provider tree (`llm_agent_providers.dart:212, 226`), are individually
unit-tested (`read_source_content_tool_test.dart`, `revisit_sources_tool_test.dart`),
and are listed in the canonical `registeredToolNames` set (`fakes.dart:152-154`).

**However**, neither tool has an end-to-end `AgentLoop` trace in the
`test/integration/agentic_e2e/` suite. The audit test
`tool_trace_coverage_test.dart:1372` ("all 18 agent tools are traced across the
suite") hand-lists both names in `allToolNames` (lines 1401–1403) and asserts
set-completeness against `registeredToolNames` (line 1415) — but it never runs a
`TOOL_CALL: <name>` script through `AgentLoop` for either. A grep across `test/`
for `TOOL_CALL: read_source_content` and `TOOL_CALL: revisit_sources` returns
zero matches. `scenario_validation_test.dart` audits `search_sources` +
`revisit_sources` as "FOUND" (line 859) and traces only `search_sources`
(lines 869–916); `revisit_sources` and `read_source_content` are audit-only.

Net: the e2e harness *reports* every tool is traced, but two source-grounding
tools are not actually exercised end-to-end. We are closer (tools exist and
register), but the traceability claim that gates §2.2(c) is not actually true.

## Severity

Minor–Medium — verification gap, not a hard product block. The tools function
(unit-tested) and the `AgentLoop` mechanism is proven for the other 21 tools, so
a regression in source-grounding (e.g. page-citation chunk fetch, paging in
`revisit_sources`) would escape CI because the coverage audit falsely reports
completeness. It directly undermines the §3.1 "does the LLM have enough context"
guarantee for source-grounded teaching, where the mentor must read/revisit the
student's uploaded material.

## Affected area

- `lib/features/mentor/services/tools/read_source_content_tool.dart` — `ReadSourceContentTool` (`name: 'read_source_content'`, read-only source chunk reader)
- `lib/features/mentor/services/tools/revisit_sources_tool.dart` — `RevisitSourcesTool` (`name: 'revisit_sources'`, paged recency-ordered source list)
- `lib/core/providers/llm_agent_providers.dart:212, 226` — both registered in `llmAgentToolsProvider`
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1388-1417` — coverage audit lists both names without an executing trace (false-positive completeness assertion)
- `test/integration/agentic_e2e/fakes.dart:152-154` — `registeredToolNames` includes both (single source of truth the audit checks against)
- `test/integration/agentic_e2e/scenario_validation_test.dart:858-925` — audits `revisit_sources` as FOUND but traces no script for it; `read_source_content` absent from any scenario trace

## Student impact

A student says "let's revisit the textbook you uploaded last week" or "read the
section on page 102 of my Chemistry textbook." The mentor agent *can* route to
`revisit_sources` / `read_source_content`, but there is no end-to-end test
proving that routing + argument parsing + result feedback actually works. A
regression (e.g. empty chunk result, broken pagination, missing page refs) would
silently degrade grounded teaching with no CI guard, because the suite believes
all 23 tools are already traced.

## Steps to reproduce (real student journey)

1. Open Mentor; type "I uploaded a Chemistry textbook last week — revisit it."
2. The agent should emit `TOOL_CALL: revisit_sources` and render a paged,
   recency-ordered list; the student taps a source and says "read the section on
   atomic structure on page 102", expecting `TOOL_CALL: read_source_content`.
3. Current test state: no `agentic_e2e`/`scenario_validation` test scripts a
   `TOOL_CALL: revisit_sources` or `TOOL_CALL: read_source_content` through
   `AgentLoop`, asserts parsed arguments, or verifies the surfaced result. The
   `tool_trace_coverage_test.dart:1372` audit passes anyway because it checks
   name-set equality, not trace execution.

## Expected per vision vs Actual in code

- **Expected:** §2.2(c) — every agent tool has an e2e trace proving reachability
  from a realistic student utterance. Grep across `test/` for
  `TOOL_CALL: read_source_content` / `TOOL_CALL: revisit_sources` returns
  matches, and `scenario_validation_test.dart` contains executing traces for
  both (as it does for `search_sources`).
- **Actual:** No executing trace exists for either tool. The coverage audit at
  `tool_trace_coverage_test.dart:1372` lists both names in `allToolNames` and
  passes the `hasLength`/`equals` assertions (`1411`, `1415`) without actually
  running them through `AgentLoop`, so the suite falsely reports coverage.

## Code analysis (file:line)

- `lib/features/mentor/services/tools/read_source_content_tool.dart` — class `ReadSourceContentTool`, `name => 'read_source_content'`
- `lib/features/mentor/services/tools/revisit_sources_tool.dart` — class `RevisitSourcesTool`, `name => 'revisit_sources'`
- `lib/core/providers/llm_agent_providers.dart:212` — `ReadSourceContentTool` registered in `llmAgentToolsProvider`
- `lib/core/providers/llm_agent_providers.dart:226` — `RevisitSourcesTool` registered in `llmAgentToolsProvider`
- `test/integration/agentic_e2e/fakes.dart:152-154` — `registeredToolNames` includes both (comment: "Source-content grounding tools")
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1377-1382` — `allToolNames` adds 4 "traced in other files" names (create_plan, get_student_stats, get_weak_topics, schedule_lesson)
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1388-1408` — hand-lists `read_source_content` and `revisit_sources` as "traced in this file" with no corresponding `TOOL_CALL` script
- `test/integration/agentic_e2e/tool_trace_coverage_test.dart:1411` — `expect(allToolNames, hasLength(registeredToolNames.length))` passes by name-set equality alone
- `test/integration/agentic_e2e/scenario_validation_test.dart:858-925` — audits `revisit_sources` as FOUND; only `search_sources` gets an executing `AgentLoop` trace (869–916); `read_source_content` not traced anywhere

## Solidification criteria

A student utterance "revisit the textbook I uploaded last week" and "read the page-102 section on atomic structure" each run end-to-end through `AgentLoop` in the
`agentic_e2e`/`scenario_validation` suite: a `TOOL_CALL: revisit_sources` and
`TOOL_CALL: read_source_content` script is fed to a `FakeAgentLlmService`, the
real `AgentLoop` parser dispatches to the registered tool, parsed arguments +
returned result are asserted, and the tool's `result` feedback to the LLM is
verified. The `tool_trace_coverage_test.dart:1372` audit is tightened so it
fails if any tool in `registeredToolNames` lacks an executing `TOOL_CALL` trace
in the suite (not just a name-set membership). When both tools are truly traced,
the audit's `hasLength` assertion at line 1411 continues to pass for the right
reason.
