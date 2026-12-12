# TutorService.startLesson never passes availableSyllabi to ConversationManager — syllabus switching during lessons is dead
Status: claimed by sk-solidifier at 2026-10-18T00:38:07Z (took over from sk-vision-solidifier, stale)
## Vision ref

`agent_must_read.md` §100:
> "The system should allow student to learn and track from multiple syllabi
> simultaneously. Lessons are for one syllabus. Student can dynamically switch
> syllabi."

`docs/vision_next_term.md` §2.1 (Scenario: "switch subject; reschedule class"):
> "List tools the agent *needed* vs tools it *had*."

`docs/vision_next_term.md` §3.1 (Tool/context audit):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects."

## Closeness: FRAGILE

The `ConversationManager` constructor (`conversation_manager.dart:73-104`) accepts an
`availableSyllabi` parameter (line 82, default `const []`) and uses it to power the
`SyllabusSwitchParser` at `conversation_manager.dart:189-213`. When `availableSyllabi` is
populated, the parser detects student utterances like "switch to my chemistry lessons"
and updates `_currentSyllabusId` / `_currentSyllabusTitle` (lines 197-207), enabling
in-lesson syllabus context switching.

However, `TutorService.startLesson()` (`tutor_service.dart:161-175`) constructs the
`ConversationManager` **without passing `availableSyllabi`** — the parameter is omitted,
so it defaults to `const []`. The `SyllabusSwitchParser.parse()` call at
`conversation_manager.dart:189` receives an empty `availableTitles` list, so it can
never match any syllabus switch intent. The syllabus-switching code path exists, is
tested in isolation, but is **dead in the teaching flow** — a student saying "switch to
physics" during a chemistry lesson gets no response.

`TutorService` already receives `subjectId` and `topicId` as parameters and has access
to `_database` (a `DatabaseService` that can resolve all of the student's syllabus goals).
The syllabus context is simply never fetched or forwarded.

We are getting closer on multi-syllabus vision (`MasteryGraphService`, `PersonalLearningPlanService`
support multiple subjects), but the teaching-mode wiring that would let a student switch
syllabi mid-lesson is completely unwired — the `availableSyllabi` parameter was built but
never populated by its only production caller.

## Severity

Major — multi-syllabus tracking is a core vision promise ("allow student to learn and
track from multiple syllabi simultaneously"), but syllabus switching during a live lesson
silently does nothing. A student cannot pivot from one syllabus to another mid-session.

## Affected area

- `lib/features/teaching/services/tutor_service.dart:161-175` — `startLesson()` creates
  `ConversationManager` without `availableSyllabi`; no syllabus-fetch call.
- `lib/features/teaching/services/conversation_manager.dart:82` —
  `availableSyllabi = const []` default.
- `lib/features/teaching/services/conversation_manager.dart:52` —
  `final List<SyllabusGoal> _availableSyllabi;` field.
- `lib/features/teaching/services/conversation_manager.dart:189-213` —
  `SyllabusSwitchParser.parse(content, availableTitles: _availableSyllabi.map(...))` always
  receives an empty list.
- `lib/core/data/database_service.dart` — `DatabaseService` exposes plan/syllabus
  resolution (e.g. `personalLearningPlanService`) that `TutorService` does not query for
  syllabi.

## Student impact

A student is in a Chemistry lesson and says "Actually, let's switch to my Physics
syllabus." The tutor responds as if the utterance were a normal message — it does not
recognise the syllabus-switch intent, does not update the syllabus context, and continues
the lesson in Chemistry. The student must exit the lesson, switch syllabi in the planner,
and start a new session — breaking the conversational teaching flow that vision §28
demands ("ask follow-up questions, interrupt explanations, request clarification").

## Steps to reproduce (real student journey)

1. Student has two subjects in their plan: IB Chemistry and IB Physics.
2. Student starts a Chemistry lesson (TutorService.startLesson with subjectId = chemistry).
3. During the lesson, student types: "Switch to my Physics syllabus."
4. `ConversationManager.sendMessage` at `conversation_manager.dart:189` calls
   `SyllabusSwitchParser.parse(content, availableTitles: [])` — the `availableTitles` list
   is empty because `TutorService` never passed `availableSyllabi`.
5. `SyllabusSwitchParser` returns `matched: false`; the tutor treats the message as a
   regular chat message and never switches syllabi.

## Expected per vision vs Actual

- **Expected:** `TutorService.startLesson` fetches all active `SyllabusGoal`s from the
  student's plan and passes them as `availableSyllabi` to `ConversationManager`. When the
  student says "switch to Physics," the `SyllabusSwitchParser` matches and the
  `ConversationManager` updates `_currentSyllabusId`, allowing syllabus-scoped lesson content.
- **Actual:** `tutor_service.dart:161-175` omits `availableSyllabi`. The parameter is
  always `const []` (`conversation_manager.dart:82`). `SyllabusSwitchParser` at line 189-191
  receives an empty `availableTitles` list and never matches.

## Code analysis

- `lib/features/teaching/services/tutor_service.dart:161-175` —
  ```dart
  final manager = ConversationManager(
    llmService: _llmService,
    modelId: _modelId,
    sessionId: sessionId,
    studentId: studentId,
    topicTitle: topicTitle,
    subjectId: subjectId,
    topicId: topicId,
    scheduledSessionId: scheduledSessionId,
    exerciseEvaluator: _exerciseEvaluator,
    persistenceRepo: _conversationRepository,
    clock: _clock,
    localeName: localeName,
    voiceService: _voiceService,
  );
  ```
  — **no `availableSyllabi` argument**.
- `lib/features/teaching/services/conversation_manager.dart:82` —
  `List<SyllabusGoal> availableSyllabi = const [],` — defaults to empty.
- `lib/features/teaching/services/conversation_manager.dart:98` —
  `_availableSyllabi = availableSyllabi,` — always empty in production.
- `lib/features/teaching/services/conversation_manager.dart:191` —
  `availableTitles: _availableSyllabi.map((g) => g.subjectTitle).toList(),` — empty list.
- `lib/features/teaching/services/conversation_manager.dart:202` —
  `_availableSyllabi.firstWhere(...)` — never matches any syllabus.

## Solidification criteria

A student with Chemistry and Physics in their plan starts a Chemistry lesson. Mid-lesson,
they say "switch to Physics" and the tutor acknowledges "Switching to Physics" and
continues with Physics content. `TutorService.startLesson` fetches the student's
`SyllabusGoal[]` from `DatabaseService` (or `PlannerService`) and passes it as
`availableSyllabi`. A widget test confirms that `SyllabusSwitchParser` receives a
non-empty `availableTitles` list when `TutorService` constructs the `ConversationManager`.
