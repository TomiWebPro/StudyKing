# Snackbar feedback bypasses the shared semantic variants

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-225656-6d78b124/overlay_errorSnackBar_en_375_light.png (375px phone)
- build/screenshots/20261213-225656-6d78b124/overlay_errorSnackBar_en_1200_light.png (1200px desktop)
- build/screenshots/20261213-225656-6d78b124/overlay_errorSnackBar_en_375_dark.png (375px phone, dark)

Source:
- lib/core/widgets/snackbar_utils.dart (showSuccessSnackBar / showErrorSnackBar / showInfoSnackBar, ~line 3)
- lib/core/errors/handlers.dart (only caller of the helpers, ~line 186)
- lib/features/sessions/presentation/session_history_screen.dart (raw SnackBar, ~line 118)
- lib/features/settings/presentation/profile_screen.dart (raw SnackBar, ~line 103)
- lib/features/mentor/presentation/mentor_screen.dart (raw SnackBar, ~line 508)
- lib/features/planner/presentation/planner_screen.dart (raw SnackBar, ~line 267)
- lib/features/practice/presentation/screens/practice_screen.dart (raw SnackBar, ~line 333)
- lib/features/teaching/presentation/tutor_screen.dart (raw SnackBar, ~line 1207)

## Current
The only snackbar in the golden run is the `showErrorSnackBar` helper, and it is
the only snackbar in the app with a semantic treatment: light `#FFDAD6`
(errorContainer) fill with `#93000A` (onErrorContainer) content, dark `#93000A`
fill with `#FFDAD6` content. Everywhere else, 33 files construct `SnackBar`
directly (353 occurrences) and inherit the default `inverseSurface` style, so a
success message ("Profile saved"), a failure ("Export failed") and an info
message render identically; some raw call sites add actions or durations and
others do not. `snackbar_utils.dart` is only imported by `handlers.dart`.

## Proposed
Widget-level scope: make `snackbar_utils.dart` the single snackbar entry point.
Add one API such as `showAppSnackBar(context, message, kind: AppSnackBarKind.
success|error|info, action: SnackBarAction?)` that renders a leading semantic
icon, uses the matching container/onContainer pair, caps width at 420 on wide
windows and keeps the floating shape from `SnackBarThemeData`. Migrate the raw
call sites on the goldened screens first (sessions, settings, mentor, planner,
practice, tutor), then the rest incrementally. Any not-yet-migrated raw call
should still look correct by adding a `snackBarTheme` default
(inverseSurface/onInverseSurface, shape and behavior) in `app_theme.dart`.

## Acceptance
- [ ] Phone 375px: success, error and info snackbars each show a distinct container color, matching on-container text/icon, and text contrast of at least 4.5:1; no clipping at 2x text scale.
- [ ] Desktop 1200px+: snackbar is centered and capped at 420 logical px wide; colors and icon match the phone variant.
- [ ] Snackbars with an action keep the action visible and tappable (>= 48px target) at 2x text scale in `en` and `es`.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
