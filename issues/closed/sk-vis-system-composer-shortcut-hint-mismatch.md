# Composer shows a desktop shortcut hint on touch layouts and names an unbound shortcut

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_en_1200_light.png (1200px desktop)
Source:
- lib/core/widgets/conversation_input.dart (ConversationInput, shortcut bindings ~line 113, hint row ~line 196)

## Current

Under the composer on the 375 px phone layouts, both tutor and mentor render the hardware-keyboard hint `Press Enter to send, Ctrl+Enter for new line` (`es`: `Presiona Enter para enviar, Ctrl+Enter para nueva línea`), even though a phone has no Enter/Ctrl keys. Verified by OCR of the bottom composer region in the phone PNGs above and in the en/es source strings (`app_en.arb:4936`, `app_es.arb:4928`).

The hint also describes behavior the widget does not implement: `CallbackShortcuts` only binds `Shift+Enter` to an empty callback (which consumes the key) and never binds `Ctrl+Enter` (conversation_input.dart ~113-116). So the advertised shortcut for a new line does not exist, and the bound one is not advertised.

This is distinct from the already filed `sk-vis-flows-tutor-composer-hint-wraps-at-phone-width` (that issue is about the hint wrapping); here the problems are that the hint is shown on touch layouts at all and that its text does not match the bindings.

## Proposed

Widget-level fix in the shared `ConversationInput` (affects tutor and mentor):

- Make the hint truthful: either bind `Ctrl+Enter` to insert a newline and `Enter` to send, or change the hint string to describe the actual binding.
- Only show the hint row on layouts with a physical keyboard: hide it below the `sm` breakpoint (e.g. `if (width >= 600)`), keeping it on tablet/desktop. Do not rely on `viewInsets` (soft keyboard) to infer a hardware keyboard.
- Keep the existing padding so hiding the row does not shift the input field.

## Acceptance

- [ ] Phone 375px: no keyboard hint under the composer on tutor or mentor, in `en` and `es`; input, mic and send buttons keep their current positions.
- [ ] Desktop 1200px+: the hint is visible, and each shortcut it mentions actually works (Ctrl+Enter inserts a newline, Enter sends).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
