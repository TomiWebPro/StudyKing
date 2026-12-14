# High-contrast mode lowers text contrast below the default theme

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-043928-b20673a5/app_shell_highContrast_en_375_light.png (375px phone, light)
- build/screenshots/20261214-043928-b20673a5/app_shell_highContrast_en_375_dark.png (375px phone, dark)
- build/screenshots/20261214-043928-b20673a5/app_shell_highContrast_es_1200_light.png (1200px desktop, es, light)
Source:
- lib/core/theme/app_theme.dart (highContrastLightTheme ~line 510; highContrastDarkTheme ~line 637; CardThemeData color `surfaceContainerHighest` ~lines 535, 660; `_baseTheme` highContrast flag ~line 128)

## Current
Measured from the goldens' dominant colors with the WCAG contrast formula:
- Light, default theme: `#192D2C` text on `#F9FBFA` surface = **~14:1**; high contrast: `#080E0D` on `#BCC4C2` = **~11:1**.
- Dark, default theme: `#CBD7D3` on `#172628` = **~10.4:1**; high contrast: `#F4F6F5` on `#414846` = **~8.5:1**.

Both HC pairs still pass AAA, but the accessibility mode moves text contrast in the wrong direction - a low-vision user who enables high contrast gets *less* readable text. The cause is that the HC themes rely on `ColorScheme.fromSeed(contrastLevel: 1.0)`, whose harmonic surfaces pull light surfaces darker and dark surfaces lighter, and cards then use `surfaceContainerHighest` on top of that.

## Proposed
System-level theme change in `app_theme.dart` only: in the HC themes, pin the main surfaces to extremes instead of using the fromSeed harmonic output - light mode surface/card near `#FFFFFF` with near-black `onSurface`; dark mode surface/card near `#000000` (or a very dark neutral) with near-white `onSurface`. Keep the 2px outline dividers and card border that HC mode already adds for non-text contrast. Do not change the default light/dark schemes.

## Acceptance
- [ ] Phone 375px: every text/surface pair visible in the HC goldens has contrast >= the corresponding default-theme ratio, and >= 7:1 (AAA)
- [ ] Desktop 1200px+: same; HC still visibly differs from default (borders/dividers preserved)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
