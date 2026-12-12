# MentorContextBuilder.currentSyllabusContext is computed but never injected into the mentor system prompt

Status: claimed by sk-solidifier at 2026-10-16T05:17:05Z (took over from sk-vision, stale)
## Vision ref

`agent_must_read.md`:
> "The system should allow student to learn and track from multiple syllabi
> simultaneously."

> "This assistant should feel like a persistent mentor that understands the
> student's history, habits, preferences, and academic goals."

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually
> injects (gap → context-enrichment issue)."

`issues/closed/multi-syllabus-dashboard-mentor-integration.md` (suggested
approach, point 3):
> "Add syllabus awareness to mentor context builder — Include a
> `currentSyllabusContext` field that identifies which syllabus the student seems
> to be discussing (based on recent activity or explicit mention)."

## Closeness: DRIFTING

The `MentorContextBuilder` was supposed to expose a `currentSyllabusContext`
field identifying the syllabus the student is currently discussing, and inject it
into the system prompt so the mentor LLM can track syllabus context across a
conversation. The getter was added at `mentor_context_builder.dart:35` and its
value is set by `_buildSyllabusContext` (`mentor_context_builder.dart:247-255`),
which is called from `buildContextPrompt()` at line 71 — but the value is
**never written to the output `buffer`**. No production code in
`mentor_service.dart` or `mentor_screen.dart` ever reads
`currentSyllabusContext`. It is tested in isolation
(`mentor_context_builder_test.dart:591,614`) but is **effectively dead code**:
the mentor's system prompt receives a flat list of all active syllabus titles
(lines 92–97) but never the structured `currentSyllabusContext` string that was
designed to help the LLM disambiguate which syllabus a student utterance refers
to.

Getting closer on multi-syllabus dashboard support (per-subject breakdown cards
were added per the closed integration issue), but the mentor-side wiring that the
same closed issue explicitly asked for was left half-done: the field exists but
is never consumed.

## Severity

Major — the mentor cannot scope its responses to the syllabus the student is
discussing, producing ambiguous or wrong answers when multiple syllabi are
active.

## Affected area

- `lib/features/mentor/services/mentor_context_builder.dart:35` —
  `String get currentSyllabusContext => _currentSyllabusContext;`
- `lib/features/mentor/services/mentor_context_builder.dart:247-255` —
  `_buildSyllabusContext` sets `_currentSyllabusContext` but never appends it to
  the `buffer` returned by `buildContextPrompt()` (lines 52–220).
- `lib/features/mentor/services/mentor_service.dart` — never reads
  `currentSyllabusContext`; the agent-path system prompt at lines 178–183
  includes `_contextBuilder.buildContextPrompt()` result but that result omits
  the current-syllabus context.
- `test/features/mentor/services/mentor_context_builder_test.dart:591,614` —
  tests assert the getter works but no integration test verifies it reaches the
  prompt.

## Student impact

A student with two active syllabi — Math and Chemistry — opens the mentor chat
and says "what are my weak topics?" The mentor context prompt lists "Active
syllabi: Math, Chemistry" (lines 92–97) but contains no indication of which
syllabus the student is asking about. The mentor cannot disambiguate and either
returns a mixed result across both subjects or asks a clarifying question,
breaking the flow. When the student later says "explain quadratic equations,"
the mentor has no tracked "current syllabus" to anchor the discussion to.

## Steps to reproduce

1. Student has two syllabi in their plan (e.g. Math and Chemistry).
2. Open mentor chat and type: "What are my weak topics?"
3. Observe: the context prompt includes a flat list of syllabus titles
   (`mentorContextSyllabusGoals` at `mentor_context_builder.dart:92-97`) but
   **never** includes `currentSyllabusContext` — the structured per-syllabus
   context string that line 35 exposes. The mentor LLM has no signal about
   which syllabus the student means.
4. Confirm in code: `grep -rn "currentSyllabusContext" lib/` shows zero reads in
   production code (only the getter definition at line 35 and the setter at
   line 253; no call sites in `mentor_service.dart` or `mentor_screen.dart`).

## Expected per vision vs Actual

- **Expected:** `buildContextPrompt()` includes `currentSyllabusContext` in its
  output buffer so the mentor LLM receives a structured "current syllabus"
  context line. The value is populated based on which syllabus the student most
  recently discussed or the most active one, enabling syllabus-scoped agent
  tool calls (e.g. `GetWeakTopicsTool` with `subjectId`).
- **Actual:** `_buildSyllabusContext` (`mentor_context_builder.dart:247-255`)
  sets `_currentSyllabusContext` but the getter is never read by
  `buildContextPrompt()` or any downstream consumer. The prompt only includes
  the raw count and title list of syllabus goals (`mentor_context_builder.dart:92-97`).
  `currentSyllabusContext` is dead code in production.

## Code analysis

- `lib/features/mentor/services/mentor_context_builder.dart:35` —
  `String get currentSyllabusContext => _currentSyllabusContext;` — getter exists.
- `lib/features/mentor/services/mentor_context_builder.dart:71` —
  `_buildSyllabusContext(syllabusGoals, l10n);` is called, which sets the field.
- `lib/features/mentor/services/mentor_context_builder.dart:92-97` — the only
  syllabus info actually included in the `buffer` is the count and individual
  titles via `mentorContextSyllabusGoals` and `mentorContextActiveSyllabus`.
- `lib/features/mentor/services/mentor_context_builder.dart:247-255` —
  `_buildSyllabusContext` sets `_currentSyllabusContext` to either an empty
  string or `'Syllabus goals: $titles'`; never appends to `buffer`.
- `lib/features/mentor/services/mentor_service.dart:177-183` — the agent-path
  system prompt is built from `_contextBuilder.buildContextPrompt().data` which
  omits `currentSyllabusContext`.
- `lib/features/mentor/services/mentor_service.dart:210-215` — the fallback
  (non-agent) path uses `_contextBuilder.buildContextPrompt().data` similarly.
- `test/features/mentor/services/mentor_context_builder_test.dart:591` —
  `expect(builder.currentSyllabusContext, contains('Math'));` — tests the getter
  in isolation but no test asserts it appears in `buildContextPrompt()` output.
- `issues/closed/multi-syllabus-dashboard-mentor-integration.md:43` —
  the closed issue explicitly requested `currentSyllabusContext` be added to
  mentor context; the getter was added but never wired in.

## Solidification criteria

When a student with multiple syllabi says "what are my weak topics?", the mentor
context prompt includes a `currentSyllabusContext` line identifying the active
syllabus (or noting ambiguity when the student has not specified one).
`buildContextPrompt()` appends `_currentSyllabusContext` to its output buffer.
A unit test asserts that `buildContextPrompt()` output contains the syllabus
context string when `SyllabusGoal`s are present. The mentor agent can then scope
tool calls (e.g. `GetWeakTopicsTool` with `subjectId`) based on the injected
context.
