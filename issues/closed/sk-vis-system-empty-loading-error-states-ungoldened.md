# Empty, loading and error states are never rendered in the golden matrix

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_768_light.png (768px tablet; the run's only empty-state artefact is the untitled lessons-needing-review card here)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone; populated state only)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone; populated state only, no error state)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone; populated list only, no empty list)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone; no loading state)
Source:
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget)
- lib/core/widgets/error_retry_widget.dart (shared error state)
- lib/core/widgets/loading_indicator.dart (shared loading state)
- lib/features/practice/presentation/widgets/practice_empty_state.dart (PracticeEmptyState, used by practice_screen.dart ~line 1051)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (fixtures always return populated data; `weeklyTrend` is deliberately emptied only to stay deterministic, ~line 479-481)

## Current
Every PNG in the run renders a populated screen (or a populated widget). The shared empty/loading/error widgets (`EmptyStateWidget`, `ErrorRetryWidget`, `LoadingIndicator`) and the feature-specific ones (`PracticeEmptyState`) have no golden coverage at all, so their layout, icon sizing, text wrapping and `en`/`es` overflow are completely unverified. The one empty state that did leak into a golden (the lessons-needing-review card on the dashboard) renders as an untitled sentence, which is itself an open finding — exactly the kind of defect a dedicated empty-state golden would have caught earlier. Error and loading states are the most likely to contain long, locale-dependent messages (error text is often the longest string in a screen) and are also the states users hit when something is already wrong, so a broken layout there is doubly costly.

## Proposed
Add a small state matrix per top-level screen (system-level; test-only change):
- For `practice`, `mentor`, `lessons`, `dashboard` and `planner`, render the empty, loading and error states at 375px and 1200px, `en` and `es`, light only (dark can follow if cheap).
- Prefer rendering the real shared widgets through their host screens with fakes that return empty lists / `Result.failure` / a never-completing future, so the golden covers the real composition and not a hand-built mock.
- While doing this, fix the untitled empty review card so its empty state has a title (it is the currently open dashboard finding).

## Acceptance
- [ ] Phone 375px: at least one empty, one loading and one error golden exists per top-level screen, in `en` and `es`
- [ ] Desktop 1200px+: the same states render without overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
