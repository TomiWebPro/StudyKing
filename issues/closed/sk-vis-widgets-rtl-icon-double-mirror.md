# RTL icon mirroring is applied twice across shared widgets

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:48Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light_rtl.png (375px phone, RTL)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_375_light.png (375px phone, LTR baseline)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_375_light.png (375px phone, lesson rows share the pattern)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone, mode cards / session nav share the pattern)

Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard chevron, ~lines 47-52; this instance is already tracked separately by the dashboard shard)
- lib/features/dashboard/presentation/widgets/next_up_card.dart (ListTile trailing chevron, ~line 139)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (checklist row chevron, ~lines 314-316)
- lib/features/lessons/presentation/widgets/lesson_block_card.dart (previous/next chevrons, ~lines 593 and 617)
- lib/features/planner/presentation/widgets/calendar_view_widget.dart (month previous/next chevrons, ~lines 103 and 124)
- lib/features/practice/presentation/widgets/practice_mode_option.dart (mode row chevron, ~line 60)
- lib/features/practice/presentation/widgets/practice_session_nav_buttons.dart (previous/next arrows, ~lines 31, 44, 64, 79)
- lib/features/subjects/presentation/widgets/subject_lessons_tab.dart (lesson row chevron, ~line 105)
- lib/features/teaching/presentation/widgets/slides_presentation_widget.dart (slide previous/next chevrons, ~lines 227-242)
- Flutter SDK: packages/flutter/lib/src/material/icons.dart (`chevron_left`, `chevron_right`, `arrow_back`, `arrow_forward` are all declared with `matchTextDirection: true`)

## Current
`Icon` already mirrors every glyph that is declared with `matchTextDirection: true` when the ambient `Directionality` is RTL. Each site above *also* swaps to the opposite glyph by hand, e.g. `Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left : Icons.chevron_right`. Under RTL the two mirrors cancel out: the code picks `chevron_left`, which Flutter then flips back into a right-pointing glyph. The result is a "forward" chevron that points inward/backwards, at the visual start edge of the row. In LTR nothing changes, which is why the whole LTR matrix looks correct; the only RTL golden in this run (`dashboard_nav_card_en_375_light_rtl.png`) is exactly the case where this was first noticed, and no other shared widget is rendered RTL at all, so the other eight call sites are unverified. The same defect affects `arrow_back`/`arrow_forward` in the practice session controls.

## Proposed
Widget-level sweep: delete the manual `Directionality` swaps on icons that Flutter already mirrors and keep one canonical glyph per meaning (`Icons.chevron_right` / `Icons.arrow_forward` for forward, `chevron_left` / `arrow_back` for back), letting the framework mirror them. Where a custom (non-mirrored) icon is used, mirror it exactly once (e.g. via `Transform` or an explicit `textDirection` override), never both. In the same sweep, add RTL variants to the shared-widget golden matrix (SummaryRow, a lesson row, ConversationInput/chat bubble, practice session nav buttons) so future double mirrors are caught; today DashboardNavCard is the only widget with an RTL golden.

## Acceptance
- [ ] Phone 375px: under `Directionality.rtl`, every forward chevron/arrow points left and every back control points right; no widget both swaps the glyph and relies on automatic mirroring
- [ ] Desktop 1200px+: same RTL behavior at desktop sizes, and RTL goldens exist for at least DashboardNavCard plus one list row and one navigation-button widget
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
