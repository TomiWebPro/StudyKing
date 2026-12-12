# Heatmap cells announce question attempts as "Sessions"

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-090403-55663483/daily_activity_heatmap_en_375_light.png (375px phone)
- build/screenshots/20261211-090403-55663483/daily_activity_heatmap_es_375_light.png (375px phone, es)
- build/screenshots/20261211-090403-55663483/daily_activity_heatmap_en_375x2.0_light.png (375px, text scale 2.0)
Source:
- lib/features/dashboard/presentation/widgets/daily_activity_heatmap.dart (`_semanticLabel` ~lines 309–315, `_tooltipText` ~lines 296–307)
- lib/l10n/app_en.arb (`heatmapTooltip` line 2918, `sessionsLabel` line 861)

## Current
For a day with activity the screen-reader label is built as `'$dateStr: ${entry.attempts} ${l10n.sessionsLabel}, ${entry.accuracy.round()}%'`, i.e. the number of question attempts is spoken as "Sessions" ("10 Sessions", es "10 Sesiones"). The tooltip for the same cell says "10 questions, 80% accuracy, 5m focus, 2 sessions", so the two channels report contradictory data (attempts ≠ sessions) and the semantics drops accuracy's unit entirely.

## Proposed
Widget-level change in `_semanticLabel`: stop reusing `sessionsLabel` for attempts. Either mirror the tooltip (reuse `heatmapTooltip` with the same placeholders, dropping focus time is fine) or add a short plural-aware `heatmapSemanticLabel` ARB message: "{date}: {attempts} questions, {accuracy}% accuracy" for en and es. Keep "no activity" for zero-attempt days.

## Acceptance
- [ ] Phone 375px: VoiceOver/TalkBack reads the same attempts and accuracy numbers as the tooltip, en and es; zero-activity days still read "no activity"
- [ ] Desktop 1200px+: identical labels per cell; no overflow at text scale 2.0
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
