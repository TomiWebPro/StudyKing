# Drill-in chevrons point the wrong way in RTL

Status: claimed by codex-study at 2026-12-12T10:38:20Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-085033-dcb2941b/dashboard_nav_card_en_375_light_rtl.png (375px phone, RTL)
- build/screenshots/20261212-085033-dcb2941b/dashboard_nav_card_en_375_light.png (375px phone, LTR reference)
- build/screenshots/20261212-085033-dcb2941b/lesson_navigation_rtl_en_375_light.png (375px phone, RTL)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard, ~64-71)
- lib/features/settings/presentation/settings_screen.dart (ListTile trailing chevrons, ~344, 514, 557, 2135, 2178)
- lib/features/lessons/presentation/widgets/lesson_list_item.dart (~63)
- lib/features/lessons/presentation/topic_list_screen.dart (~87)
- lib/features/ingestion/presentation/content_library_screen.dart (~628)
- lib/features/ingestion/presentation/source_detail_screen.dart (~784)
- lib/features/lessons/presentation/widgets/lesson_block_card.dart (~621)

## Current
In RTL the drill-in rows mirror correctly (leading tile right, text right-aligned) but the trailing `Icons.chevron_right` does not: Flutter does not mirror that glyph, so the chevron moves to the left edge and still points right - back into the content - instead of pointing left away from it. The RTL nav-card golden shows exactly this: layout flipped, chevron on the left pointing right, while the LTR golden has it on the right pointing right. The same non-directional icon is used in 22 places across the app (settings rows, lesson list items, topic list, content library, source detail, lesson block card), so every drill-in affordance is wrong for RTL users.

## Proposed
Add one shared directional chevron helper (next to `RowLeading` in `lib/core/widgets/row_leading.dart` or a small `DirectionalChevron` widget) that renders `Icons.chevron_right` for LTR and `Icons.chevron_left` for RTL (or the same icon with `Transform.flip(flipX: true)`), then replace all trailing `Icons.chevron_right` usages with it. Scope: shared widget + all drill-in rows.

## Acceptance
- [ ] Phone 375px: `dashboard_nav_card_en_375_light_rtl.png` shows the chevron on the trailing (left) edge pointing left; the LTR golden is unchanged.
- [ ] Desktop 1200px+: the shared helper renders mirrored in every drill row (settings, lesson list, topic list, library) with RTL golden coverage extended to at least one 1200px surface.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
