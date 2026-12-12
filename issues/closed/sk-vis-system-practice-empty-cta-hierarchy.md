# Practice empty state: secondary CTA is wider than the primary and dominates at 2x text scale

Status: claimed by codex-study at 2026-12-12T10:39:12Z
Shard: system
Screenshots:
- build/screenshots/20261212-064817-62c88600/practice_empty_en_375_light.png (375px phone, 1x)
- build/screenshots/20261212-064817-62c88600/practice_empty_es_375x2.0_light.png (375px phone, es, 2x text scale)
- build/screenshots/20261212-064817-62c88600/practice_empty_en_375x2.0_light.png (375px phone, en, 2x text scale)
Source:
- lib/features/practice/presentation/widgets/practice_empty_state.dart (PracticeEmptyState, footer `OutlinedButton.icon` ~lines 14-28)
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, `FilledButton.icon` action ~line 63, footer gap ~line 70)

## Current
The empty state stacks a filled primary action ("Add Subject") above an outlined footer action ("Upload Study Material") with only 8dp between them. At 1x the secondary is already the wider element (150x44dp vs 215x43dp). At 2x text scale the outlined label wraps to two lines and the secondary becomes 311x101dp - flush with the content padding and taller than the 274x62dp primary - so the visually dominant element is the secondary action. The hierarchy is inverted exactly for users who enlarge text (es: "Subir material de / estudio").

## Proposed
Widget-level fix in `EmptyStateWidget`/`PracticeEmptyState`: give both stacked actions one width contract - either constrain both to the same max width (e.g. 320dp) and let each wrap within it, or make both full-width with equal height. Keep the filled action on top, and consider rendering the footer as a `TextButton` so it reads as tertiary rather than as a competing outlined button. Verify en and es at 1x, 1.5x and 2x.

## Acceptance
- [ ] Phone 375px: in en and es at 1x and 2x, the primary CTA is at least as prominent as the footer CTA (never shorter or narrower than it)
- [ ] Desktop 1200px+: same hierarchy, content stays bounded (520 max width)
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
