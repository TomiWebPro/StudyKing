# Settings toolbar ignores the centred content column on desktop

Status: claimed by codex at 2026-12-12T19:14:30Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-133052-c3c16f7e/app_shell_settings_en_375_light.png (375px phone)
- build/screenshots/20261212-133052-c3c16f7e/app_shell_settings_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-133052-c3c16f7e/app_shell_settings_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/settings/presentation/settings_screen.dart (AppBar in the loading branch ~line 172 and in the main build ~line 462)
- lib/core/widgets/screen_app_bar.dart (inset → titleSpacing/actionsPadding ~lines 88-110; the leading is not inset)

## Current
At 1200px the Settings toolbar is glued to the window edge: measured on the 1200px light goldens (en and es), the back-arrow + title ink spans x≈20.5–153dp while the Settings list below starts at x≈180.5dp, i.e. the toolbar sits ~160dp left of the 840dp centred body column. Every `ScreenAppBar` screen in the same run aligns its toolbar with its body (practice title 89.5dp vs body 89dp; mentor 180.5 vs 180; planner 181 vs 180). Settings uses a bare Material `AppBar` in both branches, so it bypasses the shared inset logic entirely. At 375px the title starts at ≈72.5dp (after the 56dp back button) while the body gutter is 12.5dp, because the leading is not part of any inset either.

## Proposed
Widget-level: adopt `ScreenAppBar` on Settings (both the loading and error/main branches) with `maxWidth: ResponsiveUtils.formMaxWidth`, and make the shared widget inset the leading too so pushed screens align: e.g. `leadingWidth: inset + kToolbarHeight` with the `BackButton` right-aligned inside it (or `leading: Row(children: [SizedBox(width: inset), BackButton()])`) and `titleSpacing: 0`. Then audit the other pushed screens still on a bare `AppBar` (profile, API config, lesson detail, topic list, source detail, flashcard review, review answers, exam session). Tab-root layout stays unchanged.

## Acceptance
- [ ] Phone 375px: Settings keeps its back button but its title and body share one left rhythm; content below 840dp is unchanged elsewhere
- [ ] Desktop 1200px+: the back arrow starts at the centred 840dp column edge (x≈180dp) and the title follows it, matching planner/mentor/tutor; the toolbar no longer hugs the window
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
