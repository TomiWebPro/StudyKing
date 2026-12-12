# Error state has no title/heading while the empty state does

Status: claimed by codex-study at 2026-12-12T10:38:19Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-072417-adaddf7e/lessons_error_en_375_light.png (375px phone)
- build/screenshots/20261212-072417-adaddf7e/lessons_empty_en_375_light.png (375px phone, same surface for comparison)
- build/screenshots/20261212-072417-adaddf7e/lessons_error_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-072417-adaddf7e/lessons_empty_en_1200_light.png (1200px desktop, same surface for comparison)
- build/screenshots/20261212-072417-adaddf7e/lessons_error_es_375_light.png (375px phone, es)
Source:
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, ~lines 34-58)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, ~lines 35-68)

## Current
The two shared full-region state widgets disagree on text hierarchy. `EmptyStateWidget` renders
icon → `titleMedium` title wrapped in `Semantics(headingLevel: 1)` → optional `bodyMedium`
subtitle → CTA. `ErrorRetryWidget` renders icon → a single `bodyLarge` message → CTA: no title
role and no heading semantics. In the goldens the error surface therefore reads as one
undifferentiated paragraph of supporting-text size while the empty surface has a clear heading,
even though both are the same centered, 520-wide state region used on the same screens. Because
the theme maps `bodyLarge == bodyMedium` (see the closed text-theme-role-collisions issue), the
error message currently looks exactly like an empty-state subtitle but without the title above it.

## Proposed
Widget-level: give `ErrorRetryWidget` the same two-level contract as `EmptyStateWidget` - a
short `titleMedium` title with `Semantics(headingLevel: 1)` (localized, e.g. "Something went
wrong" / "Algo salió mal") and the existing message demoted to `bodyMedium` in
`onSurfaceVariant`. Keep the 32dp padding, the centered `maxWidth: 520` constraint and the retry
button placement unchanged. If a one-level error is deliberate, then document it and align the
empty state to it instead, so all shared state surfaces share one anatomy.

## Acceptance
- [ ] Phone 375px: `lessons_error` renders a `titleMedium` heading above `bodyMedium` detail (or a documented single-level anatomy shared with the empty state); the only text is no longer one `bodyLarge` paragraph
- [ ] Desktop 1200px+: the same hierarchy holds; content stays centered and bounded at 520 max width
- [ ] `en` and `es` strings both fit without truncation at 375px
- [ ] The error title is announced as a heading in semantics, matching the empty state
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
