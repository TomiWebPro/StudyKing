# Section headings jump from h1 to h3 - SectionHeader hardcodes headingLevel 3

Status: open
Shard: system
Screenshots:
- build/screenshots/20261213-044513-5f8eb91d/summary_row_en_375_light.png (375px phone; "Summary" header)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_375_light.png (375px phone; "Daily Activity" header)
- build/screenshots/20261213-044513-5f8eb91d/daily_activity_heatmap_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/section_header.dart (`Semantics(headingLevel: 3, ...)`, ~line 47)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (page title `headingLevel: 1`, ~line 25)
- lib/core/widgets/error_retry_widget.dart (error state title `headingLevel: 1`, ~line 43)
- lib/features/mentor/presentation/mentor_screen.dart (four manual `headingLevel: 3` sites, ~lines 1346, 1452, 1532, 1566)

## Current
The app's page titles are level 1 (dashboard header, empty/error state titles) but every section title produced by the shared `SectionHeader` is hardcoded to level 3 - used by `SummaryRow`, `DailyActivityHeatmap` and most dashboard cards - and there is no level 2 on those screens (the only `headingLevel: 2` in `lib/` is in the quickguide mode navigation). The screen-reader outline is therefore h1 -> h3: TalkBack/VoiceOver/web heading navigation skips a level, and a section nested inside another section cannot express its depth because the level is not configurable. The mentor screen adds four more hardcoded h3s, so the same flat outline repeats there. This is semantics-only (the PNGs look correct), which is why it survives the visual matrix.

## Proposed
Widget-level change:
- Give `SectionHeader` a `headingLevel` parameter defaulting to 2 and use it in `Semantics(headingLevel: ...)`.
- Pass 3 only where a section is genuinely nested inside another level-2 section; migrate the mentor manual h3s and `badges_card.dart` to the shared component or to documented levels.
- Keep `headingLevel: 1` for page titles and full-screen empty/error states.
No visual change is expected: `headingLevel` affects semantics only, so the goldens should stay pixel-identical.

## Acceptance
- [ ] Phone 375px: a semantics test that walks the dashboard outline sees h1 -> h2 (no skipped level) for Summary and Daily Activity
- [ ] Desktop 1200px+: same outline; nested sections can be expressed as h3 via the new parameter
- [ ] Mentor's manual headings follow the same level rule; goldens remain pixel-identical
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
