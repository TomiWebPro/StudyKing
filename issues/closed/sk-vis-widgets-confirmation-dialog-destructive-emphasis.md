# Destructive confirmation dialog renders the confirm action as a plain TextButton

Status: claimed by codex-study at 2026-12-12T10:38:19Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-081617-a1ecbc59/overlay_confirmation_en_375_light.png (375px phone)
- build/screenshots/20261212-081617-a1ecbc59/overlay_confirmation_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-081617-a1ecbc59/overlay_confirmation_es_375_light.png (375px phone, es)
Source:
- lib/core/widgets/dialog_utils.dart (showConfirmationDialog actions, ~lines 20-29)
- lib/core/theme/app_theme.dart (destructiveButtonStyle, ~lines 426-444)
- lib/features/questions/presentation/question_bank_screen.dart (_deleteQuestion AlertDialog, ~lines 180-187)
- lib/features/settings/presentation/settings_screen.dart (sign-out / clear-data AlertDialog actions, ~lines 1849-1861)

## Current
The delete-account golden is the only confirmation dialog in the matrix, and both of its actions render as identical `TextButton`s ("Cancel" / "Confirm", es "Cancelar" / "Confirmar") in the same primary text color - the destructive action has exactly the same emphasis as the safe one, and no error color appears anywhere on the surface. The hand-built destructive dialogs in the app do the opposite: question delete and sign-out/clear-data pair a `TextButton` cancel with a `FilledButton` styled by `AppTheme.destructiveButtonStyle` (error fill, onError label). So the same "are you sure?" moment looks weaker in the shared helper than in feature code. Measured from the PNGs the dialog is ~295dp wide at 375px and 560dp at 1200px, so the flat button row is not a space/width artifact - the helper simply has no destructive variant, and its confirm label defaults to the generic "Confirm" instead of a verb.

## Proposed
Widget-level, in `showConfirmationDialog`: add an optional `destructive` flag (or `confirmButtonStyle` + explicit `confirmLabel`). When `destructive: true`, render the confirm action as a `FilledButton` with `AppTheme.destructiveButtonStyle(context)` (Cancel stays a `TextButton` on its left) and use a verb label ("Delete"). Default behavior stays unchanged for non-destructive confirmations. Optionally follow up by migrating the hand-built delete/sign-out dialogs to the shared helper so there is one dialog anatomy. Do not change the 560dp width cap, the title/body typography, or any wording other than the confirm label.

## Acceptance
- [ ] Phone 375px: destructive golden shows Cancel as a text button and the confirm action as a filled error-colored button; `en` and `es` confirm labels fit on one line without overflow
- [ ] Desktop 1200px+: same emphasis; dialog remains 560dp wide and centered
- [ ] Non-destructive confirmations (no `destructive` flag) render exactly as today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
