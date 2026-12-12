# Card boundary treatments are fragmented across shared card widgets

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/summary_row_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/theme/app_theme.dart (CardThemeData: elevation 0, no side, radius md, surfaceContainerHighest, ~lines 80-88; high-contrast variants add elevation 2 + 1px outline, ~lines 284-293 and ~lines 434-443)
- lib/core/widgets/gradient_container.dart (GradientContainer: gradient fill + 1px accent border, radius 12 hard-coded, ~lines 20-33)
- lib/features/practice/presentation/widgets/practice_session_question_card.dart (PracticeSessionQuestionCard: hand-rolled Container with 0.05-alpha shadow, ~lines 135-147)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (LessonListItem: plain Card + ListTile, ~lines 29-31)
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard: Ink decoration radius 12 over Card, ~line 29)

## Current
Within one theme the app communicates "this is a card" in four different ways: plain tonal Cards with elevation 0 and no border (lesson-list rows, most dashboard cards), a gradient fill with a 1px accent border (MetricCard / summary row), a hand-rolled Container with a 0.05-alpha drop shadow (practice question card), and an Ink decoration with its own radius (nav card). Only the high-contrast themes add an outline side and elevation 2, so the default themes rely purely on the tonal fill: surfaceContainerHighest on surface is roughly 1.05:1 in light and 1.09:1 in dark. At 375 the lesson-list rows read as one continuous surface, and in dark mode the dashboard cards lose their edge entirely while the summary metric cards remain the only cards with a visible boundary.

## Proposed
Make card boundaries one token-driven decision instead of four: add a `CardBoundary` ThemeExtension (fill, optional 1px side, elevation) and route `CardTheme`, `GradientContainer`, `DashboardNavCard` and `PracticeSessionQuestionCard` through it. Keep MetricCard's accent gradient as content styling, but derive its border and radius from the token. In light use surfaceContainerHighest + an outlineVariant hairline; in dark either raise the fill to surfaceContainerHigh or add the same hairline. High-contrast themes keep their stronger outline. Widget-level scope; the theme change covers most surfaces in one place.

## Acceptance
- [ ] Phone 375px: dashboard, lesson list, mentor, tutor and practice cards use the same radius/elevation/border rule; each card edge is discernible in both light and dark.
- [ ] Desktop 1200px+: same treatment, and no card relies on a shadow that only exists in light mode.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
