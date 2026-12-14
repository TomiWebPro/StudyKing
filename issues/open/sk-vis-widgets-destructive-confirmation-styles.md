# Destructive confirmation actions have three different treatments

Status: open
Shard: widgets
Screenshots:
- build/screenshots/20261213-225656-6d78b124/overlay_confirmation_en_375_light.png (375px phone)
- build/screenshots/20261213-225656-6d78b124/overlay_confirmation_en_1200_light.png (1200px desktop)

Source:
- lib/core/widgets/dialog_utils.dart (showConfirmationDialog, destructive branch ~line 28)
- lib/features/settings/presentation/profile_screen.dart (_showDeleteConfirmation, ~line 513)
- build/screenshots/.../overlay_confirmation_en_375_light.png is generated from
  test/features/visual_states_golden_test.dart (~line 80) with the same
  deleteAccount / deleteAccountConfirmation copy

## Current
The same destructive confirmation (deleting the account) is rendered three
different ways:
1. `showConfirmationDialog(..., destructive: true)` renders a FilledButton with
   `AppTheme.destructiveButtonStyle` (error fill, onError label).
2. The real delete-account dialog in `profile_screen.dart` hand-rolls an
   `AlertDialog` whose delete button is a default primary FilledButton with only
   `foregroundColor: colorScheme.error` - error `#B02337` text on primary
   `#00665D` fill, a contrast ratio of about 1.0:1 (effectively invisible).
3. The confirmation golden, which uses the shared helper with `destructive`
   left at its default `false`, renders two plain TextButtons, and the confirm
   button reads the generic "Confirm" instead of "Delete".
There is no single anatomy for a destructive confirmation, and the default
parameter makes the low-emphasis variant the easy mistake.

## Proposed
Widget-level scope: give the shared helper one anatomy for destructive
confirmations. Replace the `bool destructive = false` flag with a required
intent (or make `destructive` required) so callers must decide; when
destructive, always use the error-filled button style with `onError` content,
an error-tinted title icon, actions ordered Cancel -> Delete and right-aligned.
Migrate `profile_screen.dart`'s `_showDeleteConfirmation` to the helper (and its
post-delete snackbar to the shared snackbar helper), and update the golden to
pass the destructive intent.

## Acceptance
- [ ] Phone 375px: the delete-account confirmation shows a single emphasized, error-filled Delete action with >= 4.5:1 label contrast; no text-only confirm remains for destructive copy.
- [ ] Desktop 1200px+: the same dialog is 560 logical px wide, centered, with actions right-aligned in Cancel -> Delete order.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
