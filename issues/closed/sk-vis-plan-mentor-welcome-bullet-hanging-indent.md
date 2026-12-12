# Mentor welcome bullets: wrapped continuation lines have no hanging indent and sit under the bullet marker

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:45Z
Shard: plan
Screenshots:
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_1200_light.png (1200px desktop)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_sendWelcomeMessage, ~line 202)
- lib/core/widgets/rich_content_renderer.dart (RichContentRenderer.build pure-text path, ~line 29)
- lib/features/teaching/presentation/widgets/chat_bubble.dart (_buildContent, ~line 197)

## Current

Measured in `mentor_screen_es_375_light.png` at 1.0x: bullet markers render at x=73dp and bullet text at x=82dp. The bullet "Planificar objetivos de estudio a largo plazo" wraps at phone width, and its continuation word "plazo" starts at x=73dp on the next line - exactly under the bullet marker, 9dp left of the text column it belongs to. The same happens to every wrapped bullet line: the greeting, heading, bullets and closing question are one flat `mentorWelcomeBody` string with literal `• ` prefixes, rendered by a single `RichContentRenderer` → `Text`, and Flutter's `Text` has no hanging indent. English at 375 happens not to wrap today, but any longer locale, larger text scale, or narrower bubble exposes it. At 1200 the same bullets fit on one line, so the defect is width-dependent.

## Proposed

Widget-level fix: give bullet lines a hanging indent. In `RichContentRenderer`'s pure-text path, split the content into lines and group consecutive lines matching `^\s*•\s+` (optionally `·`/`- `); render each bullet as `Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: <marker+gap>, child: Text('•')), Expanded(child: Text(rest))])` inside a `Column`, so wrapped text aligns at the text column instead of the marker. Leave non-bullet lines, math segments and mermaid fences untouched (only apply when the content is a single plain-text segment, or fall back to the current `Text` when `$…$`/fences are present). If the renderer must stay generic, do the equivalent grouping in `ChatBubble._buildContent` for mentor/tutor text messages. Keep the greeting/heading/closing question rendering identical apart from the bullet block.

## Acceptance

- [ ] Phone 375px: in `es`, the wrapped "…a largo plazo" continuation starts at the bullet-text column (x≈82dp at 1.0x), not under the marker (x≈73dp); unwrapped bullets and the closing question render unchanged
- [ ] Desktop 1200px+: all bullets remain single-line and the mentor golden diff shows no layout shift (only anti-aliasing)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
