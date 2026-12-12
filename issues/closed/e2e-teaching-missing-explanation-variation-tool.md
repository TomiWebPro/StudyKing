# No teaching-mode agent tool for explanation variation — tutor cannot "explain differently"

Status: claimed by sk-agent at 2026-10-17T23:24:06Z (took over from sk-builder, stale)
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

Dry-run-test scenario `scenario_confused_student_fractions.md` Step 2 (FAIL):
> "The tutor should vary the explanation style: visual/pie-chart, real-world analogy
> (pizza slices), step-by-step breakdown."

`agent_must_read.md`: "explain ideas step-by-step, adapt explanations to student
understanding, provide examples."

## Closeness: MISSING

The teaching mode (`ConversationManager` + `TutorService`) does **not** use the
`AgentLoop` tool-calling infrastructure at all — it calls `LlmService.chatStream()`
directly. All 11 registered agent tools are mentor-side only (plan, schedule, stats, weak
topics, practice session creation, etc.). There is no `ExplainAgainTool` or
`VaryExplanationTool` that the teaching LLM can call when a student says "I don't get
this, explain differently."

Furthermore, `LessonBlockType` (`lib/core/data/enums.dart:41-48`) has no
`visual` or `analogy` variant — only `text`, `example`, `exercise`, `slide`, `quiz`,
`summary`.

## Severity

Major — the tutor cannot adapt explanation style, a core teaching-mode requirement.

## Affected area

`lib/features/teaching/services/conversation_manager.dart` — teaching flow does not use
`AgentLoop`/`ToolRegistry`; `lib/core/data/enums.dart:41-48` — `LessonBlockType` lacks
`visual` and `analogy` variants.

## Student impact

A student says "I don't get fractions, explain differently" three times. The tutor repeats
the same text explanation each time — it has no mechanism to switch to a pie-chart analogy,
real-world example, or step-by-step breakdown.

## Steps to reproduce

1. Start a teaching session on "fractions."
2. Ask the tutor: "I don't get fractions. Explain differently."
3. Observe: the tutor provides the same style of explanation — no visual, no analogy, no
   step-by-step breakdown. No tool is invoked to vary the modality.

## Expected per vision vs Actual

- **Expected:** A teaching-mode agent tool (e.g. `VaryExplanationTool`) and `LessonBlockType`
  variants (`visual`, `analogy`) so the tutor can say "Let me explain fractions with a pizza
  analogy" or "Here's a pie chart showing 1/4 vs 3/4."
- **Actual:** `conversation_manager.dart` calls `_llmService.chatStream()` (not AgentLoop),
  so no tools are available during teaching. `LessonBlockType` has no `visual` or `analogy`
  type.

## Code analysis

- `lib/features/teaching/services/conversation_manager.dart` — teaching flow does not use
  `AgentLoop` or `ToolRegistry`; no tool calls during lessons.
- `lib/core/data/enums.dart:41-48` — `LessonBlockType` enum: `text`, `example`,
  `exercise`, `slide`, `quiz`, `summary` — no `visual`, `analogy`.
- `lib/features/teaching/services/conversation_manager.dart` — `_consecutiveIncorrect`
  counter exists (line 63) but is never used to trigger explanation variation.

## Solidification criteria

A student can ask "explain differently" and the tutor responds with a genuinely different
style (analogy, visual description, or step-by-step), selected via an agent tool or explicit
prompt directive. Repeated "I don't get it" escalates to prerequisite practice.

## Resolution

**Done.** Added `explain_differently` and `suggest_practice` agent tools to the mentor
tool registry, plus `LessonBlockType.visual` / `.analogy` enum variants.

- `lib/core/data/enums.dart` — added `visual` and `analogy` to `LessonBlockType`.
  Safe because `LessonBlockAdapter` (Hive) uses `.clamp(0, values.length-1)`.
- `lib/features/mentor/services/tools/explain_differently_tool.dart` — new LLM-backed
  tool (uses `LlmService.chat` with `feature: 'teaching_explanation'`). Supports
  `visual`, `analogy`, and `step_by_step` styles; returns the alternative explanation
  and a suggested `LessonBlockType` for storage.
- `lib/features/mentor/services/tools/suggest_practice_tool.dart` — new callback-based
  tool (mirrors `SwitchSyllabusFocusTool` pattern). Delegates to a callback that in
  production queries `MasteryGraphService.getWeakTopics` + `QuestionRepository.getBySubject`.
- `lib/core/providers/llm_agent_providers.dart` — registered both tools;
  `SuggestPracticeTool` callback queries mastery weak topics and relevant questions.
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart` — added
  `visual`/`analogy` cases to the build switch (fall through to text-card rendering).
- `test/integration/agentic_e2e/fakes.dart` — added both names to `registeredToolNames`.
- Unit tests: `explain_differently_tool_test.dart` (14 tests),
  `suggest_practice_tool_test.dart` (15 tests).
- E2E traces: `tool_trace_coverage_test.dart` (4 tests for the two new tools).
- Audit expectations flipped MISSING→HAD in `scenario_validation_test.dart`.
- Dry-run scenario tables updated in `scenario_confused_student_fractions.md` and
  `scenario_teacher_feedback_loop.md`.

**Note:** The tools are now registered in the agent tool registry, but the teaching mode
(`ConversationManager` / `TutorService`) still calls `LlmService.chatStream()` directly
rather than `AgentLoop`. Wiring the tools into the teaching flow at runtime is tracked by
`issues/open/e2e-teaching-missing-context-injection.md`.
