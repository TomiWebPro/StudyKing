# Dashboard nav cards stretch to full desktop width, stranding the chevron far from the text

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/dashboard_nav_card_es_1200_light.png (1200px desktop, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop, cards in context)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard, Row ~lines 33-53)
- lib/features/dashboard/presentation/dashboard_screen.dart (nav card uses: _buildPlannerCard ~line 740, _buildSourcesCard ~line 655, _buildQuestionBankCard ~line 677, _buildFlashcardsCard ~line 691, _buildSessionHistoryCard ~line 644)

## Current
Both 1200px nav-card goldens render one Card spanning the whole 1200px canvas. Inside it the icon + title/subtitle block ends at roughly a third of the width, while the trailing chevron is pinned to the far right edge, ~800 logical px away from the text it belongs to. In `dashboard_screen` five of these rows are stacked vertically (planner, content library, question bank, flashcards, session history), so on desktop the dashboard becomes a column of five nearly-empty full-width rows and the chevron no longer reads as an affordance of the title. Phone widths are fine (the row is naturally full width there); the problem only appears once the card is much wider than its content. This is a widget/screen-level layout issue, distinct from the single-column-stretch finding, which is about the dashboard column's overall max width rather than the internal alignment of a nav row.

## Proposed
Keep the phone layout unchanged. On `lg` widths, either:
- group the nav cards in a `Wrap` (or responsive grid) with each `DashboardNavCard` constrained to ~520-600 logical px so two or three fit per row, or
- if the full-width row is kept, constrain the interactive content (e.g. wrap the Row in `ConstrainedBox(constraints: BoxConstraints(maxWidth: 600))` or use `ListTile`-style alignment) so the chevron sits near the text instead of at the screen edge.

Widget-level change in `dashboard_nav_card.dart` plus a small layout change where the cards are placed in `dashboard_screen.dart`.

## Acceptance
- [ ] Phone 375px: nav cards unchanged (full width, icon left, chevron right, en/es, RTL chevron fix still honored)
- [ ] Desktop 1200px+: a nav card (or the nav-card group) is no wider than ~600 logical px per row, or laid out in 2 columns; the chevron is adjacent to the text block, not stranded at the far edge
- [ ] Five nav entries still visible and reachable; no horizontal overflow at 768/1200/1440/1920
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
