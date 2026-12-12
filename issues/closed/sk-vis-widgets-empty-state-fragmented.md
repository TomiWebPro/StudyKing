# Empty states are implemented six ways and the shared EmptyStateWidget is bypassed

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone; zero-message welcome state with feature chips)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone; first-run checklist empty state)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone, es; welcome text + chips)
Source:
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, ~lines 4-51)
- lib/features/mentor/presentation/mentor_screen.dart (_buildEmptyState, ~line 1041)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (first-run checklist, ~lines 45-340)
- lib/features/lessons/presentation/lesson_list_screen.dart (empty branch, ~lines 122-156)
- lib/features/planner/presentation/widgets/roadmaps_tab.dart (empty roadmaps, ~lines 61-80)
- lib/features/subjects/presentation/subject_detail_screen.dart (empty subject, ~lines 547-563)
- lib/features/sessions/presentation/session_history_screen.dart (_buildEmptyState, ~line 511)
- lib/features/dashboard/presentation/screens/topic_detail_screen.dart (no-data branch, ~lines 53-63)
- lib/features/practice/presentation/widgets/practice_empty_state.dart (PracticeEmptyState, ~lines 22-64)
- lib/features/quickguide/presentation/quick_guide_screen.dart (only golden-covered screen family that uses the shared widget, ~line 392)

## Current
There is a shared `EmptyStateWidget` (responsive icon, `onSurfaceVariant`, `titleMedium` with heading semantics, `bodyMedium` subtitle, one `FilledButton`), but it is used only in `quick_guide_screen.dart:392`, `subject_list_screen.dart:86` and `topic_list_screen.dart:64`. Every other empty state hand-rolls its own: the mentor welcome uses a `primary` icon at 0.5 alpha with `titleLarge` and a chip wrap; the lesson list uses a fixed 64px icon at `primary` 0.5 with `bodyLarge` and a `FilledButton.icon`; roadmaps uses `onSurfaceVariant` at 0.5 with `titleMedium` and no CTA; subject detail uses a 48px icon at 0.4 alpha with `bodyLarge` and an `ElevatedButton.icon`; session history uses 0.5 alpha plus `titleMedium`; topic detail has no icon at all; practice ships a separate `PracticeEmptyState`. Icon size (48/64/responsive), icon color (`primary` vs `onSurfaceVariant`, alpha 0.4 vs 0.5 vs none), title role (`titleLarge` vs `titleMedium` vs `bodyLarge`) and CTA style therefore change on every screen.

## Proposed
Widget-level: make `EmptyStateWidget` the only empty-state renderer. Extend it with optional `chips` (or a `secondaryAction`) and an `iconColor` variant so the mentor welcome and practice empty state keep their intent, then replace the ad-hoc branches in the files above. Standardize on the shared contract: responsive icon size via `ResponsiveUtils.emptyStateIconSize`, `onSurfaceVariant` icon (no alpha stacking), `titleMedium` title with heading semantics, `bodyMedium` subtitle, one primary CTA. Keep the dashboard first-run checklist as a bespoke onboarding widget but align its icon/text tokens with the shared contract.

## Acceptance
- [ ] Phone 375px: every empty state on dashboard, lesson list, practice, mentor, planner and subject/session screens uses the same icon size, icon color, title style and CTA placement; no fixed 48/64 icon remains
- [ ] Desktop 1200px+: empty states stay centered with a bounded content width and do not stretch to the full 1200px
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, `l10n?.key ?? 'fallback'` where the widget can render before localizations are ready)
