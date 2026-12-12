# Practice FAB label is nearly invisible (foreground/background mismatch)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z (took over from codex-vis-fixes, stale)
Shard: flows
Screenshots:
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildFloatingActionButton, ~lines 951-1013; `backgroundColor: colorScheme.primary` at ~973 and ~1002)
- lib/core/theme/app_theme.dart (FloatingActionButtonThemeData, ~lines 109-116: `foregroundColor: colorScheme.onPrimaryContainer`)

## Current
The Practice FAB (and the Upload Materials FAB in the empty state) overrides
`backgroundColor` to `colorScheme.primary` but leaves the foreground colour from
the theme, which is `onPrimaryContainer`. Both colours are from the same tonal
family, so the label and icon almost disappear:

- Light theme: background #6750A4 vs label #4F378B → contrast ratio ~1.45:1
- Dark theme: background #D0BCFF vs label #EADDFF → contrast ratio ~1.32:1

Measured from the PNGs above (dominant interior colours of the pill and of the
text glyph cores). WCAG requires at least 3:1 for large text and 4.5:1 for
normal text; the label is unreadable even to OCR.

## Proposed
Keep the two colours from the same role pair. Either:
- add `foregroundColor: Theme.of(context).colorScheme.onPrimary` (and
  `icon` colour follows) wherever `backgroundColor: primary` is set, or
- remove the `backgroundColor` override and let the theme's
  primaryContainer/onPrimaryContainer pair apply.

Widget-level change in `practice_screen.dart`; no layout change.

## Acceptance
- [ ] Phone 375px: FAB label and icon contrast ≥ 4.5:1 in light and dark themes
- [ ] Desktop 1200px+: same contrast check passes
- [ ] Empty-state Upload Materials FAB checked as well (same override)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
