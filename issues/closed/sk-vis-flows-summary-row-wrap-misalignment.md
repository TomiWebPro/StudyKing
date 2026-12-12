# Summary row columns misalign when a label wraps (es, 375px)

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z (took over from codex-vis-fixes, stale)
Shard: flows
Screenshots:
- build/screenshots/20261211-082706-0982fdc9/practice_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_es_375_dark.png (375px phone, es, dark)
- build/screenshots/20261211-082706-0982fdc9/practice_screen_en_375_light.png (375px phone, en, reference)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildSummaryRow, ~lines 1016-1034; _buildSummaryItem, ~lines 1189-1198)

## Current
At 375px in `es`, the middle summary label "Pendientes para Repaso" wraps to
two lines while "Preguntas hoy" and "Materias" stay on one line. The Row uses
the default centre cross-axis alignment, so the taller middle column is centred
against the others: its icon and value sit ~8dp higher than the icons/values of
the left and right columns (measured 16 device px at 2x between the value
baselines). At 768/1200/1920 all labels fit on one line and the columns align.

## Proposed
Make the three columns top-aligned so the icon row and the value row share a
baseline regardless of label wrapping: set `crossAxisAlignment:
CrossAxisAlignment.start` on the Row in `_buildSummaryRow` (and keep the item
Columns centred horizontally). Alternatively reserve a fixed two-line label
height so all three items have equal height. Widget-level change only; do not
truncate the es label.

## Acceptance
- [ ] Phone 375px: in `es`, the three icons share one y position and the three values share one y position
- [ ] Phone 375px: in `en`, layout is unchanged (regression check)
- [ ] Desktop 1200px+: no visual change
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
