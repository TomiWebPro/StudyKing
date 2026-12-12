# Plan generation always crashes in production — `PersonalLearningPlanService._l10n` is never provided

## Severity
Critical — every study-plan generation fails for every user; UI always shows "Failed to generate plan"

## Affected area
`lib/features/planner/services/personal_learning_plan_service.dart`; wiring sites: `lib/features/planner/services/planner_service.dart:78-82`, `lib/features/planner/providers/planner_providers.dart:21-28`, `lib/core/providers/app_providers.dart:59-64`, `lib/main.dart:215`, `lib/core/services/plan_adherence_orchestrator.dart:56`

## Description
`PersonalLearningPlanService._l10n` is `AppLocalizations?` (`:58`), set **only** via the constructor (`:82`), and the class has no `updateLocalization`. **No production wiring passes `l10n`:**

- `planner_service.dart:78-82` — default `planService` is `PersonalLearningPlanService(masteryService:…, advisor:…)` — no `l10n`
- `planner_providers.dart:21-28` (`plannerServiceProvider`) and `app_providers.dart:59-64` (`engagementPlannerServiceProvider`) construct `PlannerService(...)` without `planService`, so the default above applies
- `main.dart:215` — `plannerService: PlannerService()` — default again
- `plan_adherence_orchestrator.dart:56` — `_planService = planService ?? PersonalLearningPlanService()`; note `main.dart:213` passes `l10n: defaultL10n` to the *orchestrator* but the orchestrator never forwards it to its default plan service

Two helpers then assert non-null on the null `_l10n`:

- `_generateRecommendationReason` (`:937-940`): `planRecommendationReason(state.accuracy, state.reviewUrgency, l10n!)` — called from `_buildRecommendations` (`:489`) once per mastery state → throws whenever the student has ≥1 mastery state.
- `_generateFocus` (`:994-1001`): `planFocusLabel(…, l10n: l10n!)` twice — called from `_generateDailyPlans` (`:930`) for **every non-rest day** → throws on day 1 of **every** plan. Default `PlanGenerationConfig` has `includeRestDays: false` (`:41`) so no plan day is ever a rest day; even when rest days are enabled (orchestrator passes `restDayFrequency: 7`), days 1–6 are non-rest.

`_buildPlan` calls both without try/catch (`:191-196`, `:257-265`), so the `TypeError` propagates to `PlannerService.generatePlan`'s catch (`planner_service.dart:259-261`) → `Result.failure('Null check operator used on a null value')` → the provider sets `error: l10n.failedToGeneratePlan` (`planner_providers.dart:287-292`). Adherence-triggered regeneration via `PlanAdherenceOrchestrator` hits the same default service.

The same file already uses the correct pattern elsewhere — `_l10n?.planRequiredForDependent ?? '…'` (`:493`), `_l10n?.planRestAndReview ?? 'Rest and review'` (`:859`) — the three `l10n!` sites are the outliers. Unit tests mask the bug because they always inject `l10n:` (e.g. `test/features/planner/services/planner_service_generation_test.dart:58`).

## Steps to reproduce
1. Run the app (any locale), open the Study Plan tab.
2. Tap Generate (subject-based plan), or use multi-syllabus input, or wait for adherence-triggered regeneration.

**Expected vs Actual**

- **Expected:** a generated plan with localized recommendation reasons and per-day focus strings.
- **Actual:** generation always aborts with "Failed to generate plan" (`Null check operator used on a null value` in the log). Subject-based plans with mastery data crash at `:939`; syllabus-based plans and new-student plans crash at `:997`/`:999`.

## Code analysis
- `lib/features/planner/services/personal_learning_plan_service.dart:58, 82` — `final AppLocalizations? _l10n;` assigned only in the constructor.
- `lib/features/planner/services/personal_learning_plan_service.dart:939` — `l10n!` in `_generateRecommendationReason`; caller `:489`.
- `lib/features/planner/services/personal_learning_plan_service.dart:997, 999` — `l10n!` in `_generateFocus`; caller `:930` (`focus:` of every `DailyPlan`).
- `lib/features/planner/services/personal_learning_plan_service.dart:41` — `includeRestDays: false` default ⇒ every day is non-rest ⇒ `_generateFocus` always runs.
- `lib/features/planner/services/personal_learning_plan_service.dart:191-196, 257-265` — `_buildRecommendations` / `_generateDailyPlans` invoked outside any try/catch.
- `lib/features/planner/services/planner_service.dart:78-82` — default `planService` omits `l10n`; `:259-261` catches the resulting throw.
- `lib/features/planner/providers/planner_providers.dart:21-28` and `lib/core/providers/app_providers.dart:59-64` — `PlannerService` constructed without `planService`; `:287-292` maps the failure to `l10n.failedToGeneratePlan`.
- `lib/main.dart:213-215` — `PlanAdherenceOrchestrator(l10n: defaultL10n)` gets l10n but `PlannerService()` does not.
- `lib/core/services/plan_adherence_orchestrator.dart:56` — default `PersonalLearningPlanService()` without `l10n`.
- `lib/core/utils/study_utils.dart:14` — `defaultPlanDurationDays = 7`.
- Wiring precedent that works: `lib/core/providers/app_providers.dart:66-72` (`engagementSchedulerProvider` watches `l10nProvider` and passes it in).

## Suggested approach
Two complementary fixes: (1) pass `l10n` at all construction sites — have `plannerServiceProvider`/`engagementPlannerServiceProvider` watch `l10nProvider` and construct `PersonalLearningPlanService(..., l10n: l10n)`, and forward the orchestrator's `l10n` to its default plan service; (2) make the class locale-refreshable like `EngagementScheduler`/`StudyProgressTracker` (`updateLocalization(AppLocalizations)` wired into the existing `l10nProvider` listener at `app_providers.dart:66-93`) so plan regeneration after a locale switch is also correct. As a safety net, replace the three `l10n!` with the `_l10n?.key ?? 'fallback'` pattern already used at `:493`/`:859`. Add a regression test that constructs the service **without** `l10n` and asserts `generatePlan` returns success.
