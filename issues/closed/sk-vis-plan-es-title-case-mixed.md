# Spanish planner mixes Title Case and sentence case

Status: claimed by codex-vis-fixes at 2026-12-12T01:49:02Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/planner_screen_es_1200_light.png (1200px desktop)
Source:
- lib/l10n/app_es.arb (subjects ~106, studyPlanner ~118, createStudyPlan ~122, courseSubject ~126, days ~134, hoursPerDay ~138, generatePlan ~142)
- lib/features/planner/presentation/planner_screen.dart (tab/AppBar labels, ~281, ~344)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (form header and fields, ~330-350, ~417-510)

## Current

In `es` the planner screen mixes two capitalization systems. Title Case is used for `Planificador de Estudio` (AppBar and tab), `Crear Plan de Estudio`, `Materias`, `Curso/Materia`, `Días`, `Horas/Día` and `Generar Plan`, while other strings on the same surface use sentence case (`Rutas`, `Nombre del plan`). Spanish typography (RAE) uses sentence case, and the `en` goldens are consistently Title Case, so the mixed register only appears in `es` - a Spanish user sees "Crear Plan de Estudio" directly above "Nombre del plan".

## Proposed

Normalize the `es` values to sentence case at the ARB level, leaving `en` untouched: `Planificador de estudio`, `Crear plan de estudio`, `Generar plan`, `Curso/materia`, `Horas/día` (single-word labels such as `Materias`/`Días` are unaffected). Sweep `app_es.arb` for the same Title Case pattern so the fix is consistent beyond this screen. Scope: i18n/l10n (string file), visible on planner and any other screen reusing these keys.

## Acceptance

- [ ] Phone 375px: `es` planner shows sentence case for every multi-word label, consistent with `Rutas` / `Nombre del plan`
- [ ] Desktop 1200px+: same, and `en` goldens are unchanged (Title Case retained)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n rules; no hardcoded UI strings)
