# Mentor error state bypasses the shared ErrorRetryWidget

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone, es)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildInitErrorCard, ~lines 900-959)
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, ~lines 16-41)
- lib/features/practice/presentation/screens/practice_screen.dart (ErrorRetryWidget call sites ~lines 1319, 1345)
- lib/features/subjects/presentation/subject_list_screen.dart (ErrorRetryWidget call sites ~lines 51, 76)

## Current
Mentor renders its initialization failure with a bespoke card while every other error surface uses `ErrorRetryWidget` (8 call sites: practice ×2, subjects ×2, planner, flashcards, ingestion ×2). On the 375px golden the Mentor error is a full-width `Card` filled with `errorContainer` (pink), 24dp interior padding, a 48dp error icon, `bodyLarge` copy in `onErrorContainer`, and two side-by-side actions (`OutlinedButton.icon` "Go to Settings" and `FilledButton.icon` "Retry", the latter swapping its icon for a spinner while retrying). The shared widget is a bare centered column (no card), 32dp padding, a 64dp error icon in the theme's error color, `bodyLarge` message, and a single `FilledButton.tonalIcon` refresh action. Same error role, but different chrome, icon size (48 vs 64), button hierarchy and action count - so the same failure looks unrelated depending on which screen it happens on.

## Proposed
Extend `ErrorRetryWidget` with an optional secondary action (`secondaryLabel`, `onSecondary`) and an optional card presentation, then call it from `MentorScreen` instead of `_buildInitErrorCard`. Keep the retry loading state by disabling `onRetry` and passing a spinner as the retry icon while retrying. This keeps every error state on one widget while preserving Mentor's "open settings" escape hatch. Widget-level change in `lib/core/widgets/error_retry_widget.dart` plus `mentor_screen.dart`.

## Acceptance
- [ ] Phone 375px: Mentor's init error renders through `ErrorRetryWidget` (with its optional secondary action) instead of a local Card - same icon size, padding and button hierarchy as the other error surfaces, en and es; Retry still shows a loading state
- [ ] Desktop 1200px+: error content stays centered and bounded instead of a full-width stretched card
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
