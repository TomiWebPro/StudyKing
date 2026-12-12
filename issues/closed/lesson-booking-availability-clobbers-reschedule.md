# Lesson booking sheet clobbers reschedule time/duration with availability defaults
Status: claimed by opencode-fixer at 2026-10-13T21:06:03Z
## Severity
Medium-High — silently writes wrong time/duration when rescheduling a lesson

## Affected area
`lib/features/planner/presentation/widgets/lesson_booking_sheet.dart`
(`initState` `:62-70`, `_loadAvailability` `:74-100`); caller
`lib/features/mentor/presentation/widgets/scheduled_lessons_section.dart:153-173`

## Description
`initState` correctly honors `widget.initialDate` (the lesson's
`startTime`) and `widget.initialDuration` (the lesson's
`plannedDurationMinutes`) — these exist precisely so the reschedule sheet shows
the lesson's current values. But `initState` then calls `_loadAvailability()`,
which, whenever the student has saved availability settings, unconditionally
overwrites `_selectedTime` with `availability.preferredStartHour` and
`_durationMinutes` with `availability.defaultSessionDurationMinutes` (`:83-89`).

On the reschedule path the student therefore sees their *default* start hour and
duration instead of the lesson's actual scheduled time. If they tap Schedule
without manually re-picking, the confirm dialog shows a wrong "new time" and
`moveLesson` silently moves the lesson to the wrong time and duration.

Closed issue `lesson-booking-sheet-default-time-hour-24` fixed the hour-24
default and explicitly claims "the `widget.initialDate != null` path is
unaffected" — `_loadAvailability` does affect it.

## Steps to reproduce
1. Save availability settings (preferred start hour + default duration) in the
   mentor settings.
2. Schedule a lesson at a different time with a different duration.
3. Open that lesson's reschedule sheet.

**Expected vs Actual**

- **Expected:** the sheet shows the lesson's scheduled time and duration
  (availability defaults apply only when creating a *new* booking, i.e.
  `initialDate == null`).
- **Actual:** the sheet shows the availability defaults; confirming writes them
  to the lesson.

## Code analysis
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:62-70` —
  `initialDate`/`initialDuration` applied.
- `:74-100` — `_loadAvailability` overwrites both fields whenever
  `availability != null`, with no `widget.initialDate == null` guard.

## Suggested approach
Only apply availability defaults when `widget.initialDate == null` (new
booking): in `_loadAvailability`, skip the overwrite (or gate it on
`widget.initialDate == null && widget.initialDuration == null`).
