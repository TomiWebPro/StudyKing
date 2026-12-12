# Tutor composer hint wraps to two lines at phone width

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z (took over from codex-vis-fixes, stale)
Shard: flows
Screenshots:
- build/screenshots/20261211-073342-284d9552/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-073342-284d9552/tutor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-073342-284d9552/tutor_screen_en_375_dark.png (375px phone, dark)
- build/screenshots/20261211-073342-284d9552/tutor_screen_es_375_dark.png (375px phone, es, dark)
- build/screenshots/20261211-073342-284d9552/tutor_screen_en_1200_light.png (1200px desktop, reference)
Source:
- lib/core/widgets/conversation_input.dart (TextField `InputDecoration(hintText: …)`, ~lines 136–144)
- lib/features/teaching/presentation/tutor_screen.dart (ConversationInput leading controls, ~lines 976–1005)

## Current
At 375px the composer hint wraps onto two lines: "Type your" / "message..." (es: "Escriba su" / "mensaje..."), growing the input from 48 to ~72 logical px tall. The field is only ~143 logical px wide because three leading IconButtons (voice bar, image, draw) plus the send button consume the row. At 768/1200/1920 the hint fits on one line.

## Proposed
Keep the hint on a single line: set `hintMaxLines: 1` (and `hintEllipsis`/ellipsis overflow) on the TextField's InputDecoration while keeping `maxLines: 4` for entered text. Optionally, below ~400px width collapse the image/draw buttons into one overflow menu so the hint has more room. Widget-level change in `conversation_input.dart`; no layout change on larger screens.

## Acceptance
- [ ] Phone 375px: hint renders on one line in en and es, input stays 48 logical px tall when empty; typed text still grows up to 4 lines
- [ ] Desktop 1200px+: unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
