# Mastery chips on Practice fall below 4.5:1 contrast in light theme

Status: claimed by codex-study at 2026-12-12T10:38:16Z
Shard: flows
Screenshots:
- build/screenshots/20261212-062210-d0b831c7/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261212-062210-d0b831c7/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261212-062210-d0b831c7/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-062210-d0b831c7/practice_screen_en_375x2.0_light.png (375px phone, 2.0x)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (`_buildMasteryChip`, ~line 1309; chip call sites in `_buildActivitySection`, ~lines 1191-1224)
- lib/core/widgets/status_badge.dart (`StatusBadge.build`, ~lines 23-53; label uses `labelSmall`)

## Current
The three mastery chips ("1 topic - Developing / Proficient / Expert") paint their label in the accent colour on a 15%-alpha tint of that same accent:

```dart
StatusBadge(
  label: label,
  foreground: color,                       // primary / tertiary / error
  background: color.withValues(alpha: 0.15),
)
```

Measured WCAG ratios on the rendered pixels (identical at 375 and 1200, en and es, and at 2.0x text scale): error `(186,26,26)` on `(224,194,201)` = **3.92:1**, tertiary `(126,82,93)` on `(215,203,211)` = **4.11:1**, primary `(104,84,142)` on `(212,203,219)` = **4.12:1**. All are below the 4.5:1 AA threshold. The label is `labelSmall` (11sp, w500 even at 2.0x = 22px), i.e. normal-size text, not WCAG "large text". Dark theme measures 5.03-5.15:1 and is fine; the defect is light-theme only.

## Proposed
Screen-level fix in `_buildMasteryChip` (no layout change): keep the 15% tinted pill as the mastery colour cue, but paint the label with a neutral text role - `colorScheme.onSurfaceVariant` measures **5.67-5.96:1** on those three tints and `onSurface` measures **10.35-10.87:1**. Preserve the semantic colour with a small leading dot or icon in the accent colour (e.g. reuse `StatusBadge(icon: ...)` with `foreground: color` on the icon only), or pass the matching M3 pair (`errorContainer`/`onErrorContainer`, etc.) if a stronger fill is preferred. Do not change `StatusBadge`'s defaults, since it is shared by other screens.

## Acceptance
- [ ] Phone 375px: every mastery chip label (en and es, light theme) measures >= 4.5:1 against its pill background; the three levels remain visually distinguishable by colour
- [ ] Desktop 1200px+: same ratios at 1.0x and 2.0x text scale; chips still wrap onto multiple lines without clipping
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
