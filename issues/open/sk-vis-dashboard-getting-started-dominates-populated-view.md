# Getting Started checklist leads populated dashboards and fills 456-496dp of an 800dp phone viewport

Status: open
Shard: dashboard
Screenshots:
- build/screenshots/20261214-024728-38ea246c/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261214-024728-38ea246c/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261214-024728-38ea246c/dashboard_screen_en_375x2.0_light.png (375px phone, 2.0x text)
- build/screenshots/20261214-024728-38ea246c/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/presentation/dashboard_screen.dart (`EmptyDashboardChecklist` branch ~lines 198-202; `isFirstRun` ~lines 141-145; first-run text ~lines 209-223)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (Card ~lines 163-381; `cardRows` ~lines 189-376; `twoColumns = isLg` ~line 146)

## Current

On a dashboard that already has data - the golden fixtures resolve two mastery
states, a mastery snapshot, overall stats, adherence and two badges, so
`hasAnyData` is true - the full four-step "Getting Started" card still renders
directly after Next Up and before Summary. `isFirstRun` exists but only gates
the "stats appear after learning" line; the checklist is shown whenever it is
incomplete, independent of whether the student has real data
(`dashboard_screen.dart:198`). Measured from the PNGs: the card spans
y=432..1343 device px on `dashboard_screen_en_375_light` = 456dp of the 800dp
phone viewport (57%), 496dp in `es` (y=432..1423, 62%), and 245dp at 1200px.
At 2.0x text it starts at y=640 device px (320dp) and is still being painted at
the bottom edge of the viewport, so the first screenful contains only the app
bar, Next Up and part of the checklist. `docs/features/dashboard.md` describes
this widget as an "onboarding checklist for new users", but it currently
displaces Summary and every analytics card for any user with an incomplete
step (e.g. no scheduled lesson yet).

## Proposed

Widget-level change in `dashboard_screen.dart` (keep the checklist internals
untouched for the first-run case):
- Option A (simplest): render `EmptyDashboardChecklist` only when `isFirstRun`
  (checklist incomplete AND no data), so a populated dashboard starts with
  Next Up -> Summary -> analytics.
- Option B (preferred if onboarding must stay reachable): on populated
  dashboards replace the card with a compact collapsed row (SectionHeader
  "Getting Started", `completedCount / totalCount` badge, chevron) that
  expands on tap to the existing card; default collapsed when `hasAnyData`,
  fully expanded on first run. Persist the expansion in widget state only.
Keep the celebration state (`isComplete`) unchanged. Add `en` + `es` ARB keys
only if a new label is introduced.

## Acceptance

- [ ] Phone 375px: populated dashboard golden shows at most one compact checklist row (<= 88dp) or none, above Summary; first-run/empty dashboard still shows the full four-step card, en and es.
- [ ] Desktop 1200px+: same rule; the two-column checklist still renders when the dashboard is empty.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
