# Tutor send button has no disabled visual state

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/conversation_input.dart (_buildActionButton, ~line 62)
- lib/features/teaching/presentation/tutor_screen.dart (ConversationInput usage, ~line 1035)

## Current
The composer is empty (hint "Type your message..." visible) yet the send button renders as a fully enabled 48x48 primary circle (`#6750A4` light / `#D0BCFF` dark, measured at the bottom-right of every tutor golden) with an `onPrimary` glyph. The cause is the style override in `_buildActionButton`:

```dart
style: IconButton.styleFrom(
  backgroundColor: colorScheme.primary,
  foregroundColor: colorScheme.onPrimary,
  minimumSize: const Size(48, 48),
),
```

`IconButton.styleFrom` forwards these to `ButtonStyleButton.defaultColor(enabled, disabled)`, which with `disabled == null` yields `WidgetStateProperty.fromMap({disabled: null, any: primary})`. A widget-level style wins over `_FilledIconButtonDefaultsM3` for the whole property, so once `onPressed` is null (empty input; the empty-input guard is being added in the working tree) the background resolves to `null` - `MaterialType.transparency` - and the glyph falls back to the ambient icon colour. The M3 disabled treatment (`onSurface` 12% fill, `onSurface` 38% glyph) can never appear, and the primary circle disappears instead of greying out. Related: `issues/open/sk-vis-plan-mentor-send-enabled-empty-input.md` (same shared widget; its "disabled style" acceptance cannot be met by disabling `onPressed` alone).

## Proposed
Give the override explicit disabled colours, matching the M3 filled-icon defaults:

```dart
style: IconButton.styleFrom(
  backgroundColor: colorScheme.primary,
  foregroundColor: colorScheme.onPrimary,
  disabledBackgroundColor: colorScheme.onSurface.withValues(alpha: 0.12),
  disabledForegroundColor: colorScheme.onSurface.withValues(alpha: 0.38),
  minimumSize: const Size(48, 48),
),
```

(or drop the colour overrides entirely and keep only `minimumSize`, letting the filled variant defaults handle both states). Widget-level scope in `conversation_input.dart`; it affects every composer built from it (tutor, mentor).

## Acceptance
- [ ] Phone 375px: with an empty field the send button is a 48dp circle with the M3 disabled fill (`onSurface` 12%) and 38% glyph in both light and dark themes - never the saturated primary fill.
- [ ] Desktop 1200px+: same disabled treatment; typing text restores the primary fill with an `onPrimary` glyph.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
