# Math content is pinned to 1.0x while the surrounding text scales to 2.0x

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200x2.0_light.png (1200px desktop, text scale 2.0)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_1200_light.png (1200px desktop, 1.0x reference)
Source:
- lib/core/widgets/rich_content_renderer.dart (_buildMathWidget, `textScaleFactor: 1.0` ~line 72)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (RichContentRenderer usage ~line 197)
- pubspec.yaml (flutter_math_fork ^0.7.2; the package resolves textScaleFactor as `this.textScaleFactor ?? MediaQuery.textScaleFactorOf(context)`)

## Current
`RichContentRenderer._buildMathWidget` always passes `textScaleFactor: 1.0`
to `Math.tex`. flutter_math_fork uses an explicit value when provided, so LaTeX
segments never follow the user's text scale, while the plain-text segments in
the same chat bubble do (the app itself scales text up to 2.0x - see the 2.0x
tutor export). At 2.0x, a formula in a tutor answer stays at its 1.0x size - half
the relative size of the prose around it - and becomes the least readable part
of the message for low-vision users. Math is the one content type that ignores
the accessibility setting entirely.

## Proposed
Widget-level (rich_content_renderer.dart):
- Remove the explicit `textScaleFactor: 1.0` so math follows the ambient
  `MediaQuery` scaler like every other segment, or pass a bounded scaler,
  e.g. `MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.5)`, to keep
  tall formulas from breaking chat-bubble layout.
- Keep displayMode sizing as is.
- Optionally note in the same issue: math_expression_widget.dart pins 0.75 at
  two sites - if that is deliberate for answer options, document why; otherwise
  align it with the same rule.

## Acceptance
- [ ] Phone 375px: at text scale 2.0 a math segment in a chat bubble renders measurably larger than at 1.0 (widget test comparing the math widget height), with no RenderFlex overflow
- [ ] Desktop 1200px+: chat bubbles with math content show no overflow at 2.0x and the formula size matches the prose scale (clamped if a bound is chosen)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
