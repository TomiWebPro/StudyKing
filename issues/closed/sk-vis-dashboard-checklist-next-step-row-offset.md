# Next Step pill pushes the first checklist item's description ~18dp below its row sibling

Status: claimed by codex at 2026-12-12T19:21:23Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-193357-3ea0ad8e/dashboard_screen_en_1440_light.png (1440px desktop)
- build/screenshots/20261212-193357-3ea0ad8e/dashboard_screen_es_1440_light.png (1440px desktop, es)
- build/screenshots/20261212-193357-3ea0ad8e/dashboard_screen_en_375_light.png (375px phone, single-column reference)
Source:
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (item Column: `Next Step` pill ~lines 285–319, subtitle Text ~lines 320–337)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (ResponsiveUtils.cardRows call, 2 columns at lg ~lines 174–186 and ~line 384)
- lib/core/utils/responsive.dart (ResponsiveUtils.cardRows, IntrinsicHeight + Row stretch ~lines 62–83)

## Current
On desktop the Getting Started checklist lays its 4 items out 2-up. Only the first incomplete item renders the `Next Step` pill, inside its text Column between the title and the subtitle, so that item is taller than the one beside it. `cardRows` wraps the pair in `IntrinsicHeight` + `CrossAxisAlignment.stretch`, so the sibling is stretched to the same height but its content stays top-aligned, leaving dead space at the bottom of the second card. Measured by OCR on `dashboard_screen_en_1440_light.png` (2x DPR, native px): both first-row titles are at y=763, the right item's subtitle starts at y=811, but the highlighted item's subtitle starts at y=846–852 — a ~36 px (18 logical px) vertical offset. Same offset in `es` (`dashboard_screen_es_1440_light.png`: right subtitle y=811–816, left subtitle y=847–852). Phone 375 is single-column, so it is unaffected.

## Proposed
Remove the height asymmetry inside a checklist row (widget-level change in `empty_dashboard_checklist.dart` only):
- Preferred: move the `Next Step` badge into the title Row (the title ends well before the chevron), so the badge shares the title line and the subtitle keeps a fixed position; or
- Reserve the badge slot in every item of the row (e.g. a fixed-height badge area), so all subtitles start at the same y; or
- Render the badge after the subtitle instead of before it.
Keep the existing border highlight, the badge styling, and item order unchanged.

## Acceptance
- [ ] Phone 375px: single-column layout unchanged; the `Next Step` badge is still visible on the first incomplete item
- [ ] Desktop 1200px+ (check 1200 and 1440): in every 2-column checklist row, the titles and the subtitles of both items start at the same y; no sibling card is left with a dead-space band at the bottom; `en` and `es`
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
