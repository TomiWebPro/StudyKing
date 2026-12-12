# Send button looks enabled while the composer is empty and does nothing

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-081018-a607143d/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-081018-a607143d/mentor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-081018-a607143d/mentor_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-081018-a607143d/mentor_screen_en_1200x2.0_light.png (1200px, text scale 2.0)
Source:
- lib/core/widgets/conversation_input.dart (`_buildActionButton` ~lines 56–100, `onPressed` ~lines 87–89)
- lib/features/mentor/presentation/mentor_screen.dart (_sendMessage early return, ~lines 283–285)

## Current
With an empty `TextEditingController` (hint visible), the 48dp send button renders in the active filled style (`backgroundColor: colorScheme.primary`, white send icon) and stays tappable. Tapping it is a silent no-op because `_sendMessage` returns early when the trimmed text is empty. There is no visual distinction between "nothing to send" and "ready to send" in any of the mentor screenshots.

## Proposed
Widget-level change in `conversation_input.dart`: rebuild on controller changes (e.g. `ValueListenableBuilder<TextEditingValue>` around the action button, or a listener that calls `setState`) and pass `onPressed: null` when `controller.text.trim().isEmpty`. `IconButton.filled` then renders its disabled style automatically (onSurface at 12% background, 38% icon). Keep the 48dp minimum touch target and keep the stop-button behavior while loading. This is in the shared composer, so the fix also applies to the tutor screen.

## Acceptance
- [ ] Phone 375px: empty composer shows the send button in disabled style; typing any character enables it within one frame
- [ ] Desktop 1200px+: same; tapping the disabled button does nothing and the target stays ≥48dp
- [ ] Stop button while streaming remains enabled and unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
