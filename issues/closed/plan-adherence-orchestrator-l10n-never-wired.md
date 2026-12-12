# `PlanAdherenceOrchestrator` never receives `l10n` — adherence deviation messages always render in English

**Severity:** major
**Affected area:** Core services / Planner — `lib/core/services/plan_adherence_orchestrator.dart`; displayed via `lib/features/planner/presentation/widgets/adherence_banner.dart`
**Reported by:** codebase audit

## Description

`PlanAdherenceOrchestrator` has an optional `AppLocalizations? l10n` constructor parameter and stores it in `final AppLocalizations? _l10n;` (line 46). Its user-facing deviation messages use the `_l10n?.key ?? 'English fallback'` pattern (lines 70–72, 89–91, 99–101) with keys that exist in the generated localizations (`absenceDetectedBody`, `adherenceLowDaysAdjust`, `adherenceLowDaysRegenerate`).

However, **every one of the six construction sites omits the `l10n` argument**, so `_l10n` is always `null` and the English fallbacks are what users actually see — including es-locale users:

- `lib/main.dart:212` — `planOrchestrator: PlanAdherenceOrchestrator(),`
- `lib/core/providers/app_providers.dart:34` — `return PlanAdherenceOrchestrator();`
- `lib/features/planner/services/planner_service.dart:85` — `planOrchestrator = planOrchestrator ?? PlanAdherenceOrchestrator(),`
- `lib/features/practice/presentation/screens/practice_session_screen.dart:531` — `final planOrchestrator = PlanAdherenceOrchestrator();`
- `lib/features/dashboard/services/dashboard_service.dart:47` — `_planOrchestrator = planOrchestrator ?? PlanAdherenceOrchestrator(),`
- `lib/features/teaching/services/tutor_service.dart:91` — `_planOrchestrator = planOrchestrator ?? PlanAdherenceOrchestrator(),`

The messages reach the UI: `adherence_banner.dart:46` renders `deviation.message` on the Planner screen, and `checkAdherence` is also consumed by `engagement_scheduler.dart:368`, `mentor_context_builder.dart:262`, `planner_providers.dart:254`, and `tutor_service.dart:398`.

## Steps to reproduce

1. Set the app language to Español (Profile → language).
2. Either stay absent from the app for 3+ days (absence deviation) or record 3+ consecutive low-adherence days.
3. Open the Planner screen and observe the adherence/absence banner.

**Expected vs Actual**

- **Expected:** the banner shows the localized message via `l10n.absenceDetectedBody(n)` / `l10n.adherenceLowDaysAdjust(n)` / `l10n.adherenceLowDaysRegenerate(n)`.
- **Actual:** the banner always shows the English fallback text (e.g. `"You haven't used StudyKing in 3 days. How would you like to proceed?"`), regardless of locale.

## Code analysis

- `lib/core/services/plan_adherence_orchestrator.dart:46` — `final AppLocalizations? _l10n;` (never non-null in production).
- `lib/core/services/plan_adherence_orchestrator.dart:48-57` — constructor accepts `AppLocalizations? l10n` but no caller passes it.
- `lib/core/services/plan_adherence_orchestrator.dart:69-72` — `message: _l10n?.absenceDetectedBody(daysSinceLastActivity) ?? 'You haven\'t used StudyKing in $daysSinceLastActivity days. ...'`.
- `lib/core/services/plan_adherence_orchestrator.dart:88-91` — `_l10n?.adherenceLowDaysAdjust(lowDays) ?? 'You have had $lowDays consecutive days of low adherence. ...'`.
- `lib/core/services/plan_adherence_orchestrator.dart:98-101` — `_l10n?.adherenceLowDaysRegenerate(lowDays) ?? '... Would you like to regenerate your plan with adjusted targets?'`.
- `lib/l10n/generated/app_localizations.dart:5703,5709,6489` — the localized getters exist and are implemented in both `app_localizations_en.dart` and `app_localizations_es.dart`.

## Suggested approach

1. Pass `l10n` at every construction site. Because `AppLocalizations` needs a `BuildContext`, the cleanest fix is to drop the constructor field and instead pass `AppLocalizations` into `checkAdherence(...)` (or a small message-builder callback) from the call sites that already have a context/provider (e.g. `planner_providers.dart:254` reads it via `AppLocalizations.of(context)` or a `ref.watch`); alternatively make the field non-final and add an `updateLocalization(AppLocalizations)` method wired to `localeProvider` like `study_progress_tracker.dart` / `engagement_scheduler.dart` / `notification_service.dart` already do.
2. Add a test asserting `checkAdherence` returns the Spanish message when an es `AppLocalizations` is supplied.
