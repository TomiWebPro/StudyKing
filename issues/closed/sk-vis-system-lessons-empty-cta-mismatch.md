# Lessons empty state tells the user to use Planner but only offers AI Tutoring

Status: claimed by codex-study at 2026-12-12T10:39:12Z
Shard: system
Screenshots:
- build/screenshots/20261212-055609-815827d3/lessons_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-055609-815827d3/lessons_empty_es_375_light.png (375px phone, es)
- build/screenshots/20261212-055609-815827d3/lessons_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-055609-815827d3/lessons_empty_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/lessons/presentation/lesson_list_screen.dart (`EmptyStateWidget`, ~lines 151-155; `_openTutorMode`, ~line 109)
- lib/l10n/app_en.arb (`noLessonsUsePlanner`, `startAiTutoring`)
- lib/l10n/app_es.arb (`noLessonsUsePlanner`, `startAiTutoring`)

## Current
The empty state's only text says "No lessons - use Planner to generate!" (es: "¿No hay lecciones? ¡Use el Planificador para generar!") while its single action button is "Start AI Tutoring" (es: "Iniciar tutoría IA") wired to `_openTutorMode()` → `AppRoutes.tutor`, not the Planner. A user who follows the instruction has no route to the Planner from this screen, and a user who taps the button lands somewhere the copy never mentioned.

## Proposed
Make copy and action agree. Either (a) change the title to describe tutoring ("No lessons yet - start a tutoring session"), or (b) keep the Planner copy and make the primary action open the Planner (`AppRoutes.planner`), optionally adding a secondary "Start AI Tutoring" action. Screen-level change in `lesson_list_screen.dart`; reuse the existing route constants and add/adjust ARB strings for both locales.

## Acceptance
- [ ] Phone 375px: the action label matches what the title instructs, in en and es.
- [ ] Desktop 1200px+: same.
- [ ] Tapping the action leads to the destination named in the copy (Planner or Tutor, consistently).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
