# Spanish planner title is ellipsized in the app bar at 1.5x and 2.0x text scale on phones

Status: claimed by codex at 2026-12-12T19:13:42Z
Shard: plan
Screenshots:
- build/screenshots/20261212-120003-9845d55b/planner_screen_es_375x1.5_light.png (375px phone, es, 1.5x text)
- build/screenshots/20261212-120003-9845d55b/planner_screen_es_375x1.5_dark.png (375px phone, es, 1.5x text)
- build/screenshots/20261212-120003-9845d55b/planner_screen_es_375x2.0_light.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-120003-9845d55b/planner_screen_es_375x2.0_dark.png (375px phone, es, 2.0x text)
- build/screenshots/20261212-120003-9845d55b/planner_screen_en_375x2.0_light.png (375px phone, en, 2.0x reference)
Source:
- lib/features/planner/presentation/planner_screen.dart (PlannerScreen, ScreenAppBar title `Text(l10n.studyPlanner)`, ~line 291)
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar, title wrapped in `DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis)`, ~lines 96-107)
- lib/l10n/app_es.arb (studyPlanner = "Planificador de estudio", line 142; en "Study Planner", app_en.arb line 142)

## Current

At phone width (375px, xs), the Spanish app-bar title is truncated with an ellipsis at accessibility text scales: at 1.5x it reads "Planificador de estu..." (title ink ends at x≈661 of 750 image px) and at 2.0x "Planificador de..." (ends at x≈680). At 1.0x the full "Planificador de estudio" fits (ends at x≈478), and the English "Study Planner" fits at every scale (ends at x≈438 at 1.5x and x≈576 at 2.0x), so this is purely the longer es string hitting the single-line title constraint, which is enforced by `ScreenAppBar` with `maxLines: 1` + `TextOverflow.ellipsis`.

This is not the text-scale clamp issue (the title now scales up to 2.0x); it is the residual truncation of the longer Spanish label after scaling. The screen title is the only place the full product-area name appears in the app bar, and "Planificador de estu..." cuts mid-word.

## Proposed

Screen-level (planner) fix, keeping the shared app bar untouched: add a short es app-bar label and use it at xs when the text scale is large.

- Add `"studyPlannerShort"` to the arb files: es "Planificador" (matches the register already used by other es strings such as "Abrir planificador" / "revise su planificador"), en "Planner".
- In `planner_screen.dart` choose the title with the same style of condition the tab bar already uses (~line 327): `final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;` and `title: Text(breakpointOf(context).isXs && largeText ? l10n.studyPlannerShort : l10n.studyPlanner)`.
- Keep the full title at 1.0x, at sm and wider (768/1200/1440/1920), and in the tab labels.

Alternatively, if the team prefers one shared policy, let `ScreenAppBar` use two lines when `toolbarHeight` is already scaled up (the toolbar grows to 96dp at 2.0x, which fits two lines of titleLarge). That is a widgets-shard change; the planner-level short label above is the minimal fix inside this shard.

## Acceptance

- [ ] Phone 375px: at 1.5x and 2.0x text scale the es app bar shows the complete short title with no ellipsis, in light and dark mode; en is unchanged
- [ ] Phone 375px at 1.0x, and desktop 1200px+ at every scale: the full title "Planificador de estudio" / "Study Planner" is unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (arb source plus `flutter gen-l10n`, Riverpod overrides, hand-written fakes)
