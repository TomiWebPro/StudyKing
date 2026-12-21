# Focus Mode Feature

## Overview

Focus Mode offers a Pomodoro-style timer and inline question practice from the subject library. The two are mutually exclusive: inline practice runs without the timer, and the timer's Start button is only reachable while no practice is active. It supports multiple session types (spaced repetition, weak area attack, quick practice, free focus) and tracks session history, daily/weekly stats, and mastery changes.

## Key Files

| Layer | Files |
|---|---|
| Services | `FocusPracticeService` |
| Repositories | `FocusSessionRepository`, `StudyTimerService` (from sessions feature) |
| Models | `FocusSession`, `TopicPerformance`, `FocusSessionType` |
| Screens | `FocusTimerScreen` |
| Widgets | `FocusTimerWidget`, `InlinePracticeWidget`, `SessionSummaryCard` |
| Providers | `focusPracticeServiceProvider`, `focusSessionRepositoryProvider`, `studyTimerServiceProvider` |

## Core Services

### FocusPracticeService

Manages question selection for focus-mode practice:

- `getDueQuestions(studentId, subjectIds, limit)` — Get questions due for spaced repetition review, prioritizing weak topics
- `getWeakAreaQuestions(studentId, subjectIds, limit)` — Get questions from topics with accuracy below 70% (the shared `MasteryStateRepository.weakTopicAccuracyThreshold`, also used by the mastery snapshot)
- `getQuestionsForSessionType(sessionType, studentId, subjectIds, limit)` — Route to the appropriate question-fetching strategy based on session type

Inline practice session lifecycle is owned by `FocusTimerScreen`: it runs
`InlinePracticeWidget` and persists a `FocusSession` (with the real elapsed
practice window) via `FocusSessionRepository` on completion (#1794).

### StudyTimerService (from sessions feature)

Handles the actual timer logic: start, pause, resume, complete, cancel. Manages elapsed time, daily cap enforcement, and mid-session cap checks.

## Key Models

| Model | Purpose |
|---|---|
| `FocusSession` | A completed inline practice session with questions answered, accuracy, mastery changes, and per-topic breakdown |
| `TopicPerformance` | Per-topic accuracy and mastery delta within a focus session |
| `FocusSessionType` | Enum: `quickPractice`, `spacedRepetition`, `weakAreaAttack`, `freeFocus` |

## Focus Timer Workflow

1. User enters `FocusTimerScreen` and sees a mode toggle (Study Hub vs Timer Only)
2. In **Study Hub** mode, the user selects a session type, question count, and subject
3. In **Timer Only** mode, the user sets a duration and optionally picks a subject
4. User taps start — `StudyTimerService.startSession()` creates a timed session
5. During the session, the timer counts down with pause/resume support
6. A circular progress indicator shows elapsed time with a pulsing animation
7. Inline practice and the timer are exclusive: practice started from the Study Hub runs without a timer (the Start button lives in the Timer view, which is hidden while practice is active), and the mode toggle is disabled whenever switching cannot take effect (active session, break, or inline practice)
8. On completion, a break timer starts (configurable duration from settings)
9. Adherence is recorded via `PlanAdherenceOrchestrator`, and badges are checked
10. Mid-session, the daily cap is checked and the user is warned if exceeded

## Session Tracking

- All focus sessions (with inline practice) are saved as `FocusSession` objects in a dedicated Hive box
- Sessions started by the timer are saved as `Session` objects in the core session repository
- `FocusSessionRepository` stores JSON-serialized focus sessions with full topic breakdown and mastery changes
- `SessionSummaryCard` displays today's stats (duration, completed/total sessions), weekly duration, and recent session history

## Inline Practice Feature

- Accessible from the Study Hub view or via `InlinePracticeWidget`
- Runs without the focus timer: the two modes are mutually exclusive, so no timer keeps running during practice
- Questions are loaded based on the selected `FocusSessionType`:
  - **Quick Practice** — Random questions from selected subjects
  - **Spaced Repetition** — Questions due for review, prioritized by weak topics
  - **Weak Area Attack** — Questions from topics below 70% accuracy (shared weak-topic threshold, see above)
  - **Free Focus** — Same as spaced repetition, without question tracking
- Each question shows a validation/feedback step, then a confidence selector
- On completion, a summary is shown with per-topic accuracy breakdown
- Mastery changes are captured by comparing before/after weak topic accuracies
