# Lesson booking sheet's default time becomes hour 24 between 23:00–23:59 (displays "12:00 PM"/"24:00")
Status: claimed by opencode-agent at 2026-10-12T04:43:38Z

## Severity
Low — only reachable in the last hour of the day, but the displayed time is wrong by 12 hours in 12-hour locales.

## Affected area
Planner — `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart` (`_LessonBookingSheetState` field initializer)

## Description
The default start time is initialized as "one hour from now" without modulo:

```dart
TimeOfDay _selectedTime = TimeOfDay(
  hour: DateTime.now().hour + 1,   // :39-41 — 24 when now.hour == 23
  minute: 0,
);
```

`TimeOfDay` requires `hour` in 0–23 (`TimeOfDay.hoursPerDay`, `lib/material/time.dart:73`), but its const constructor performs no validation, so `hour: 24` is accepted and propagates:

- **Display** (`:150` — `Text(_selectedTime.format(context))`): `formatTimeOfDay` (`flutter_localizations/lib/src/material_localizations.dart:205-229`) uses `timeOfDay.period` (`time.dart:92`: `hour < 12 ? am : pm` → hour 24 is **pm**) and `formatHour` (`:130-140`): 12-hour locales render `hourOfPeriod` (24 % 12 = 0 → "12") → **"12:00 PM"**; 24-hour locales render `HH` → **"24:00"**. Both are wrong — the actual time is midnight (00:00).
- **Scheduling** (`:248-256` — `_buildScheduledTime`): `DateTime(y, m, d, 24, 0)` normalizes to next-day 00:00, so the lesson is actually booked at midnight — contradicting the displayed "12:00 PM" (noon).
- **Time picker** (`:153-156` — `showTimePicker(initialTime: _selectedTime)`): the AM/PM toggle initializes to PM for a midnight time.

The `widget.initialDate != null` path (`:52-55`) is unaffected because it uses `TimeOfDay.fromDateTime`, which passes a valid hour.

## Steps to reproduce
1. Set the device clock to between 23:00 and 23:59.
2. Open the lesson booking sheet (schedule a lesson from the syllabus/roadmap).
3. Look at the "Time" row subtitle.

**Expected vs Actual**

- **Expected:** the default time displays as "12:00 AM" / "00:00" (one hour from now), and the scheduled `DateTime` matches the display.
- **Actual:** the subtitle shows "12:00 PM" (12-hour locales) or "24:00" (24-hour locales) while the lesson is booked at 00:00 the next day; the time picker opens with PM selected.

## Code analysis
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:39-42` — `TimeOfDay(hour: DateTime.now().hour + 1, minute: 0)`; hour is 24 when `now.hour == 23`.
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:150` — `_selectedTime.format(context)` rendered to the user.
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:153-156` — `showTimePicker(initialTime: _selectedTime)`.
- `lib/features/planner/presentation/widgets/lesson_booking_sheet.dart:248-256` — `_buildScheduledTime` builds the `DateTime` from the invalid hour (normalizes to next-day midnight).
- Flutter SDK: `packages/flutter/lib/src/material/time.dart:92` (`period`), `packages/flutter_localizations/lib/src/material_localizations.dart:130-140` (`formatHour`), `:205-229` (`formatTimeOfDay`).

## Suggested approach
Wrap with modulo: `TimeOfDay(hour: (DateTime.now().hour + 1) % TimeOfDay.hoursPerDay, minute: 0)` (or `% 24`). Add a widget test that pumps the sheet with a fake clock at 23:30 and asserts the displayed time is "12:00 AM"/"00:00" and that `_buildScheduledTime()` equals the expected next-midnight `DateTime`.
