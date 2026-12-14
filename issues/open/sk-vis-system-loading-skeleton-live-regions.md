# Dashboard loading skeletons announce "Loading" a dozen-plus times to screen readers

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-043928-b20673a5/dashboard_loading_en_375_light.png (375px phone)
- build/screenshots/20261214-043928-b20673a5/dashboard_loading_es_375_dark.png (375px phone, es, dark)
- build/screenshots/20261214-043928-b20673a5/dashboard_loading_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/shimmer_widget.dart (ShimmerWidget.build, Semantics liveRegion ~line 62)
- lib/features/dashboard/presentation/dashboard_screen.dart (_cardSkeleton ~line 576; 12 call sites ~lines 259-560)
- lib/features/dashboard/presentation/widgets/summary_row.dart (loading branch, single grouped Semantics ~line 160)
- lib/core/widgets/loading_indicator.dart (CardListSkeleton, Semantics excludeSemantics ~line 66)

## Current
Every `ShimmerWidget` unconditionally exposes `Semantics(liveRegion: true, label: l10n.loading)`. The dashboard loading state renders `_cardSkeleton(...)` for each card, and `_cardSkeleton` is just a bare `ShimmerWidget` - there are 12 call sites in the main build plus one in the syllabus progress card. With the state test asserting 18 `ShimmerWidget` instances in this loading state (`test/features/visual_states_golden_test.dart:327`), a screen reader queues "Loading" more than a dozen times instead of once. The intended pattern already exists elsewhere: `SummaryRow.loading` wraps its shimmer rows in one `Semantics(label: l10n.loading, liveRegion: true, excludeSemantics: true)` and `CardListSkeleton` does the same, but the dashboard card skeleton bypasses it.

## Proposed
Widget-level + system-level accessibility change:
- In `dashboard_screen.dart`, wrap the skeleton subtree (the `CollapsibleCard.loadingSkeleton` slot, or the whole loading column) in a single `Semantics(label: l10n.loading, liveRegion: true, excludeSemantics: true)`, matching `SummaryRow.loading`.
- Optionally, make `ShimmerWidget`'s live-region announcement opt-in (e.g. a `announceLoading` parameter defaulting to false) so a bare shimmer can never spam the semantics tree again; containers own the one announcement.

## Acceptance
- [ ] Phone 375px: dashboard loading semantics exposes exactly one live-region node labelled "Loading" (en) / "Cargando" (es); no bare `ShimmerWidget` live regions remain
- [ ] Desktop 1200px+: same single announcement; skeleton visuals unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
