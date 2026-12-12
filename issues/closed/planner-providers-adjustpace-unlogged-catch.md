# Unlogged catch in `PlannerNotifier.adjustPace` — error state set, exception never logged

**Severity:** minor
**Affected area:** Planner — `lib/features/planner/providers/planner_providers.dart` (`adjustPace`)
**Reported by:** codebase audit

## Description

AGENTS.md error-handling conventions state: "Empty `catch (_) {}` blocks are forbidden. **Every catch must log the error with a descriptive message**." `PlannerNotifier.adjustPace` catches any exception from `PlannerService.adjustPace` and only sets `state.error` — the exception and its stack trace are discarded, so a failed pace adjustment (e.g. plan repository write error, invalid target) is undiagnosable from logs. The class already declares `static final Logger _logger = const Logger('PlannerNotifier')` (line 103) and uses it in sibling methods.

This location is disjoint from previously filed issues: closed `silent-catch-blocks-missing-logger.md` covered `planner_providers.dart` lines 236–237 (`getMissedLessons`) and 245–246 (`dismissAllMissed`) only; open `unlogged-catch-blocks-widget-layer.md` does not list `planner_providers.dart` at all.

## Steps to reproduce

Not applicable — visible via source inspection. Behavioral impact: make `PlannerService.adjustPace` throw (e.g. corrupt the plan box, or pass a non-positive target that fails validation downstream) and observe that the UI shows the `failedToAdjustPlan` error while no log record is emitted.

## Expected vs Actual

- **Expected:** the catch logs the exception (`_logger.w('Failed to adjust plan pace', e)`) before setting the error state.
- **Actual:** the exception is swallowed into `state.error` (a localized string) and never logged.

## Code analysis

- `lib/features/planner/providers/planner_providers.dart:645-651` — `adjustPace`:
  ```dart
  Future<void> adjustPace(double newTargetMinutesPerDay, AppLocalizations l10n) async {
    try {
      await _service.adjustPace(newTargetMinutesPerDay);
      await loadExistingPlan();
      state = state.copyWith(successMessage: l10n.planAdjusted);
    } catch (e) {
      state = state.copyWith(error: l10n.failedToAdjustPlan);   // line 650 — no logging
    }
  }
  ```
- `lib/features/planner/providers/planner_providers.dart:103` — `static final Logger _logger = const Logger('PlannerNotifier');` is available at class level.

## Suggested approach

1. Add `_logger.w('Failed to adjust plan pace', e);` as the first statement of the catch at line 650 (use `.e()` only if this is deemed unexpected-crash territory; `.w()` fits the "caught exception in expected error path" convention).
2. Verify with `flutter analyze` (must stay clean) and existing planner provider tests.
