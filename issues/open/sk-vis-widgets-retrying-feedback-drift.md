# Retrying feedback diverges across error states

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261214-020428-ce4b800a/dashboard_error_en_375_light.png (375px phone)
- build/screenshots/20261214-020428-ce4b800a/lessons_error_en_375_light.png (375px phone)
- build/screenshots/20261214-020428-ce4b800a/mentor_error_en_375_light.png (375px phone)
- build/screenshots/20261214-020428-ce4b800a/practice_error_en_375_light.png (375px phone)
Source:
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, ~line 65-77)
- lib/core/widgets/loading_indicator.dart (LoadingIndicator, ~line 31-40)
- lib/features/mentor/presentation/mentor_screen.dart (ErrorRetryWidget call site, ~line 902-910)
- lib/features/practice/presentation/screens/practice_screen.dart (ErrorRetryWidget call sites, ~line 1160, 1372, 1396)
- lib/features/lessons/presentation/lesson_list_screen.dart (ErrorRetryWidget call site, ~line 141)

## Current
All four error screens render the same shared `ErrorRetryWidget` and the same "Retry"
`FilledButton` (the button region is pixel-identical across the four PNGs above), but only
Mentor wires the `retrying` / `retryLabel` affordance
(`retryLabel: _isRetrying ? l10n.retrying : l10n.retry`, `retrying: _isRetrying`). Every other
call site calls `onRetry` with no in-flight state, so while the retry future runs the button
keeps its static "Retry" label and enabled look - the same shared widget behaves differently
depending on the screen. When `retrying` *is* set, the widget swaps its 18dp refresh icon for
`LoadingIndicator(strokeWidth: 2)` inside a 20dp box; `LoadingIndicator` then renders a fixed
12dp spinner (`strokeWidth <= 2 ? 12 : ...`), so the spinner is smaller than the icon it
replaces and does not grow with the text scale (worst in the x2.0 variants of this run).

## Proposed
Widget-level, in `ErrorRetryWidget`: derive the in-flight label internally - when `retrying`
is true use `l10n.retrying` (English fallback "Retrying...") regardless of `retryLabel`, so no
caller can forget it; and size the spinner from the icon slot and text scaler
(e.g. `MediaQuery.textScalerOf(context).scale(18).clamp(18, 32)`) instead of the hardcoded
12dp branch in `LoadingIndicator`. Screen-level: pass `retrying:` from each screen's retry
handler (same pattern as `mentor_screen.dart`) so lessons, practice, subjects, dashboard,
planner and tutor error states all give the same feedback. This is shared-widget scope plus a
one-line change per call site.

## Acceptance
- [ ] Phone 375px: during a retry, every screen's `ErrorRetryWidget` shows the same "Retrying..." / "Reintentando..." label and a spinner no smaller than the refresh icon it replaces; verified in `en` and `es`.
- [ ] Desktop 1200px+: the retry (+ secondary action) row keeps the same height before and during retry - no layout jump when the label changes.
- [ ] x2.0 text scale: the spinner scales with the label (no 12dp fixed size).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass.
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, l10n fallback pattern, i18n rules).
