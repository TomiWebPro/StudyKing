# 768/1440/1920 golden baselines are exported but never compared by `flutter test`

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1440_light.png (1440px desktop)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px baseline that *is* compared)
Source:
- test/helpers/visual_goldens.dart (`screenshotScreenSizes` adds `768x1024`, `1440x900`, `1920x1080` only when `exportingScreenshots` is true, lines 13-22)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (baseline sizes are only `375x800` and `1200x800`, ~line 573-576)
- test/features/lessons/presentation/lesson_list_screen_golden_test.dart (baseline sizes are only `375x667` and `1200x800`, ~line 182-185)

## Current
The run contains 24 PNGs at 768, 24 at 1440 and 24 at 1920, but `screenshotScreenSizes` only appends those sizes when the export environment variable is set. In a normal `flutter test` run the same tests render just the 375/1200 baselines, so none of the tablet or wide-desktop images are ever decoded or compared. Consequences: a regression that only appears at 768/1440/1920 passes CI, and the wide baselines already checked in can silently rot because nothing asserts them (they are regenerated only on an export run, and if they differ nobody is told). The system shard is specifically responsible for phone-vs-desktop layout, so the wide variants being unverified is the core gap: all we know about them is what this audit sees, not what CI enforces.

## Proposed
Make the wide sizes part of the compared matrix instead of export-only:
- Always include `768x1024`, `1440x900` and `1920x1080` in `screenshotScreenSizes` (or add a dedicated wide-layout golden test per top-level screen), and let `expectVisualGolden` compare them.
- If runtime is a concern, cut the combinatorial growth by comparing only one locale x theme per wide size (e.g. `en`/light at 768/1440/1920) while keeping the full en/es x light/dark matrix at 375/1200.
- Fail when a baseline exists for a size that no test renders (or vice versa), so the exported set and the compared set cannot drift apart.

## Acceptance
- [ ] Phone 375px: baseline matrix unchanged
- [ ] Desktop 1200px+: baseline matrix unchanged
- [ ] 768/1440/1920: at least one PNG per screen is compared by `flutter test`; deliberately changing a wide baseline makes the suite fail
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
