# Fix assessed leftovers: analyzer warnings, planner DailyPlansSection overflow, scenario gaps triage, stale artifacts
Status: claimed by opencode at 2026-11-04T16:06:58Z
## Vision ref
`agent_must_read.md` engineering expectations (zero unresolved analysis warnings, production-quality across screen sizes) + `docs/vision_next_term.md` §5 finder doctrine (file verified gaps; steady-state filing is optional).

## Closeness
DRIFTING — tracked `issues/open/` is empty but `flutter analyze` reports 15 issues, `planner_screen_remaining_test.dart` has 3 reproducible failures from an unbounded-height `Expanded`, and 11 `dry-run-test/scenario_*.md` files still carry FAIL/PARTIAL steps with no corresponding open issues.

## Severity
Medium — no data loss, but analyzer noise hides real defects, planner overflow crashes layout tests, and scenario gaps are invisible to the fixer loop while `open/` stays empty.

## Affected area
- `lib/core/services/llm_agent/agent_loop.dart` (5× unnecessary_non_null_assertion)
- `lib/features/lessons/services/lesson_agent_service.dart` (2× unnecessary_non_null_assertion)
- `test/features/planner/presentation/widgets/study_plan_tab_test.dart` (3× unused_import)
- `test/integration/agentic_e2e/scenario_validation_unified_trace_test.dart` (4× unused_import + 1× library_private_types_in_public_api info)
- `lib/features/planner/presentation/widgets/daily_plans_section.dart` (Expanded in unbounded Column)
- `dry-run-test/scenario_*.md` (FAIL/PARTIAL steps with no open issues)
- `failures/` (32 stale golden diffs), `.tmp_test/` (stale Hive dirs)

## Description
Follow-up assessment found: (1) 15 `flutter analyze` issues, (2) 3 failing planner widget tests rooted in `DailyPlansSection` using `Expanded` + `ListView.builder` inside a `Column` that lives in a scrollable (unbounded height → RenderFlex overflow), (3) scenario FAIL/PARTIAL steps not triaged into `issues/open/`, (4) stale `failures/` + `.tmp_test/` artifacts.

## Student impact
Planner overflow is a real UI crash path (any plan with daily plans inside the scrollable study-plan tab). Analyzer noise slows every builder run. Untriaged scenario gaps mean first-run onboarding, missing-materials guidance, and offline/low-battery journeys stay weak with no work queued.

## Steps to reproduce
1. `flutter analyze` → 15 issues (list above).
2. `flutter test test/features/planner/presentation/planner_screen_remaining_test.dart` → 3 failures (adherence escalation styling, deviation regeneration banner, scheduled-lessons did-not-complete) with `RenderFlex children have non-zero flex but incoming height constraints are unbounded` pointing at `DailyPlansSection ← Column ← Padding ← _SingleChildViewport`.
3. `grep -c FAIL/PARTIAL dry-run-test/scenario_*.md` → non-zero with `ls issues/open/` empty.
4. `ls failures/ .tmp_test/ | wc -l` → stale artifacts present.

## Expected per vision vs Actual in code
- Expected: zero analyzer warnings; planner renders in scrollable without overflow; every verified scenario FAIL/PARTIAL maps to one `issues/open/*.md` (vision_next_term.md §3.2) or is explicitly closed as fixed; no stale artifacts.
- Actual: 15 analyzer issues; `DailyPlansSection.build` returns `Column[Text, SizedBox, Expanded[ListView]]` placed under `study_plan_tab.dart:465` inside a scrollable `Column`; scenario gaps live only in markdown; `failures/` + `.tmp_test/` accumulate.

## Code analysis (file:line)
- `lib/core/services/llm_agent/agent_loop.dart:72,187,247,410,425` — `_taskManager!` after `_taskManager != null` check; analyzer promotes via local null-check pattern but `!` on field access is flagged. Fix with local variable capture.
- `lib/features/lessons/services/lesson_agent_service.dart:55,85` — same `_taskManager!` pattern.
- `test/features/planner/presentation/widgets/study_plan_tab_test.dart:5,8,18` — unused imports (`topic_model.dart`, `topic_repository.dart`, `topic_repository_provider.dart`).
- `test/integration/agentic_e2e/scenario_validation_unified_trace_test.dart:33,45,51,52` — unused imports (`create_plan_tool.dart`, `create_practice_session_tool.dart`, `student_id_service.dart`, `app_localizations.dart`); `:159` info `library_private_types_in_public_api` on `buildTrace(List<_TraceStep>)`.
- `lib/features/planner/presentation/widgets/daily_plans_section.dart:28-51` — `Expanded(child: ListView.builder)` inside unbounded `Column`; parent `study_plan_tab.dart:453-471` is itself in a scrollable.
- `lib/features/planner/presentation/widgets/study_plan_tab.dart:465` — `DailyPlansSection` insertion point.

## Solidification criteria
- `flutter analyze` reports zero issues.
- `flutter test test/features/planner/presentation/planner_screen_remaining_test.dart` passes (or fails only for unrelated, documented reasons).
- Each verified scenario FAIL/PARTIAL either maps to a new `issues/open/<slug>.md` with `Status: open` or is documented as already-fixed with test evidence; `issues/open/` no longer silently empty while gaps exist.
- `failures/` + `.tmp_test/` cleaned (untracked artifacts removed; goldens untouched).
- Small diff commit for code+tests only; never commit `issues/open` or `closed`.
