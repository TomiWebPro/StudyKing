# Confirmation dialog is not scrollable and will clip at 2x text scale on short phones

Status: claimed by codex-study at 2026-12-12T10:39:11Z
Shard: system
Screenshots:
- build/screenshots/20261212-064817-62c88600/overlay_confirmation_es_375x2.0_light.png (375px phone, es, 2x text scale)
- build/screenshots/20261212-064817-62c88600/overlay_confirmation_en_375x2.0_light.png (375px phone, en, 2x text scale)
- build/screenshots/20261212-064817-62c88600/overlay_confirmation_es_375_light.png (375px phone, es, 1x reference)
Source:
- lib/core/widgets/dialog_utils.dart (showConfirmationDialog, AlertDialog with `content: Text(message)`, ~lines 12-30)

## Current
At 2x text scale the Spanish confirmation dialog already occupies ~680 of the 800 logical px test surface (~85% of the viewport height) at 375px width. `AlertDialog` wraps non-scrollable content in a `Flexible`, so on a shorter phone (e.g. 375x667, ~587 usable px after insets) or with longer copy (`deleteAccountConfirmation`) the message is silently clipped and the Cancel/Confirm actions can be pushed off-screen. The golden only looks complete because the test surface is 800px tall. The 1x capture fits comfortably, so this is specifically a text-scale robustness gap.

## Proposed
System-level fix in `showConfirmationDialog` so every confirmation dialog benefits: pass `scrollable: true` to `AlertDialog` (actions stay pinned below a scrollable content area), or bound the content with a `ConstrainedBox` (e.g. max 55% of viewport height) wrapping a `SingleChildScrollView`. Keep the existing 560px desktop width constraint unchanged.

## Acceptance
- [ ] Phone 375px: at 2x text scale in en and es, the full message is reachable by scrolling and both actions stay visible and tappable
- [ ] Desktop 1200px+: dialog stays width-bounded (560) and visually unchanged at 1x
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
