# Mentor AppBar title/actions align to the 840dp column while the card and composer are inset 32dp more at ≥1200px

Status: claimed by codex-study at 2026-12-12T10:38:17Z
Shard: plan
Screenshots:
- build/screenshots/20261212-085033-dcb2941b/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-085033-dcb2941b/mentor_screen_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261212-085033-dcb2941b/mentor_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261212-085033-dcb2941b/mentor_screen_en_768_light.png (768px tablet, reference where the edges agree)
Source:
- lib/core/widgets/screen_app_bar.dart (titleSpacing / actionsPadding, ~lines 26-36)
- lib/features/mentor/presentation/mentor_screen.dart (ScreenAppBar maxWidth: formMaxWidth ~line 758; body Center + ConstrainedBox(840) ~lines 809-814; suggested-action card Padding(screenPadding) ~line 1061)

## Current
At lg widths the mentor AppBar is laid out on the raw 840dp column while the body content is inset a further `screenPadding` (32dp) inside that same column. Measured on the 1200px golden: AppBar title ink starts at **x = 180dp**, but the suggested-action card fill starts at **x = 213dp** and the composer at **x = 213dp** - a ~32dp step. The same at 1920px: title **540dp** vs card **573dp**. The right side mirrors it: the last AppBar action ends at ≈997dp (button edge 1020dp) while the card/composer right edge is 986.5dp. At 375/768px the column inset is 0 and the edges agree within 1dp (title 12/16dp vs card 12/17dp), so the mismatch only appears once the centred column engages. Note the equivalent planner mismatch was fixed in `sk-vis-plan-appbar-title-gutter-mismatch`; the mentor screen still has the old behaviour because its body adds `Padding(screenPadding)` inside the 840dp column instead of using `ResponsiveUtils.centeredPadding` like the planner form does.

## Proposed
Pick one visual edge and apply it consistently:
1. Preferred: make the mentor body use the same `ResponsiveUtils.centeredPadding(context, ResponsiveUtils.screenPadding(context), ResponsiveUtils.formMaxWidth)` convention as `study_plan_tab.dart`, so card and composer start at the column edge (180dp at 1200) and line up with the AppBar title/actions.
2. Alternatively, if the narrower 776dp chat column is intentional, inset the AppBar to match: `titleSpacing: inset + ResponsiveUtils.screenPadding(context).left` and the same for `actionsPadding`.

## Acceptance
- [ ] Phone 375px and tablet 768px: title/actions stay within ±1dp of the content edges (no visual change)
- [ ] Desktop 1200px+: AppBar title left edge matches the card/composer left edge (±1dp) and the actions' right edge matches the content right edge (±1dp), in en and es, light and dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
