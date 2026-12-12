# Floating snackbars stretch nearly edge-to-edge on desktop

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-025251-bc10fb76/overlay_errorSnackBar_en_375_light.png (375px phone)
- build/screenshots/20261212-025251-bc10fb76/overlay_errorSnackBar_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-025251-bc10fb76/overlay_errorSnackBar_es_1200_light.png (1200px desktop, es)

Source:
- lib/core/widgets/snackbar_utils.dart (showSuccessSnackBar / showErrorSnackBar / showInfoSnackBar: floating behavior, no width, ~lines 3-34)
- lib/core/theme/app_theme.dart (snackBarTheme: sets only behavior and shape, ~lines 243-248)

## Current
At 1200px the floating error snackbar spans 2332 px = 1166dp of the 1200dp canvas (17dp side margins), while its single-line message occupies only the left ~270dp - the rest is empty errorContainer fill. At 375px the same bar is 682 px = 341dp and reads as a compact toast. The success and info helpers use the same floating behavior with no width cap, so all three variants become full-width strips on desktop instead of hugging their message.

## Proposed
Widget-level: give the shared snackbar helper a responsive max width, e.g. compute `final width = math.min(MediaQuery.sizeOf(context).width - 32, 420.0)` and pass it as `SnackBar.width` (or set `width`/`insetPadding` in `SnackBarThemeData` if a fixed cap is acceptable), keeping it floating above the bottom edge. Apply it once so success/error/info are consistent. Do not change phone behavior.

## Acceptance
- [ ] Phone 375px: snackbar stays ~341dp wide and floating above the bottom navigation
- [ ] Desktop 1200px+: snackbar is ≤ 420dp wide, message not stretched, and success/error/info share the same width rule
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
