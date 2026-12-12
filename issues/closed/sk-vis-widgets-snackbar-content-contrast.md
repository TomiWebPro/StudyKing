# SnackBar message text keeps the inverse color on custom container backgrounds

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone; where load errors raise the error SnackBar via AppErrorHandler.handleError)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone; where load errors raise the error SnackBar via AppErrorHandler.handleError)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/snackbar_utils.dart (showSuccessSnackBar ~lines 3-12; showErrorSnackBar ~lines 14-23; showInfoSnackBar ~lines 25-34)
- lib/core/errors/handlers.dart (AppErrorHandler._showErrorUI ~lines 68-106)
- lib/core/theme/app_theme.dart (snackBarTheme ~lines 167-172; sets only behavior and shape)

## Current
Every shared SnackBar helper overrides `backgroundColor` to a Material container color
(`primaryContainer`, `errorContainer`, `tertiaryContainer`) but leaves the content text at
Material 3's default SnackBar color, `colorScheme.onInverseSurface`. In the light theme the
error message is near-white (#F4EFF4) on the light pink error container (#FFDAD6), roughly
1.2:1 contrast - the same near-white-on-near-white happens for success/info. In the dark
theme both colors are dark, so the message is dark-on-dark again. `_showErrorUI` already
sets its icon to `onErrorContainer`, which makes the unreadable message text next to it
obvious; the retry `TextButton` resolves the M3 default `primary` and is not adjusted to
the errorContainer either. The goldens are static screens, so the transient bar is not
captured in them; the screens above are the real hosts that call
`AppErrorHandler.handleError`, and the defect is fully determined by the shared helpers.

## Proposed
Widget-level: give each SnackBar variant a matching foreground instead of relying on the
inverse default. Either
1. add `contentTextStyle: theme.textTheme.bodyMedium?.copyWith(color: onInverseSurface)`
   to `SnackBarThemeData` and stop overriding `backgroundColor` (keep the default inverse
   surface), or
2. keep the container backgrounds and explicitly set the foreground per variant:
   `contentTextStyle` (or wrap the message in a `DefaultTextStyle`) to
   `onPrimaryContainer` / `onErrorContainer` / `onTertiaryContainer`, color the retry
   `TextButton` with the same `on*Container` token (e.g. `TextButton.styleFrom`), and keep
   the icon consistent with it.
Apply the same rule to `_showErrorUI` in handlers.dart. Do not change the floating
behavior or the 8dp shape.

## Acceptance
- [ ] Phone 375px: an error SnackBar raised from the lesson list and from Practice Mode is dark-on-light in the light theme and light-on-dark in the dark theme; the retry action is legible against the same background
- [ ] Desktop 1200px+: same colors, and the message plus retry action fit on one line for both `en` and `es`
- [ ] A widget test asserts the SnackBar content text color differs from its background by at least 4.5:1 (compute contrast from the resolved theme colors)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
