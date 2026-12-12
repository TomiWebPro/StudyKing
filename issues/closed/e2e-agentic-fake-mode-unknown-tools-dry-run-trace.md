# Agentic e2e: harden fake-mode for unknown tools + unified dry-run trace format
Status: claimed by tom at 2026-10-25T11:11:47Z

**Status: open**

## Vision ref

- Vision §2 (AI-native learning platform, model-agnostic)
- Vision §4.3 (off-period preparation toolbox)
- docs/core/llm-integration.md (§Agent System) — model-agnostic; token usage tracked via `LlmUsageMeter` + `LlmTaskManager`
- AGENTS.md — test placement (`test/integration/agentic_e2e/`); fake classes (no mockito/mocktail); ProviderScope for Riverpod overrides; unit vs widget vs integration separation

## Problem

The agentic e2e suite (`test/integration/agentic_e2e/`) has comprehensive fake-mode tests for single tool call, multi-step sequences, malformed JSON, max-iterations guard, streaming path, lintal tracing, transcript artifacts, ailab opt-in grant model, and every registered tool. However:

1. **Unknown tool name tests exist as standalone checks but are NOT covered inside a *structured* dry-run trace** that produces a PASS / PARTIAL / FAIL verdict with a `TOOL_CONTEXT_AUDIT:` block and serialisable `AgentRunCapture`. Tests like `agentic_e2e_test.dart:224-248` verify unknown tools but lack the trace/audit wrapper used by scenario validation.

2. **There is no reusable `runScenario()` helper** that wires fake LLM → AgentLoop → captures result → builds a `AgentRunCapture.toTrace()` verdict string + audit in one call. Each dry-run scenario repeats the same loop-building boilerplate.

3. **Dry-run-test markdown files under `dry-run-test/` define expectations but their validator test only covers ~6 scenarios.** Several scenario files (e.g., `scenario_multisubject_juggling.md`, `scenario_teacher_feedback_loop.md`, `scenario_practice_mistake_review.md`, `scenario_ingestion_pdf_to_knowledge_base.md`, `scenario_offline_low_end_device_stress.md`) have no corresponding `_validation_test.dart` test group. When new agent tools are registered they silently pass old audits because the registry snapshot lives in `fakes.dart` but scenario files reference potentially stale tool lists.

4. **No automated mechanism to detect when a registered tool changes** and re-trigger missing scenario validations. The `registeredToolNames` constant exists but scenario validators don't assert its completeness.

## Expected vs Actual

| Aspect | Expected | Actual |
|--------|----------|--------|
| Unknown-tool handling | Covered inside a `runScenario()` dry-run trace with PASS verdict + tool-audit | Only standalone assertions; no trace wrapper |
| Dry-run validator coverage | All `dry-run-test/*.md` files have matching test groups | ~6 of 10+ scenarios covered |
| Tool registry completeness | Assert `registeredToolNames` length equals tool count; surface drift | No completeness assertion; silent drift possible |
| Reusable trace builder | Single `runScenario()` helper producing `AgentRunCapture` | Boilerplate repeated in every test |

## Approach

1. Add a top-level `runScenario()` utility (in `fakes.dart` or a dedicated `scenario_runner.dart` file) that:
   - Accepts a list of LLM script entries, user message, system prompt, feature, studentId
   - Registers tools dynamically (List of AgentTool)
   - Returns an `AgentRunCapture` with the tool-call trace, final content, error, and step-by-step PASS/PARTIAL/FAIL assessment
   - Produces `AgentRunCapture.auditTools()` output automatically
   - Writes a transcript artifact via `dumpTranscript()` when enabled

2. Replace the standalone unknown-tool test with a `runScenario()`-based trace that includes:
   - PASS verdict (tool names known)
   - TOOL_CONTEXT_AUDIT listing needed tools (none, in the unknown case)
   - Error field populated

3. Validate all remaining dry-run-test scenarios using `runScenario()`:
   - `scenario_multisubject_juggling.md` — multi-subject planning flow
   - `scenario_teacher_feedback_loop.md` — teacher feedback cycle
   - `scenario_practice_mistake_review.md` — review mistakes flow
   - `scenario_ingestion_pdf_to_knowledge_base.md` — PDF ingestion
   - `scenario_offline_low_end_device_stress.md` — offline stress path

4. Add a completeness assertion: `expect(registeredToolNames.length, greaterThan(10))` + check that every tool name referenced in dry-run-test scenarios is in `registeredToolNames`. If a needed tool is missing from the registry, the verdict is FAIL with an explicit audit message.

5. Keep unit vs widget vs integration separation: this is purely integration-level (under `test/integration/agentic_e2e/`).

## Test evidence

See the new test group `scenario_validation_unified_trace_test.dart` for:
- `unknown-tool runs produce PASS with trace and tool-audit`
- `multisubject juggling produces PASS trace`
- `teacher feedback loop produces PARTIAL trace (feedback tool gated)`
- `mistake review full flow produces PASS trace`
- `pdf ingestion produces PASS trace`
- `offline device stress produces PARTIAL trace (system monitor gated)`
- `registeredToolNames completeness assertion`
