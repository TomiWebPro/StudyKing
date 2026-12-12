# Confusion-adaptation directive never fires for free-text "I don't get it" signals — only exercise-answer failures trigger it
Status: claimed by solidify-agent at 2026-10-20T05:48:56Z
## Vision ref

`agent_must_read.md` §36 ("adapt explanations to student understanding") and
§41 ("provide immediate corrective feedback"). The AI tutor must detect when a
student is struggling and adapt — varying the explanation, asking for the
student's working, and redirecting to prerequisite practice.

`docs/vision_next_term.md` §3 — scenario simulations. The confused-student
journey (`dry-run-test/scenario_confused_student_fractions.md` Step 1):

> Student says "I don't get fractions" during a teaching session → the tutor
> should detect the confusion, ask a follow-up question, and offer a simpler
> explanation.

`docs/vision_next_term.md` §3.2 acceptance: "Every FAIL/PARTIAL maps to one
issues/open/*.md".

## Closeness: DRIFTING → MISSING (for the free-text pathway)

The adaptation machinery is partially present but only half-wired. The
confusion-adaptation directive exists and is injected into the tutor system
prompt when `confusionCount >= 2` (`lib/features/teaching/services/prompts.dart:89-92`,
`_buildConfusionDirective` at `prompts.dart:125-133`). The `AgentLoop` routing
for live teaching turns is in place (`lib/features/teaching/services/conversation_manager.dart:415-441`)
and the variation/escalation tools (`ExplainDifferentlyTool`,
`SuggestPracticeTool`) are registered and traced end-to-end
(`lib/core/providers/llm_agent_providers.dart:88-94`,
`test/integration/agentic_e2e/tool_trace_coverage_test.dart:1682-1884`).

However, `confusionCount` is fed **only** by `_consecutiveIncorrect`
(`conversation_manager.dart:306`), which is incremented **exclusively** inside
`_evaluateExerciseResponse` on consecutive *incorrect exercise answers*
(`conversation_manager.dart:513`, `_consecutiveIncorrect++`). A free-text
"I don't get fractions" message sent during the teaching phase (no exercise in
flight) never increments any counter, so `confusionCount` stays `0` and the
directive never fires for the exact journey the confused-student scenario
describes. The tutor degrades to hoping the LLM notices the student's complaint
in the chat history — there is no systematic detection or escalation of
free-text confusion signals.

This is the missing half of §36/§41: the system can adapt when a student fails
exercises, but cannot *detect* confusion expressed directly in words.

## Severity

Major — the confused-student teaching journey is the central adaptive-teaching
test case (§3 scenarios). Without free-text confusion detection, a student who
repeatedly says "I don't get it" receives no systematic adaptation, no
modality switch, and no prerequisite-practice escalation — even though the
directive and tools to do so exist but are never triggered by the signal.

## Affected area

`lib/features/teaching/services/conversation_manager.dart` —
- line 306: `confusionCount: _consecutiveIncorrect` (only exercise failures feed it).
- lines 508-516: `_consecutiveIncorrect` is incremented/reset only inside
  `_evaluateExerciseResponse` (exercise phase).
- No free-text confusion keyword detection anywhere in the teaching feature
  (verified: no `don't get` / `confused` / confusion-keyword detection in
  `lib/features/teaching/`).

`lib/features/teaching/services/prompts.dart` —
- lines 89-92, 125-133: directive exists but the doc comment
  ("two or more consecutive incorrect exercise answers") confirms it is gated
  solely on exercise answers.

## Description

`ConversationManager.sendMessage` classifies the student's message into a
`ConversationPhase` (exercise via keyword detection at
`conversation_manager.dart:294` `_detectExerciseRequest`; feedback; adaptiveReview).
Confusion detection is coupled to the exercise phase: only consecutive
low-score exercise answers increment `_consecutiveIncorrect`, which is the sole
input to `confusionCount` passed to `ConversationPromptSet.tutorMessage`
(`conversation_manager.dart:298-306`).

There is no detection of free-text confusion signals such as
"I don't get it", "I still don't understand", "I'm confused", etc. during the
teaching/feedback/adaptive-review phases. Consequently the confusion-adaptation
directive (`prompts.dart:89-92`) — which tells the LLM to switch explanation
modality, ask for the student's working, and suggest prerequisite practice —
never fires for a student who expresses confusion in words rather than through
failing an exercise. Given the AgentLoop wiring already lets the LLM invoke
`ExplainDifferentlyTool`/`SuggestPracticeTool`, the missing piece is purely the
confusion *signal* that escalates to those tools.

## Student impact

A student in a live lesson says "I don't get fractions" → "I still don't
understand" → "I'm confused", three times. The system records no confusion
signal (`_consecutiveIncorrect` stays 0), the confusion directive is not
injected, and the tutor never systematically varies the explanation or
escalates to prerequisite practice. The student must self-escalate by typing
"explain differently" explicitly. This violates agent_must_read.md §36 ("adapt
explanations to student understanding") and the confused-student scenario
(Step 1: "The tutor should detect the confusion").

## Steps to reproduce (real student journey)

1. Start a lesson (no API key → fallback chat stream; or with key → AgentLoop).
2. During the teaching phase, the student types "I don't get fractions."
3. The student repeats "I still don't understand" and "I'm confused".
4. Observe: `ConversationManager._consecutiveIncorrect` is 0 (no exercise
   answers were evaluated); `ConversationPromptSet.tutorMessage` is called with
   `confusionCount: 0`; the system prompt does **not** contain
   "STUDENT CONFUSION DETECTED".
5. Contrast: two consecutive *incorrect exercise answers* DO trigger the
   directive (`conversation_manager_test.dart:855-875`).

## Expected per vision vs Actual

- **Expected (agent_must_read.md §36, scenario Step 1):** A student expressing
  confusion in free text ("I don't get it" ×2+) during a teaching session is
  detected, and the confusion-adaptation directive is injected so the tutor
  switches modality / asks for working / suggests practice — escalating through
  the already-wired `ExplainDifferentlyTool`/`SuggestPracticeTool` when routed
  via AgentLoop.
- **Actual:** Only incorrect exercise answers increment the confusion counter;
  free-text confusion signals leave `confusionCount` at 0 and the directive is
  never injected for the free-text journey.

## Code analysis (file:line)

- `lib/features/teaching/services/conversation_manager.dart:91` —
  `_consecutiveIncorrect = 0;` (only confusion counter; no free-text signal).
- `lib/features/teaching/services/conversation_manager.dart:294` —
  `_detectExerciseRequest(content)` detects exercise *requests* only; no
  confusion-signal detection.
- `lib/features/teaching/services/conversation_manager.dart:306` —
  `confusionCount: _consecutiveIncorrect` — the sole input to the directive
  gate; free-text signals never contribute.
- `lib/features/teaching/services/conversation_manager.dart:508-516` —
  `_consecutiveIncorrect` is incremented/reset only in `_evaluateExerciseResponse`
  (exercise phase).
- `lib/features/teaching/services/prompts.dart:89-92` — directive injected when
  `confusionCount >= 2`.
- `lib/features/teaching/services/prompts.dart:120-124` — doc comment gates the
  directive on "consecutive incorrect exercise answers", confirming the gap.
- `lib/core/providers/llm_agent_providers.dart:88-94` — `ExplainDifferentlyTool`
  + `SuggestPracticeTool` are already registered for teaching (the adaptation
  targets exist).
- `lib/features/teaching/services/conversation_manager.dart:415-441` — teaching
  turns already route through `AgentLoop.runStream` when wired (the tool path
  exists; only the confusion *signal* is missing).

## Solidification criteria

After the fix, when a student in the teaching phase says "I don't get
fractions" and then "I still don't understand", `ConversationManager` detects
the free-text confusion signals and, on the second consecutive signal, the
system prompt passed to the (AgentLoop-wired) turn contains
"STUDENT CONFUSION DETECTED" with the modality/prerequisite adaptation guidance.
The signal resets when the student indicates understanding
("I get it now"/"I understand").

Concretely:
1. `ConversationManager` gains a localized free-text confusion keyword detector
   mirroring the existing `_detectExerciseRequest` / `_getContinueKeywords`
   pattern (en + es), incrementing a confusion-signal streak in non-exercise
   phases and resetting it on understanding markers.
2. `tutorMessage` is called with
   `confusionCount: max(_consecutiveIncorrect, _consecutiveConfusionSignals)`,
   so the directive fires for either pathway.
3. Unit tests in `test/features/teaching/services/conversation_manager_test.dart`:
   - repeated free-text confusion ("I don't get it" → "I still don't
     understand") injects the directive on the second signal;
   - an understanding marker ("I understand now") resets the signal and the
     directive is no longer injected.
