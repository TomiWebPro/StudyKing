# Loading states use three different treatments across screens

Status: claimed by codex at 2026-12-12T19:13:30Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-124500-a987b18c/dashboard_loading_en_375_light.png (375px phone, skeleton)
- build/screenshots/20261212-124500-a987b18c/lessons_loading_en_375_light.png (375px phone, skeleton)
- build/screenshots/20261212-124500-a987b18c/practice_loading_en_375_light.png (375px phone, bare spinner)
- build/screenshots/20261212-124500-a987b18c/planner_loading_en_375_light.png (375px phone, bare spinner)
- build/screenshots/20261212-124500-a987b18c/tutor_loading_en_375_light.png (375px phone, bare spinner)
- build/screenshots/20261212-124500-a987b18c/mentor_loading_en_375_light.png (375px phone, spinner + label)
- build/screenshots/20261212-124500-a987b18c/dashboard_loading_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-124500-a987b18c/mentor_loading_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/dashboard_screen.dart (loading branch, `CardListSkeleton(heights: [150, 260, 88, 88])`, ~line 714)
- lib/features/lessons/presentation/lesson_list_screen.dart (loading branch, `CardListSkeleton()`, ~line 138)
- lib/features/practice/presentation/screens/practice_screen.dart (`if (_isLoading) return const LoadingScreen();`, ~line 1341)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (`if (state.isGenerating && state.plan == null) return const Center(child: LoadingIndicator());`, ~line 254)
- lib/features/teaching/presentation/tutor_screen.dart (`_buildInitLoading`, `LoadingIndicator(message: l10n.startingLesson)`, ~line 1053)
- lib/features/mentor/presentation/mentor_screen.dart (`Expanded(child: LoadingIndicator(message: l10n.loading))`, ~line 803)
- lib/core/widgets/loading_indicator.dart (`LoadingIndicator` ~line 6, `CardListSkeleton` ~line 54)

## Current
The same "content is loading" moment is drawn three different ways. Dashboard and lesson list show a shimmering skeleton of card-shaped rows (`CardListSkeleton`); practice, planner and tutor show only a bare `LoadingIndicator` with no label; mentor shows the same spinner with a "Loading…" label. In the 375px goldens the bare-spinner screens are a lone short arc centred in an otherwise blank page (measured ink band x371-378, y816-823 device px on practice/planner/tutor), while dashboard/lessons fill the page with skeleton rows and mentor adds a text band at y897-924. The spinner also comes in two sizes: 36dp by default, but 12dp wherever `strokeWidth <= 2` is passed (the inline/button variant). A user switching tabs therefore sees the loading affordance change shape, size and wording on every screen, and three of the six screens give no indication of what is loading.

## Proposed
Widget-level convention in `loading_indicator.dart` plus call sites:
- List-shaped content (dashboard, lessons, practice history) keeps `CardListSkeleton`.
- A full-page single load (planner generating, tutor starting, mentor initializing) uses `LoadingIndicator(message: l10n.loading)`: always labelled, always `ResponsiveUtils.loadingSize(context)` (36dp phone / 48dp tablet).
- Encode the two variants in one shared widget (e.g. `LoadingState.list()` / `LoadingState.page()` or a `variant` enum) so screens cannot drift again; keep the live-region semantics.
- Reserve `strokeWidth <= 2` (12dp) for inline/button spinners, never for a page-level loading state.

## Acceptance
- [ ] Phone 375px: practice, planner and tutor loading states show the spinner plus the localized "Loading…"/"Cargando…" label at the same size as mentor's; dashboard and lessons keep their skeletons
- [ ] Phone 375px: no page-level loading state renders an unlabeled spinner
- [ ] Desktop 1200px+: same treatment at md/lg widths, and loading content stays inside each screen's content column
- [ ] Light and dark themes: spinner and label remain legible
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
