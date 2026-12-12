# Phone golden viewport differs per screen: lesson_list renders 375x667 while every other screen uses 375x800

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone, 750x1334 device px = 375x667 logical)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone reference, 750x1600 device px = 375x800 logical)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375x2.0_light.png (same screen's own text-scale sweep, rendered at 375x800)
Source:
- test/features/lessons/presentation/lesson_list_screen_golden_test.dart (width matrix `Size(375, 667)` ~lines 182-185; text-scale sweep `Size(375, 800)` ~line 210)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (phone matrix `Size(375, 800)` ~line 574)
- test/features/practice/presentation/screens/practice_screen_golden_test.dart (phone matrix `Size(375, 800)` ~line 490)

## Current
The nominal "375px phone" cell is a different device depending on the screen: `lesson_list` device PNGs are 750x1334 (375x667 logical, the old iPhone 8 surface) while dashboard, mentor, planner, practice and tutor phone PNGs are all 750x1600 (375x800 logical). `lesson_list` even contradicts itself: its width matrix uses 375x667 but its text-scale sweep uses 375x800, and the in-code comment "Phone height ~ 15% of 375 width" does not match 667 (which is ~178% of 375). Because the phone surface is the primary review size for this visual loop, one screen being 133dp shorter means cross-screen comparisons (same row positions, same fold, same bottom-inset behaviour) are invalid, and any content that lands between 667 and 800dp for `lesson_list` (a bottom NavigationBar, a long list, a snackbar) is silently never captured there.

## Proposed
Test-level (harness) fix, no production UI change: define one canonical phone surface size (e.g. `const phoneSize = Size(375, 800)`) in `test/helpers/visual_goldens.dart` next to `screenshotScreenSizes` and use that constant in every screen golden test instead of hand-written `Size(...)` literals. Keep 1200x800 as the desktop size. Regenerate `lesson_list` phone baselines only (its content currently ends at ~216dp, so pixel content is unchanged apart from the added height).

## Acceptance
- [ ] Phone 375px: every screen golden (`dashboard_screen`, `lesson_list`, `mentor_screen`, `planner_screen`, `practice_screen`, `tutor_screen`) is 750x1600 device px (375x800 logical) - no 750x1334 screen file remains
- [ ] Desktop 1200px+: unchanged (2400x1600 device px)
- [ ] No `flutter analyze` warnings; affected golden tests pass
- [ ] Follows AGENTS.md (golden placement conventions, hand-written fixtures)
