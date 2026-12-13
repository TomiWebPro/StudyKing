# Max content width is inconsistent across screens (1024 flow vs 840 form)

Status: claimed by codex-dec13 at 2026-12-13T00:13:08Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-205653-e33ccc09/lesson_list_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-205653-e33ccc09/tutor_screen_en_1440_dark.png (1440px desktop)

Source:
- lib/core/utils/responsive.dart (ResponsiveUtils.flowMaxWidth = 1024, formMaxWidth = 840, dashboardMaxWidth = 1120, ~lines 51-54)
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar.maxWidth defaults to flowMaxWidth, ~line 34)
- lib/features/teaching/presentation/tutor_screen.dart (app bar maxWidth: formMaxWidth ~line 881; body maxWidth: formMaxWidth + screenPadding.horizontal ~line 920)
- lib/features/lessons/presentation/lesson_list_screen.dart (centeredPadding(..., flowMaxWidth) ~line 178)

## Current

At large widths the content rail changes per screen: Lessons centers its list on a 1024dp column, while Tutor centers its app bar on 840dp and its body on 840dp + screen padding (904dp at 1200). So Tutor's app bar is not aligned with its own body, and Tutor's content is ~120-180dp narrower per side than Lessons at the same window width. Three different max widths (flow 1024, form 840, dashboard 1120) are applied ad hoc, and only some screens respect them (e.g. Planner/Mentor use the 840 form column).

## Proposed

Make max-width a documented, shared policy rather than a per-screen guess:

- Keep `flowMaxWidth` (1024) for list/reading screens and `dashboardMaxWidth` for the dashboard.
- For form-centric screens (Tutor), use one token for both app bar and body: either pass the same effective width to `ScreenAppBar` as the body (`formMaxWidth + screenPadding.horizontal`) or move the padding inside the constrained box so both resolve to 840.
- Optionally add a `contentMaxWidth(context, {kind})` helper in `ResponsiveUtils` so screens don't hand-pick tokens.

Scope: widget-level (`ScreenAppBar` default/consumer) plus screen-level (`TutorScreen`). This is an alignment/consistency upgrade, not a redesign.

## Acceptance

- [ ] Phone 375px: no visual change (the max-width constraint does not bind below 1024)
- [ ] Desktop 1200px+: Tutor app bar title and Tutor body share the same left edge, and their column width matches the documented form token
- [ ] Desktop 1200px+: Lessons, Tutor, Planner and Mentor each use a documented token (flow vs form) with no ad-hoc `maxWidth` literals
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
