# Loading states use three visual languages across screens

Status: claimed by codex-study at 2026-12-12T10:38:20Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-085033-dcb2941b/dashboard_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/lessons_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/practice_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/planner_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/mentor_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/tutor_loading_en_375_light.png (375px phone)
- build/screenshots/20261212-085033-dcb2941b/dashboard_loading_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/loading_indicator.dart (CardListSkeleton, ~51-73; LoadingIndicator, ~5-48)
- lib/core/widgets/loading_screen.dart (LoadingScreen, ~5-31)
- lib/core/widgets/shimmer_widget.dart (ShimmerWidget, ~72-79)
- lib/features/dashboard/presentation/dashboard_screen.dart (_buildSkeletonLoading, ~709)
- lib/features/lessons/presentation/lesson_list_screen.dart (loading branch, ~135)
- lib/features/practice/presentation/screens/practice_screen.dart (loading branch, ~1352)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (loading branch, ~249)
- lib/features/teaching/presentation/tutor_screen.dart (_buildInitLoading, ~1096-1110)
- lib/features/mentor/presentation/mentor_screen.dart (init loading, ~819)

## Current
The same "content is loading" state is rendered three different ways. Dashboard and lessons (and lesson detail) show `CardListSkeleton`: six stacked 88px shimmer blocks with 4px corners (`ShimmerWidget` hardcodes `BorderRadius.circular(4)` while real cards use `AppRadius.md` = 12). Practice, planner and tutor show a bare 36px spinner with no text (`LoadingScreen`/`LoadingIndicator`), while mentor shows the same spinner plus an inline "Loading" label, and tutor's init loading puts a separate `bodyLarge` "Starting lesson" heading and hint below the spinner. On desktop the dashboard skeleton also stretches the full content width with no internal structure, so it does not resemble the loaded dashboard (summary row, heatmap, mixed-height cards).

## Proposed
Standardize on two loading languages and apply them by surface type:
- List/dashboard surfaces: a content-shaped skeleton. Keep `CardListSkeleton` but give its blocks the card radius (`AppRadius.md`) and let the caller supply per-block heights so each screen's skeleton matches its real content.
- Detail/sheet/inline surfaces: one `LoadingIndicator` (single spinner size/stroke) with an optional message, same label policy everywhere.
Remove the redundant `LoadingScreen` wrapper or make it delegate to the same anatomy, and drop screen-specific ad-hoc spinners in practice/planner/tutor/mentor. Scope: shared widgets first, then the call sites.

## Acceptance
- [ ] Phone 375px: dashboard/lessons loading use the skeleton; practice/planner/tutor/mentor loading use one identical spinner (size, stroke, optional label), with no screen inventing its own variant.
- [ ] Desktop 1200px+: skeleton blocks use the 12px card radius and align to the same max width as loaded content.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
