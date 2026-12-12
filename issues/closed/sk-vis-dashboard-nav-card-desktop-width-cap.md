# Dashboard nav cards cap at 600px and leave half the desktop row empty

Status: claimed by codex-study at 2026-12-12T10:38:15Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-082715-cb781f6f/dashboard_nav_card_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-082715-cb781f6f/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/widgets/dashboard_nav_card.dart (DashboardNavCard.build, ConstrainedBox ~lines 25-30)
- lib/features/dashboard/presentation/dashboard_screen.dart (DashboardNavCard usages: _buildSessionHistoryCard/_buildSourcesCard/_buildQuestionBankCard/_buildFlashcardsCard/_buildPlannerCard, ~lines 644-720)
- lib/core/utils/responsive.dart (ResponsiveUtils.dashboardMaxWidth = 1120, ~line 37)

## Current
At 1200px the isolated nav-card golden renders the card 600dp wide on a 1200dp canvas: the right half of the row is empty. The same cap applies inside the dashboard, whose content column is `dashboardMaxWidth` = 1120dp, so every `DashboardNavCard` (study planner, content library, question bank, flashcards, session history) is 600dp wide and start-aligned while the sibling `DashboardCard`s around it (summary, heatmap, mastery, ...) span the full 1120dp. The desktop column is therefore ragged: half-width cards with ~520dp of dead space beside them (on the same rows where other cards use the full width), and the imbalance gets worse at 1440/1920 where the content stays 1120dp wide.

## Proposed
Widget-level, in `dashboard_nav_card.dart`: drop the hard `maxWidth: 600` cap, or make it breakpoint-aware and only apply below `sm` (where the viewport is already narrower than 600). Let the card fill the dashboard content width like its sibling cards; keep the internal Row (icon / title+subtitle / chevron) unchanged. Regenerate the `dashboard_nav_card_*_1200_*` and `dashboard_screen_*_1200_*` goldens.

## Acceptance
- [ ] Phone 375px: nav card keeps its current full-width-of-column layout, no visual change
- [ ] Desktop 1200px+: nav card width matches sibling `DashboardCard`s in the same column (up to 1120dp), with no empty half-row; en/es and light/dark goldens updated
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
