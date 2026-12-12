# OS "reduce motion" accessibility setting is ignored; motion is gated only by the in-app switch

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone: typing indicator and chat-bubble entrance animations)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone: animated metrics/tab transitions)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone: progress/feedback animations)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop: same surfaces)
Source:
- lib/main.dart (root MaterialApp builder, `boldText`/`textScaler` wired at ~lines 492-522; `reduceMotion` read from `settingsProvider` at ~line 768 for the tab `AnimatedSwitcher` ~line 775)
- lib/features/teaching/presentation/tutor_screen.dart (`_manager!.reduceMotion = settings.reduceMotion` ~line 180; other direct settings reads ~lines 858, 991, 1053)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (`_TypingIndicator` honors only the passed `reduceMotion` flag, ~lines 299-332)
- lib/features/settings/data/models/settings_box.dart (`reduceMotion` persisted setting, ~line 49)
- lib/features/focus_mode/presentation/focus_timer_screen.dart (`reduceMotion: ref.watch(settingsProvider).reduceMotion` ~line 1243)
- lib/features/quickguide/presentation/quick_guide_screen.dart (`reduceMotion` from `settingsProvider` ~lines 268-269, 321, 361)

## Current
The root widget already honors three OS accessibility signals - `MediaQuery.boldTextOf`, `MediaQuery.highContrastOf` and `MediaQuery.textScalerOf` (main.dart ~492-522) - but it never reads `MediaQuery.disableAnimationsOf(context)` (or the equivalent `AccessibilityFeatures.disableAnimations`). Every motion decision in the app is instead gated by the persisted in-app `settings.reduceMotion` switch: the bottom-tab `AnimatedSwitcher` (main.dart:768), the tutor typing indicator (`chat_bubble.dart` `_TypingIndicator`), the tutor's `ConversationManager.reduceMotion`, focus-timer animations and quick-guide transitions. A user who enables the OS "Remove animations"/"Reduce motion" setting therefore still gets all animations until they find and toggle the app's own setting. The static PNGs cannot show motion directly, but they are the surfaces where these animations run (tutor chat bubbles, dashboard tab/metric transitions, practice progress and feedback).

## Proposed
Treat the platform preference as an additional source of truth and OR it with the in-app setting, e.g. in `MainScreen.build`:
`final reduceMotion = MediaQuery.disableAnimationsOf(context) || ref.watch(settingsProvider).reduceMotion;`
and route that single value to every consumer that currently reads `settingsProvider.reduceMotion` directly (tutor_screen.dart, chat_bubble, focus_timer, quickguide, session_analytics, conversation_manager), ideally via one small provider/InheritedWidget so future call sites cannot bypass it. Do not override `disableAnimations` in the builder's `copyWith` - it currently passes through, so widgets that read it directly keep working. Keep the in-app switch as an override that can only add reduction, never re-enable motion when the OS asks for none. Scope: system-level (root wiring + a shared motion policy), no per-screen redesign.
Add a widget test that pumps the app inside `MediaQuery(data: MediaQueryData(disableAnimations: true))` with the in-app setting off and asserts the tab `AnimatedSwitcher`/typing indicator settle without animation, plus a second test that the in-app toggle still works when the OS setting is off.

## Acceptance
- [ ] Phone 375px: with OS reduce-motion enabled and the in-app switch off, the tab transition and tutor typing indicator render statically (no animating frames)
- [ ] Desktop 1200px+: same behavior; and with the OS setting off, the in-app "Reduce Motion" switch still suppresses motion exactly as today
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass (including the new `disableAnimations` widget test)
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
