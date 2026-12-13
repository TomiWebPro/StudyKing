# ScreenAppBar keeps two action buttons at every text scale, so titles ellipsize mid-word at 2x

Status: claimed by codex at 2026-12-12T19:14:26Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-124500-a987b18c/dashboard_screen_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-124500-a987b18c/dashboard_screen_en_375_light.png (375px phone, 1x baseline)
- build/screenshots/20261212-124500-a987b18c/mentor_screen_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-124500-a987b18c/mentor_screen_en_375_light.png (375px phone, 1x baseline)
Source:
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar `_actions` with `take(2)`, ~lines 45-53; title `DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis)`, ~lines 96-107)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (ScreenAppBar commands, ~lines 26-47)
- lib/features/mentor/presentation/mentor_screen.dart (ScreenAppBar commands, ~lines 753-790)

## Current
At 375px with 2.0x text scale the shared app bar renders "Study D…" on Dashboard and "AI Ment…" on Mentor, while the same titles fit in full at 1.0x. `ScreenAppBar` clamps the title to 2.0x, keeps `maxLines: 1` with an ellipsis, and still shows two primary `IconButton`s plus the overflow button (`take(2)`), i.e. 3 x 48dp of actions. With the 12dp title inset and 12dp actions inset that leaves roughly 207dp for a 44sp title, which needs roughly 340dp for "Study Dashboard". The screen name is the one string that identifies the current tab, and it is the first thing sacrificed. Related: the open `sk-vis-plan-planner-es-appbar-title-truncated` documents the same mechanism for the longer Spanish planner title and explicitly leaves the shared policy as a widgets-shard change.

## Proposed
Shared-widget change in `screen_app_bar.dart`, applying to every screen:
1. Give the title priority over secondary actions: when `breakpoint.isMobile` and `MediaQuery.textScalerOf(context).scale(1) > 1.3`, show at most one primary action and move the rest into the existing overflow menu (the menu already preserves label, disabled state and callback). Keep 1.0x behaviour identical.
2. If the title still doesn't fit at 2.0x, let it use two lines: `maxLines: toolbarHeight > kToolbarHeight ? 2 : 1`, and have `heightFor` reserve the two-line height at scale >= 1.5 (e.g. `scale(36) * (scaled ? 2 : 1)`, capped at 120). Titles then wrap at word boundaries instead of ellipsizing mid-word.
The overflow menu stays the single fallback, so no action is ever lost.

## Acceptance
- [ ] Phone 375px at 2.0x: Dashboard ("Study Dashboard") and Mentor ("AI Mentor") titles render in full with no ellipsis, in en and es, light and dark; every action is still reachable (visible icon or overflow menu)
- [ ] Phone 375px at 1.0x: no visual change - the same actions are visible as in the current goldens
- [ ] Desktop 1200px+ at 2.0x: titles and actions fit without overflow, and the app-bar gutter still aligns with the centered content column
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
