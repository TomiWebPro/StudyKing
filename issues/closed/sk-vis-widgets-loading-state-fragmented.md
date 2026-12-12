# Loading states are fragmented across four spinner APIs and a dashboard-only shimmer

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone — the only screen with skeleton loading)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone — host of the 1.5-stroke inline spinner)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone — host of the 1.5-stroke inline spinner)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone — host of centered default spinners)
Source:
- lib/core/widgets/loading_indicator.dart (LoadingIndicator: strokeWidth defaults to 3, optional message, Semantics liveRegion, ~lines 4-37)
- lib/core/utils/responsive.dart (ResponsiveUtils.loaderInTouchTarget: size 20, strokeWidth 2, ~lines 167-185)
- lib/core/widgets/conversation_input.dart (20×20 send-button spinner, strokeWidth 2, onPrimary, ~line 84)
- lib/features/settings/presentation/settings_screen.dart (bare `Center(child: CircularProgressIndicator())`, ~line 2473)
- lib/features/planner/presentation/widgets/study_plan_tab.dart (bare default spinner, ~line 245)
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (bare default spinner, ~line 47)
- lib/features/flashcards/presentation/flashcard_review_screen.dart (bare default spinner, ~line 121)
- lib/features/dashboard/presentation/screens/topic_detail_screen.dart (bare default spinner, ~line 53)
- lib/features/mentor/presentation/mentor_screen.dart (strokeWidth 1.5, ~line 861)
- lib/features/teaching/presentation/tutor_screen.dart (strokeWidth 1.5, ~line 1018)
- lib/features/ingestion/presentation/source_detail_screen.dart (strokeWidth 2 in a small SizedBox, ~line 662)
- lib/features/settings/presentation/api_config_screen.dart (strokeWidth 2, ~line 835)
- lib/features/focus_mode/presentation/widgets/focus_timer_widget.dart (strokeWidth 12 timer ring, ~line 145)
- lib/features/dashboard/presentation/dashboard_screen.dart (ShimmerWidget card skeletons, ~lines 562-575 and ~lines 720-735)
- lib/core/widgets/shimmer_widget.dart (ShimmerWidget, only imported by dashboard_screen.dart)

## Current
The app has one shared loading widget (`LoadingIndicator`, 22 call sites) but 19 places still build a raw `CircularProgressIndicator`: five with the Material default stroke (4px), ten at stroke 2 inside hand-sized boxes, two at stroke 1.5, and a 12px timer ring. A second helper (`ResponsiveUtils.loaderInTouchTarget`, stroke 2) overlaps the same job. The loading *language* also differs by screen: the dashboard renders shimmer skeletons (`ShimmerWidget` is used nowhere else), while every other screen flashes a spinner. `LoadingIndicator` is the only one that wraps its spinner in a labeled liveRegion; the raw call sites do not pass a localized label. The same wait therefore looks different in weight, size, semantics and animation depending on where it happens.

## Proposed
Make `LoadingIndicator` the single entry point with documented variants: `LoadingIndicator.region()` for full-region waits (centered, stroke 4), `LoadingIndicator.inline({size, strokeWidth})` for buttons and dense rows (stroke 2, always inside a touch target, localized semantics label), and `LoadingIndicator.skeleton()` backed by `ShimmerWidget` for card/list placeholders. Replace every raw `CircularProgressIndicator` listed above, route `ResponsiveUtils.loaderInTouchTarget` through it, and extend the skeleton variant to list/detail screens instead of spinner-only. Keep the 12px timer ring as a content ring (it is a progress ring, not a loading spinner), but express it through the same stroke tokens.

## Acceptance
- [ ] Phone 375px: every loading surface renders through the shared loading widget; no raw `CircularProgressIndicator` remains in `lib/` outside the shared widget and the timer progress ring.
- [ ] Spinner stroke widths follow one documented set (region 4, inline 2); inline spinners keep a ≥48dp touch target.
- [ ] Loading states expose a localized liveRegion semantics label in en and es.
- [ ] Dashboard, lesson list and detail screens use the skeleton variant where content is a list of cards, instead of shimmer on one screen and spinners elsewhere.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
