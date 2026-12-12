# Learning-method effectiveness is never recorded or used, so StudyKing cannot learn how this student learns best

Status: claimed by vision-solidifier-1795745415 at 2026-11-27T02:10:15Z (took over from opencode-vision-solidifier, stale)
## Vision ref
`agent_must_read.md` §7 ("The platform should deeply understand the student: …
what learning methods work best for them"), §86-88 ("Adaptive practice should be
a major component … optimize for retention and mastery"), and §32-36 (the tutor
adapts explanations to student understanding). Traced through
`dry-run-test/scenario_teacher_feedback_loop.md` Steps 1 and 5.

## Closeness
**FRAGILE.** The data model (`LearningPreference`), the analytics service
(`LearningMethodAnalyticsService`), the tutor-prompt learning-style hint
(`_buildLearningStyleHint`), the mentor context line, and the dashboard
`LearningInsightsCard` all exist. But the loop is open at both ends: nothing in
`lib/` ever calls the four `record*` methods, and nothing ever passes a
`LearningPreference` into `ConversationManager` or into `MentorContextBuilder`.
Every student therefore keeps the default empty preference forever
(`hasData == false`), the insights card never renders, and the tutor's
"this student learns best with visual / step-by-step" directive is dead code.
The capability is present on paper and absent in a real student's experience.

## Severity
Major — one of the four named pillars of "deeply understand the student"
(learning methods) has no feedback loop, so teaching style never adapts across
lessons no matter how much data the student generates.

## Affected area
Core analytics → Teaching and Mentor.
- `lib/core/services/learning_method_analytics_service.dart`
- `lib/features/teaching/services/tutor_service.dart`
- `lib/features/teaching/services/conversation_manager.dart`
- `lib/features/teaching/presentation/tutor_screen.dart`
- `lib/features/teaching/providers/teaching_providers.dart`
- `lib/features/mentor/services/mentor_service.dart`
- `lib/features/mentor/services/mentor_context_builder.dart`
- `lib/features/mentor/providers/mentor_providers.dart`

## Description
`LearningMethodAnalyticsService` exposes `recordBlockTypeEngagement`,
`recordSessionDuration`, `recordVisualPreference`, and
`recordSpacedRepetitionEffectiveness`, which together populate
`methodEffectivenessScores`, `preferredBlockType`,
`prefersVisualExplanations`, `spacedRepetitionEffectiveness`, and
`optimalSessionDurationMinutes` on the persisted `LearningPreference`.

A repository-wide search finds **zero call sites** for any of the four methods
outside the service and its unit test. The only readers are:
- dashboard `dashboardLearningInsightsProvider` → `LearningInsightsCard`
  (renders nothing while `hasData` is false),
- `MentorContextBuilder.buildContextPrompt` (only when a
  `learningAnalyticsService` is injected — `MentorService` never injects one),
- `prompts.tutorMessage` → `_buildLearningStyleHint` (only when
  `ConversationManager.learningPreferences` is non-null and has scores —
  `TutorService.startLesson` never passes one).

So the platform can measure accuracy, hours, mastery, and adherence, but it
never attributes those outcomes to the teaching method that produced them.

## Student impact
Two students with opposite effective styles get identical tutor prompts for
their entire course. The dashboard's "Learning style insights" section never
appears. The mentor cannot say "you retain more from visual explanations" or
"25-minute sessions work better for you", because it has no data. The student
must self-diagnose their own learning method, which the vision explicitly asks
the platform to do for them.

## Steps to reproduce
1. Start and finish a teaching lesson with several in-class exercises (any
   accuracy), optionally viewing the slide deck.
2. Open the dashboard → no "Learning style insights" card appears.
3. Inspect the next tutor system prompt → no "Learning style preferences"
   block, even after many lessons.
4. Ask the mentor "How do I learn best?" → it has no recorded method insight.
5. Read `LearningMethodAnalyticsService.getPreference(studentId)` → every
   `methodEffectivenessScores` map is empty and `getLearningInsights` always
   reports `hasData: false`.

**Expected per vision vs Actual in code**

- **Expected:** finishing lessons/practice records which method the student
  used (visual slides vs text, exercise block) together with the outcome
  (exercise accuracy); the persisted preference is loaded at the start of the
  next lesson and injected into the tutor/mentor prompt; the dashboard shows
  the resulting insights.
- **Actual:** no `record*` call exists; `TutorService.startLesson` constructs
  `ConversationManager` without `learningPreferences`; `MentorService` builds
  `MentorContextBuilder` without `learningAnalyticsService`; the dashboard
  card is permanently hidden.

## Code analysis (file:line)
- `lib/core/services/learning_method_analytics_service.dart:35,68,96,129` — the
  four recording methods, all uncalled from production code.
- `lib/core/services/learning_method_analytics_service.dart:161-176` —
  `getLearningInsights` always reports `hasData: false` because
  `methodEffectivenessScores` is never populated.
- `lib/features/teaching/services/conversation_manager.dart:110,206,427` —
  `learningPreferences` is accepted and forwarded to the prompt, but every
  production construction leaves it null.
- `lib/features/teaching/services/prompts/prompts.dart:106-111,155-173` —
  the learning-style hint only fires when `methodEffectivenessScores` is
  non-empty.
- `lib/features/teaching/services/tutor_service.dart:297-320` — manager
  construction omits `learningPreferences`.
- `lib/features/teaching/services/tutor_service.dart:489-512` — `endLesson`
  persists attempts, mastery, adherence, and prep, but never records
  learning-method effectiveness.
- `lib/features/mentor/services/mentor_service.dart:116-133` —
  `MentorContextBuilder` constructed without `learningAnalyticsService`.
- `lib/features/mentor/services/mentor_context_builder.dart:468-490` — insight
  block exists but is unreachable because the service is never injected.
- `lib/features/dashboard/presentation/widgets/learning_insights_card.dart:11-16`
  — card renders `SizedBox.shrink()` while `hasData` is false.
- `dry-run-test/scenario_teacher_feedback_loop.md` Steps 1 and 5 — already
  audited as `PARTIAL` because feedback is "logged but not fed back into lesson
  generation".

## Solidification criteria
- Finishing a tutoring lesson with at least one answered exercise records the
  session's method effectiveness (the visual-vs-text modality actually used and
  the exercise accuracy) into `LearningMethodAnalyticsService`, with failures
  logged, never thrown.
- Starting the next lesson loads the persisted `LearningPreference` and passes
  it to `ConversationManager`, so the tutor system prompt contains the
  learning-style hint once data exists.
- `MentorService` injects the analytics service into `MentorContextBuilder`, so
  the mentor prompt includes the learning-method insight after a lesson.
- After one recorded lesson, `getLearningInsights(...)['hasData']` is true and
  the dashboard card can render; a second lesson's different outcome moves the
  recorded score (true mean), proving the loop is live.
- Unit tests cover: preference injected at `startLesson`; recording when
  `endLesson` runs with exercises; no recording when no exercises; slides used
  flag marked from the tutor UI path; mentor context includes insights when the
  service is injected.
