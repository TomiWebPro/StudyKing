# App-bar titles ignore large text scale (clamped at ~1.34x) while page text doubles

Status: claimed by codex-study at 2026-12-12T10:38:18Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-095340-7df992a5/mentor_screen_en_375_light.png (375px phone, 1x)
- build/screenshots/20261212-095340-7df992a5/mentor_screen_en_375x2.0_light.png (375px phone, 2x text scale)
- build/screenshots/20261212-095340-7df992a5/planner_screen_en_375x2.0_light.png (375px phone, 2x)
- build/screenshots/20261212-095340-7df992a5/tutor_screen_en_375x2.0_light.png (375px phone, 2x)
Source:
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar, ~lines 30-39; every top-level screen routes through this)
- lib/features/mentor/presentation/mentor_screen.dart (app bar title usage)
- lib/features/planner/presentation/planner_screen.dart (app bar title usage)

## Current

At 2x text scale the page content doubles but the app-bar title barely grows. Measured in the 750x1600 captures, the "AI Mentor" title's dark-pixel band is 36px tall at 1x and 42px at 2x (~1.2x measured; the material clamp is 1.34x), while the greeting below it grows from ~22px to ~45px cap height (full 2x). The same pattern appears on dashboard, planner, tutor, practice and lesson-list goldens.

Cause: `ScreenAppBar` renders a Material `AppBar`, and Flutter's `AppBar` wraps its title in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.34)` (flutter/lib/src/material/app_bar.dart, `_kMaxTitleTextScaleFactor`). So users who enlarge text get a toolbar that ignores their setting, and at 2x the page title is no longer larger than body copy - the visual hierarchy inverts.

## Proposed

Widget-level fix in `ScreenAppBar`: stop inheriting the toolbar's clamp and grow the toolbar with the effective text scale. E.g. read `MediaQuery.textScalerOf(context)`, compute a clamped scale factor (1.0-2.0), pass `toolbarHeight: kToolbarHeight * factor`, and render the title with an explicitly scaled style inside `MediaQuery.withNoTextScaling` (or replace the Material toolbar with a custom Row). Keep the current style, color, alignment and `titleSpacing`/`actionsPadding` max-width behavior; keep action icon tap targets at least 48dp; keep the title single-line with ellipsis so `es` cannot overflow at 2x. Do not change any screen's title text.

## Acceptance
- [ ] Phone 375px: at 2x text scale the app-bar title renders at ~2x its 1x size (matching other text), the toolbar grows to fit it, and there is no clipping or overflow in `en` and `es`
- [ ] Desktop 1200px+: 1x layout is unchanged (title still aligned to the max-width inset); at 2x the title stays inside the max width and actions remain ≥48dp tap targets
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
