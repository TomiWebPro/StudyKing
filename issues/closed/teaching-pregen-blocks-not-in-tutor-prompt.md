# Pre-built lesson blocks are loaded but never injected into the tutor LLM prompt — live lessons still synthesise content from scratch
Status: claimed by builder at 2026-10-20T20:07:34Z
## Vision ref

`docs/vision_next_term.md` §4.1 (Principle):
> "Lesson pre-generation (blocks, examples, exercises, homework, recap scaffolds)
> ahead of each scheduled lesson."

`docs/vision_next_term.md` §4.3:
> "Live lessons consume pre-built plans, blocks, variants, and knowledge — not
> raw reasoning from scratch. Live tasks stay lean: conversational delivery,
> adaptive explanation, answer review, encouragement — reading pre-built
> artefacts, not synthesising the course from zero."

`docs/vision_next_term.md` §4.4 (acceptance):
> "With budgets at defaults, a week of simulated off-periods shows prep tokens
> > live tokens in `LlmUsageMeter` aggregates (test proves the ratio)."

`agent_must_read.md` §33-45 (Teaching Mode):
> "teach concepts interactively, explain ideas step-by-step, provide
> examples, assign exercises and homework during and after class."

## Closeness assessment

DRIFTING — The off-period lesson pre-generation pipeline is now wired end to end:
`PlannerService.scheduleLesson()` pre-generates lessons and stores
`lessonReady`/`lessonIds` on the `Session`, and `TutorService.startLesson()`
now LOADING those blocks (tutor_service.dart:337-388) instead of discarding
them — resolving the previously-closed `teaching-startlesson-discards-
pregenerated-lessons`. However, the loaded blocks are consumed **only by the
TutorScreen UI** (slides view, progress bar), never by the tutor LLM itself.
`ConversationManager.tutorMessage()` (prompts.dart:51-101) builds the system
prompt from topic title + phase + pace + learning-style hints + feedbackContext
+ confusion directive + masteryContext — there is **no lesson-block parameter**
and the `LessonPlan`/`LessonBlock` content is never serialised into the prompt.
The LLM therefore tutors from topic+phase+mastery alone, synthesising examples,
analogies and explanations from scratch on every turn. This directly contradicts
§4.3 ("reading pre-built artefacts, not synthesising the course from zero") and
inverts §4.4 (the prep tokens spent pre-generating blocks produce no live
savings because the LLM ignores them). Two independent dry-run scenario audits
still flag this as a hard "NO":

- dry-run-test/scenario_teacher_feedback_loop.md:49
  "Current lesson block type and content | NO | No context builder for active
  lesson blocks in teaching mode."
- dry-run-test/scenario_confused_student_fractions.md:46
  "Current lesson block type being delivered | NO | No context builder for
  active lesson blocks."

The 2026-10-20 "teaching mode AgentLoop bypass fix" commit added tool-calling
(`explain_differently`, `suggest_practice`) live during lessons but did **not**
inject the pre-built blocks; the context-audit tables above were left at NO,
confirming this is unaddressed.

This is a distinct gap from the closed
`teaching-startlesson-discards-pregenerated-lessons`: that issue was about
`startLesson` mechanically *discarding/not loading* pre-generated lessons; this
issue is about the LLM *prompt* never consuming the (now-loaded) block content
even though it is available on `TutorService._currentLessonBlocks` /
`ConversationManager.lessonPlan`.

## Severity

Major — undermines the core "preparation dominates tokens" thesis (§4.4):
off-period prep spends tokens pre-generating lesson blocks (examples,
exercises, homework, recap scaffolds) that the live tutor never reads, so the
LLM regenerates equivalent content on the fly during the lesson. Pre-built
content is silently wasted, live tokens rise, and a student asking "explain
the example from my lesson" gets a fresh (possibly divergent) generation
rather than the pre-built material.

## Affected area

- `lib/features/teaching/services/prompts/prompts.dart:51-101` —
  `tutorMessage()` has no `lessonBlocks`/`lessonPlan` parameter; only
  `masteryContext` is injected (line 60, 96-97).
- `lib/features/teaching/services/conversation_manager.dart:114` —
  `LessonPlan? lessonPlan` field is set (lines 238, 239) and persisted
  (line 737) but never read in `tutorMessage` prompt construction
  (lines 326-336).
- `lib/features/teaching/services/conversation_manager.dart:86` —
  only `masteryContext` is exposed as injectable context; there is no
  lesson-block context field.
- `lib/features/teaching/services/tutor_service.dart:73,344,385` —
  `_currentLessonBlocks` is populated with pre-generated `LessonBlock`s
  (content + type + chapter/section titles, lesson_block_model.dart:17-31)
  but is never passed to the manager for prompt injection (only UI reads it,
  tutor_screen.dart:857,911,927).
- `lib/features/teaching/services/tutor_service.dart:327` —
  `_injectMasteryContext()` injects weak topics + recent lessons; no
  sibling `_injectLessonBlocks()`.
- `lib/features/teaching/services/prompts/prompts.dart:39-49` —
  `lessonPlan()` prompt is only used to *generate* a fresh plan, not to
  feed an existing plan's block content into the live-tutor prompt.
- `dry-run-test/scenario_teacher_feedback_loop.md:49`,
  `dry-run-test/scenario_confused_student_fractions.md:46` — context-audit
  tables still record "NO" for current lesson block type/content.

## Description

1. The planner pre-generates a lesson during off-periods via
   `LessonAgentService.generateLesson()` and stores the resulting `Lesson`
   with rich `LessonBlock`s (text, example, visual, analogy, exercise, quiz)
   into `LessonRepository` (`planner_service.dart:620-633`).
2. `TutorService.startLesson()` now loads the pre-generated lesson and stores
   its blocks on `_currentLessonBlocks` (`tutor_service.dart:337-388`) and on
   `ConversationManager.lessonPlan` (`conversation_manager.dart:238`). — so the
   "discard" gap is closed.
3. Those blocks are surfaced to the UI: the TutorScreen shows a slides view
   (`tutor_screen.dart:927`) and a `LessonProgressBar` driven by
   `_lessonPlan` (`tutor_screen.dart:917`).
4. Yet when the tutor LLM is prompted for each live turn, `sendMessage`
   (`conversation_manager.dart:326`) calls `_prompts.tutorMessage(...)` with
   `masteryContext` only — the block `type`, `content`, `chapterTitle` and
   `sectionTitle` are never serialised into the system prompt.
5. The LLM therefore never "reads" the pre-built examples/exercises it is meant
   to consume; it synthesises teaching content from the topic title + phase +
   pace each turn, diverging from the pre-built plan and spending live tokens
   that the off-period prep was meant to eliminate.

## Student impact

A student schedules a lesson on "Chemical Bonding." Off-period prep spends
tokens generating a lesson with a worked example, a pizza-analogy block, and
three practice exercises. When the lesson starts, the tutor sees only
"Chemical Bonding" + "teaching phase" in its prompt — not the pre-built
example/analogy/exercises. The tutor hallucinates its own example from
scratch, may contradict the pre-built plan, and the off-period prep spend is
wasted. If the student says "show me the example from my lesson," the tutor
cannot cite its own pre-built content because it never received it.

## Steps to reproduce

1. Student schedules a lesson via the planner on a topic with available
   off-period prep budget; `PlannerService.scheduleLesson()` pre-generates a
   `Lesson` with `LessonBlock`s and sets `session.lessonReady=true`,
   `session.lessonIds=[<id>]` (`planner_service.dart:620-633`).
2. Student taps "Start tutoring"; `TutorService.startLesson()` loads the
   pre-generated lesson into `_currentLessonBlocks` (tutor_service.dart:344).
3. Student asks a question mid-lesson. `ConversationManager.sendMessage`
   (`conversation_manager.dart:326`) builds the prompt via `tutorMessage()`.
4. Inspect the system prompt: it contains topic title, phase, pace,
   learning-style hints, feedback context, confusion directive, and
   masteryContext — but **no lesson-block content/type/section**.
5. The LLM generates teaching content (examples, analogies) from scratch
   rather than echoing/consuming the pre-built blocks.

## Expected per vision vs Actual in code

- **Expected (§4.3):** The live tutor prompt consumes the pre-built lesson
  blocks — e.g. an injected "Current lesson plan" section listing block type +
  content/title per section ("Section: Worked Example — [content]...;
  Section: Practice — 3 questions...") so the LLM reads pre-built artefacts
  instead of synthesising from zero, and prep tokens reduce live tokens.
- **Actual:** `tutorMessage()` (prompts.dart:51-101) has no lesson-blocks
  parameter; `ConversationManager.lessonPlan` (line 114) is stored and
  persisted (line 737) but never read into the prompt (lines 326-336). Only
  `masteryContext` is injected.

## Solidification criteria

1. Add a `lessonPlanContext`/`lessonBlocksContext` parameter to
   `ConversationPromptSet.tutorMessage()` and a sibling injection in
   `TutorService.startLesson` (next to `_injectMasteryContext`) that serialises
   the active `LessonBlock`s' type + short content/title into the tutor system
   prompt as a bounded "Current lesson plan" section (capped to avoid prompt
   bloat), re-using the existing `_maxRecentMistakes`-style cap pattern.
2. The LLM-facing line must be invariant English per AGENTS.md i18n rules
   (prompts/tutor notes).
3. A unit test on `tutorMessage()` asserts the injected prompt string contains
   a block type label / section title when a `LessonPlan` is supplied, and is
   empty when none is supplied.
4. A service/widget test asserts the lesson-plan LLM call is skipped (no
   `teaching_lesson_plan` token spend) when a pre-generated lesson is loaded
   AND its blocks reach the tutor prompt (preparation-dominated token ratio,
   §4.4).
5. Dry-run scenario context-audit tables in
   `scenario_teacher_feedback_loop.md:49` and
   `scenario_confused_student_fractions.md:46` flip from "NO" to "YES" with
   the injecting code location cited.
