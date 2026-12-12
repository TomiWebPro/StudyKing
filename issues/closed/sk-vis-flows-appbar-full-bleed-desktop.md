# Flows AppBar titles and actions stay full-bleed while the body is capped and centered

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1920_light.png (1920px desktop)
- build/screenshots/20261211-114052-2ae33312/lesson_list_en_1200_light.png (1200px desktop)
Source:
- lib/features/lessons/presentation/lesson_list_screen.dart (AppBar, ~lines 159-172; centered ListView padding, ~lines 173-178)
- lib/features/practice/presentation/screens/practice_screen.dart (AppBar, ~line 1036; centered body padding, ~lines 1333-1337)
- lib/features/teaching/presentation/tutor_screen.dart (AppBar, ~lines 897-957; centered body ConstrainedBox, ~lines 958-963)
- lib/core/utils/responsive.dart (ResponsiveUtils.flowMaxWidth = 1024, ~line 35)

## Current
All three flows bodies are capped at `flowMaxWidth` (1024) and centered, but their `AppBar`s are not: on a 1920px window the Practice title sits at the 16dp window edge while the content column starts at 448dp, and the Tutor title (after the back button, ~72dp) plus its three trailing action icons hug the opposite window edges while the chat column is centered at 1024px. The Lesson list shows the same split at 1200px (title ~16dp, content ~88dp). The header controls therefore sit hundreds of dp away from the content they act on, and the screen reads as disconnected zones (left title, right actions, center content). This is the same defect already filed for Mentor's AppBar in the plan shard, but it is not covered by `sk-vis-flows-wide-layout-unconstrained`, whose acceptance only covers body width and FAB width.

## Proposed
Screen-level fix in each flows screen: constrain the AppBar contents to the same grid as the body. E.g. replace the plain `AppBar` with a `PreferredSize` header whose child is `Center(child: ConstrainedBox(maxWidth: ResponsiveUtils.flowMaxWidth, child: Row(children: [leading, title, Spacer(), ...actions])))`, keeping the AppBar only for color/elevation, or move the header widgets into the centered body `Column`. The constraint is a no-op below 1024px, so phone/tablet layouts stay unchanged. For Tutor, keep the voice/slides/overflow actions inside the same constrained row.

## Acceptance
- [ ] Phone 375px: AppBar layout unchanged, title and actions fit with no overflow, en and es
- [ ] Desktop 1200px+: the title's leading edge aligns with the centered 1024px body column on lesson_list, practice_screen and tutor_screen; in tutor_screen the last action icon's trailing edge aligns with the column's trailing edge
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
