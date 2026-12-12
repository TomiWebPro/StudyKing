# Confirmation dialog grows unbounded at desktop width

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:42Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-025251-bc10fb76/overlay_confirmation_en_375_light.png (375px phone)
- build/screenshots/20261212-025251-bc10fb76/overlay_confirmation_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-025251-bc10fb76/overlay_confirmation_es_1200_light.png (1200px desktop, es)

Source:
- lib/core/widgets/dialog_utils.dart (showConfirmationDialog: bare AlertDialog, ~line 14)
- lib/core/theme/app_theme.dart (dialogTheme: only shape is themed, ~lines 251-255)

## Current
At 1200px the shared confirmation dialog expands to the width of its longest body line: measured from the PNG it is 1798 px = 899dp wide in EN and 2026 px = 1013dp in ES (the image is 2400 px at 2x). The message collapses onto one ~120-150 character line, and the surface is 113dp wider in Spanish than in English, so the width is content/locale-driven with no cap. At 375px the same dialog is ~295dp, and the modal bottom sheets in the same overlay family are capped at 640dp, so this dialog is 1.4-1.6x wider than every sheet on desktop.

## Proposed
Widget-level: cap shared dialogs at a readable measure in `dialog_utils.showConfirmationDialog` - wrap the `AlertDialog` in `ConstrainedBox(constraints: BoxConstraints(maxWidth: 560))` (or set a responsive `insetPadding`), so the body text wraps onto multiple lines instead of stretching the surface. Apply it once in the shared helper so every confirmation dialog inherits the cap, and keep the phone layout unchanged.

## Acceptance
- [ ] Phone 375px: confirmation dialog keeps its current compact width (~295dp); no visual regression
- [ ] Desktop 1200px+: dialog is ≤ 560dp wide in both EN and ES, body text wraps to multiple lines, and the width is identical across locales
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
