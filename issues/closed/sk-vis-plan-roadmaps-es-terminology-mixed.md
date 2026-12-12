# Spanish Roadmaps tab mixes "Rutas" and "roadmap" for the same feature

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: plan
Screenshots:
- build/screenshots/20261212-024849-8a9285ac/planner_roadmaps_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-024849-8a9285ac/planner_roadmaps_es_375_light.png (375px phone, es)
- build/screenshots/20261212-024849-8a9285ac/planner_roadmaps_en_1200_light.png (1200px desktop, en, reference)
Source:
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (createRoadmap ~line 41, noRoadmapsYet ~line 64)
- lib/features/planner/presentation/planner_screen.dart (Tab label ~line 372)
- lib/l10n/app_es.arb (roadmapsTab line 10, roadmaps line 3474, createRoadmap line 3478, myRoadmaps line 3494, noRoadmapsYet line 3519, activeRoadmaps line 3628, completedRoadmaps line 3632)

## Current
The Spanish tab is labelled "Rutas" (phone) / "Rutas de aprendizaje" (wider), but the body of that same tab says "Crear roadmap", "Aún no hay roadmaps", "Mis roadmaps", "Roadmaps activos" and "Roadmaps completados" — an untranslated English loanword interleaved with Spanish in one viewport. The English render is internally consistent ("Roadmaps" everywhere). A Spanish user sees the feature named two different ways, and the untranslated word makes the UI feel half-localized.

## Proposed
Pick one term and use it across the ES ARB (keep the EN strings unchanged): either fully Spanish "ruta de aprendizaje" — `createRoadmap`: "Crear ruta", `myRoadmaps`: "Mis rutas", `noRoadmapsYet`: "Aún no hay rutas", `activeRoadmaps`: "Rutas activas", `completedRoadmaps`: "Rutas completadas", `generateRoadmap`: "Generar ruta" — or deliberately adopt the anglicism and rename the tab to "Roadmaps". Keep `roadmapGoalHint` ("p. ej., Quiero aprender Python en 90 días") as is. Copy-only change in `lib/l10n/app_es.arb` + regenerated localizations; no widget changes expected.

## Acceptance
- [ ] Phone 375px es: tab label and every string in the Roadmaps body use one consistent term; no mixed "Rutas"/"roadmap" within the screen.
- [ ] Desktop 1200px+ es: same, and the EN renders are unchanged.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (i18n rules, ARB updates regenerated via gen-l10n)
