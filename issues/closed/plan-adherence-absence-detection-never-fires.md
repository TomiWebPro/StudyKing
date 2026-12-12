# `PlanAdherenceOrchestrator.checkAdherence` can never detect absence — `AbsenceDeviation` is dead code

Status: claimed by opencode-agent at 2026-10-14T01:42:06Z
## Severity
High — the absence branch is unreachable, so students absent 3+ days never
get the absence deviation/regeneration prompt.

## Affected area
`lib/core/services/plan_adherence_orchestrator.dart:72-83`

## Description
`checkAdherence` detects absence with:

```dart
final studentIdService = StudentIdService();
final daysSinceLastActivity = studentIdService.getDaysSinceLastActivity();
if (daysSinceLastActivity >= 3) { ... return AbsenceDeviation(...); }
```

`StudentIdService()` is a **fresh, uninitialized** instance: its `_box` is
`null` until its own `init()` opens the Hive box, and
`_capturedDaysSinceLastActivity` is `null`. `getDaysSinceLastActivity()`
(`student_id_service.dart:64-71`) therefore falls through to
`getLastActivityAt()` (`:47-54`), which returns `null` because
`_box != null` is false, so it returns **-1**. `-1 >= 3` is never true and
the `AbsenceDeviation` branch (`:75-83`) is dead code.

The `studentId` parameter passed to `checkAdherence` is used correctly by
the low-adherence queries (`:85-88`) but is ignored for absence
detection — and `getDaysSinceLastActivity()` takes no student id anyway
(it reads the box's single `lastActivityAt`).

## Steps to reproduce
1. Record a last-activity timestamp 10 days ago (via
   `StudentIdService.updateLastActivity` on the real initialized service).
2. Call `await PlanAdherenceOrchestrator().checkAdherence('s1')`.

**Expected vs Actual**

- **Expected:** returns `AbsenceDeviation(daysSinceLastActivity: 10,
  requiresRegeneration: true, …)`.
- **Actual:** returns the no-deviation result (`message: ''`,
  `requiresRegeneration: false`) because `daysSinceLastActivity == -1`.

## Code analysis
- `lib/core/services/plan_adherence_orchestrator.dart:72` — constructs a
  new `StudentIdService()` instead of using an initialized/shared one.
- `lib/core/services/plan_adherence_orchestrator.dart:73` —
  `getDaysSinceLastActivity()` on the uninitialized instance.
- `lib/core/services/student_id_service.dart:64-71` — returns -1 when
  `_box` is null / no captured value.
- `lib/core/services/student_id_service.dart:47-54` — `getLastActivityAt`
  returns null when `_box` is null.
- Reachable from `engagement_scheduler.dart`, `mentor_context_builder.dart`,
  `planner_providers.dart`, `tutor_service.dart`, `dashboard_service.dart`.

## Suggested approach
Use the app's initialized `StudentIdService` (inject it via the
constructor / provider, mirroring how `_adherenceRepository` and
`_planRepository` are injected) instead of `StudentIdService()`, or call
`await studentIdService.init()` before reading. Add a test that seeds
`lastActivityAt` 3+ days ago on the injected service and asserts
`checkAdherence` returns an `AbsenceDeviation`.
