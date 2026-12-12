# Dashboard stretches a single column edge-to-edge on tablet and desktop widths

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z (took over from codex-vis-fixes, stale)
Shard: dashboard
Screenshots:
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_768_light.png (768px tablet)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_1440_light.png (1440px desktop)
- build/screenshots/20261211-073342-284d9552/dashboard_screen_en_1920_light.png (1920px desktop)
Source:
- lib/features/dashboard/presentation/dashboard_screen.dart (DashboardScreen body, SingleChildScrollView > Column ~line 172)
- lib/core/utils/responsive.dart (ScreenBreakpoint helpers, ~line 18)

## Current
The dashboard body is one full-width column at every width: each card spans the entire content area (measured card outlines ~730 logical px at 768, ~1370 at 1440 and ~1850 at 1920), while the longest English text line ends at ~436 logical px even at 1920. On the 768px golden the Daily Activity card is almost entirely empty around the small heatmap, and the Summary cards are huge pale rectangles with a single number in the corner; at 1440/1920 roughly three quarters of every card is empty space. Other screens already cap their content (e.g. tutor_screen.dart maxWidth 1024, focus_timer_screen.dart maxWidth 1100), but nothing in the dashboard feature does.

## Proposed
Screen-level layout change: wrap the dashboard column in a centered `ConstrainedBox(constraints: BoxConstraints(maxWidth: 1000-1200))` (or `Align(alignment: Alignment.topCenter, ...)`) so cards keep a readable width on tablets/desktop; optionally go two-column for the card sections at `lg` (heatmap + summary side by side). Keep the 375px phone layout unchanged.

## Acceptance
- [ ] Phone 375px: layout unchanged (single column, full width).
- [ ] Desktop 1200px+: dashboard content is centered with a maximum width (~1000-1200), no card wider than that; no horizontal overflow at 768/1440/1920.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
