# Teaching mode system prompt lacks confusion detection directives and explanation-modality context

Status: claimed by sk-vision-solidifier at 2026-10-18T03:07:57Z (took over from sk-builder, stale)
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

Dry-run-test scenario `scenario_confused_student_fractions.md` Steps 1 & 3 (FAIL):
> "The tutor should detect confusion, ask a follow-up question." / "The tutor should
> escalate: ask the student to show their working."

`agent_must_read.md`: "adapt explanations to student understanding, provide immediate
corrective feedback, guide problem solving."

## Closeness: DRIFTING

`ConversationManager` injects learning-style hints (`_buildLearningStyleHint`) when
`LearningPreference` is set (lines 93–97 of `prompts.dart`) and optional `feedbackContext`
from past lesson-quality feedback (line 84–86), but the system prompt has **no confusion
detection directive** and **no conversation-history context** beyond the immediate
`ConversationMemory` window. There is no instruction like "if the student says 'I don't
get it', detect confusion and offer a different modality." The
`_consecutiveIncorrect` counter exists (`conversation_manager.dart:63`) but is never
woven into the prompt to trigger escalation.

## Severity

Major — repeated confusion goes unaddressed; the tutor repeats the same explanation.

## Affected area

`lib/features/teaching/services/prompts/prompts.dart` — `buildTutorPrompt` (lines 70–89).
`lib/features/teaching/services/conversation_manager.dart` — `_consecutiveIncorrect`
(line 63) unused in prompt.

## Student impact

A student says "I don't get fractions" three times. The tutor never escalates to asking
for the student's working, offering a simpler prerequisite, or suggesting practice —
because the system prompt has no confusion-detection directive and no modality options
beyond optional learning preferences.

## Steps to reproduce

1. Start a teaching session on a challenging concept.
2. Ask: "I don't get this. Explain differently." (×3)
3. Observe: the tutor repeats similar explanations; no escalation, no prerequisite
   suggestion, no visual/analogy switch.

## Expected per vision vs Actual

- **Expected:** System prompt includes a confusion-detection directive: "If the student
  repeats 'I don't get it' or indicates confusion ≥2 times, escalate by asking for their
  working, switching explanation modality (text → analogy → visual → step-by-step), or
  suggesting a practice session on the prerequisite."
- **Actual:** `prompts.dart:70-89` only injects learning-style hints (optional,
  `LearningPreference`-gated) and `feedbackContext` (optional). No confusion directive
  exists. `_consecutiveIncorrect` (`conversation_manager.dart:63`) is tracked but never
  used in the prompt.

## Code analysis

- `lib/features/teaching/services/prompts/prompts.dart:70-89` — `buildTutorPrompt`
  injects `feedbackContext` and `_buildLearningStyleHint` but has no confusion directive.
- `lib/features/teaching/services/prompts/prompts.dart:91-106` — `_buildLearningStyleHint`
  only fires when `LearningPreference` is non-null; not always available.
- `lib/features/teaching/services/conversation_manager.dart:63` — `_consecutiveIncorrect`
  exists but is never referenced in prompt construction.

## Solidification criteria

A student saying "I don't get it" twice triggers a prompt-level escalation: the tutor
asks for the student's working, switches explanation modality, or suggests prerequisite
practice — all driven by context injected into the teaching system prompt.
