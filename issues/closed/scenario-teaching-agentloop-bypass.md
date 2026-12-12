# Teaching mode bypasses AgentLoop — mentor agent tools not invokable during lessons

Status: claimed by vision-solidifier at 2026-10-20T18:16:12Z
## Vision ref

`docs/vision_next_term.md` §2.1: "graduated `test/integration/e2e_test.dart` from fake-LLM
smoke tests to **agentic behaviour** tests that justify the ailab grant."

`docs/vision_next_term.md` §3.1: "List tools the agent *needed* vs tools it *had* (gap →
new-tool issue)."

## Closeness assessment

DRIFTING — Teaching mode calls `LlmService.chatStream()` directly
(`tutor_service.dart`) and does **not** use `AgentLoop`/`ToolRegistry`. While
`prompts.dart:89-92` injects a confusion-detection directive at
`confusionCount >= 2` (with modality-switch guidance: "analogy", "step-by-step"), and
`explain_differently` + `suggest_practice` tools are registered in
`llmAgentToolsProvider` (`llm_agent_providers.dart:282`), **none** of these tools can
be invoked during a live lesson because teaching mode bypasses `AgentLoop`. The tools
are reachable in mentor off-period mode but not during teaching. This means a student
who says "I don't get it" ×3 receives the same canned response each time — no escalation,
no modality switch, no prerequisite redirect.

## Severity

Major — a student who is confused during a lesson gets no adaptive help, directly
contradicting `agent_must_read.md` §Teaching Mode: "guide problem solving rather than
simply giving answers" and "adapt explanations to student understanding."

## Affected area

- `lib/features/teaching/services/tutor_service.dart:59` — `TutorService` holds
  `_llmAgent` but calls `LlmService.chatStream()` directly, bypassing `AgentLoop`.
- `lib/features/teaching/services/prompts/prompts.dart:89-92` — confusion-detection
  directive IS injected into the teaching prompt, but without AgentLoop no tools can
  act on it.
- `lib/features/mentor/services/tools/explain_differently_tool.dart` — registered but
  only reachable via mentor-mode `AgentLoop`, not teaching mode.
- `lib/features/mentor/services/tools/suggest_practice_tool.dart` — same gap.

## Description

A student in a live lesson says "I don't get fractions" three times. The teaching
system prompt includes a confusion-detection directive (`prompts.dart:90-96`) that
says "Switch explanation modality: use a real-world analogy, ... If confusion persists,
suggest a brief practice session on the prerequisite concept." However, because
teaching mode calls `LlmService.chatStream()` directly rather than going through
`AgentLoop`, the `TOOL_CALL:` parser is never invoked and the `explain_differently` /
`suggest_practice` tools cannot be called. The fake-LLM test at
`scenario_validation_test.dart:174-234` confirms: three identical responses, zero tool
calls.

## Steps to reproduce

1. Student enters a teaching session on "Fractions".
2. Student says "I don't get fractions." → Tutor gives explanation A.
3. Student says "Explain differently." → Tutor gives explanation A again (no modality
   switch, no tool call).
4. Student says "I STILL don't get it!" → Tutor gives explanation A a third time.
5. No escalation occurs (no `suggest_practice` redirect to prerequisite, no
   `explain_differently` invocation).

## Expected per vision vs Actual

- **Expected:** After `confusionCount >= 2`, the tutor should switch modality (analogy,
  visual, step-by-step) via `ExplainDifferentlyTool`, and after 3 failed attempts,
  redirect to prerequisite practice via `SuggestPracticeTool` — both invocable through
  `AgentLoop` during the lesson.
- **Actual:** Teaching mode bypasses `AgentLoop`; no tools are invoked; the same
  explanation is repeated. The `confusionCount` counter increments but produces no
  escalation.

## Solidification criteria

Wire `AgentLoop` (or at minimum, the `ToolRegistry` parser) into the teaching conversation
flow so that `explain_differently` and `suggest_practice` tools can be invoked during
lessons. Alternatively, surface a "Ask mentor" handoff that switches the student to
mentor mode (which uses `AgentLoop`) when confusion persists. An e2e test should prove
the tool-call trace: student says "I don't get X" ×3 → `TOOL_CALL: explain_differently`
or `TOOL_CALL: suggest_practice` is invoked.
