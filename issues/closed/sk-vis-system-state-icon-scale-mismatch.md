# Empty, error and loading state glyphs use three unrelated icon scales

Status: claimed by codex-study at 2026-12-12T10:39:12Z
Shard: system
Screenshots:
- build/screenshots/20261212-080046-8e9d2180/tutor_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-080046-8e9d2180/tutor_error_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-080046-8e9d2180/tutor_loading_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-080046-8e9d2180/tutor_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-080046-8e9d2180/tutor_error_en_375_light.png (375px phone)
- build/screenshots/20261212-080046-8e9d2180/tutor_loading_en_375_light.png (375px phone)
Source:
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, Icon size ~lines 35-41)
- lib/core/utils/responsive.dart (ResponsiveUtils.emptyStateIconSize, ~lines 176-188)
- lib/core/widgets/error_retry_widget.dart (ErrorRetryWidget, Icon size ~lines 34-36)
- lib/core/widgets/loading_indicator.dart (LoadingIndicator, SizedBox.square ~lines 29-37)

## Current
The three shared full-region state surfaces use three unrelated glyph scales. Measured on the 1200px goldens, the empty-state icon renders from a 96dp box (`emptyStateIconSize` returns 96 for md/lg, ink ≈88dp), while the error state uses a fixed `AppIconSize.hero` = 64dp and the loading state a fixed 36dp spinner. The same centered state region therefore changes visual weight by ~2.7× between states (empty ≫ error ≫ loading), making the empty state look oversized and the loading state read as a lone dot in an 800px-high void. At 375px the empty and error glyphs both land at 64dp, so the mismatch only appears once the wide breakpoint kicks in; the spinner is 36dp at every width. This is a glyph-scale problem only and is distinct from sk-vis-widgets-error-state-missing-heading, which covers text hierarchy.

## Proposed
System-level change in the shared state widgets: use one responsive token for state illustrations (e.g. `ResponsiveUtils.emptyStateIconSize`, applied to `ErrorRetryWidget` as well, or a new `stateIconSize` with 64/80/96/96) so empty and error glyphs match at every breakpoint. Give the loading spinner its own documented token (e.g. 36 at xs/sm, 48 at md/lg) instead of a hardcoded `SizedBox.square(36)` so it scales with the region rather than looking like an artifact. Keep each widget's padding, max-width and text anatomy unchanged.

## Acceptance
- [ ] Phone 375px: empty and error state glyphs render at the same size; the loading spinner is sized from a token and remains clearly visible inside its region.
- [ ] Desktop 1200px+: empty and error glyphs match (single responsive token), the spinner scales with the breakpoint, and the three states read as one visual family.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
