# Error state hero icon stays 64dp while the empty state icon grows to 96dp on desktop

Status: claimed by codex-study at 2026-12-12T10:38:58Z
Shard: plan
Screenshots:
- build/screenshots/20261212-085033-dcb2941b/planner_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-085033-dcb2941b/planner_error_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-085033-dcb2941b/planner_empty_en_375_light.png (375px phone, reference)
- build/screenshots/20261212-085033-dcb2941b/planner_error_en_375_light.png (375px phone, reference)
Source:
- lib/core/widgets/empty_state_widget.dart (Icon size `ResponsiveUtils.emptyStateIconSize`, ~line 38; title `titleMedium`, ~line 47)
- lib/core/widgets/error_retry_widget.dart (Icon `AppIconSize.hero`, ~line 36; message `bodyLarge`, ~line 42)
- lib/core/utils/responsive.dart (emptyStateIconSize 64/80/96/96, ~lines 176-188)
- lib/core/theme/app_icon_size.dart (hero = 64, ~line 9)

## Current
`EmptyStateWidget` and `ErrorRetryWidget` are sibling full-body state surfaces on the same screens (e.g. `lesson_list_screen.dart` error branch vs empty branch, `subject_list_screen.dart`), yet they scale differently. Measured icon ink on the 1200px goldens: empty state icon **88dp tall** (a 96dp `calendar_today` box) vs error icon **53dp tall** (a 64dp `error_outline` box) - the error hero is roughly one third smaller. On the 375px goldens both are 64dp boxes (59dp vs 53dp ink), so the divergence only appears at md/lg widths. Typography diverges too: the empty-title is `titleMedium` (18sp, w600) while the error message is `bodyLarge` (16sp, w400), so switching from empty to error changes both the icon scale and the heading weight.

## Proposed
Widget-level change in `error_retry_widget.dart`: use `ResponsiveUtils.emptyStateIconSize(context)` instead of `AppIconSize.hero`, and align the message style with the empty state's `titleMedium` (or extract a shared `StateSurface(icon, title, subtitle, action)` used by both widgets so they cannot drift again). Keep the existing retry `FilledButton.icon` and colours.

## Acceptance
- [ ] Phone 375px: both state icons stay 64dp and nothing shifts
- [ ] Desktop 1200px+: empty and error icons share the same responsive size (96dp) and comparable title typography; no overflow in en or es
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
