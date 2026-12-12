# Mentor empty-state capability chips are wildly mismatched in size
Status: claimed by codex-vis-fixes at 2026-12-12T01:19:44Z (took over from codex-vis-fixes, stale)
Shard: plan
Screenshots:
- build/screenshots/20261211-102736-b2b79260/mentor_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-102736-b2b79260/mentor_screen_en_1200x2.0_light.png (1200px desktop, text scale 2.0)
- build/screenshots/20261211-102736-b2b79260/mentor_screen_en_375_light.png (375px phone, reference)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildEmptyState `Wrap`, ~lines 983-1006; _buildFeatureChip, ~lines 1013-1019)
- lib/l10n/app_es.arb (mentorCapabilitySchedule ~line 8176; mentorCapabilityTopics; mentorCapabilityProgressShort)

## Current
The empty-state `Wrap` mixes three `ActionChip`s whose labels are very different lengths: "Programar y reprogramar lecciones" and "Ayudarte a decidir qué estudiar a continuación" versus the short "Ver Progreso". At 375px (es) each chip settles on its own centered run, producing three pills whose widths differ by 3-4x - the shortest chip is a small stub under two near-full-width pills. The same imbalance is worse at text scale 2.0 (1200px), where the long labels dominate the row. There is no common width or height, so the group reads as an accidental stack instead of one set of quick actions.

## Proposed
Make the three capability actions visually uniform. Simplest: replace the `Wrap` with a `Column` (or `Wrap` with fixed-width children) of equal-width `OutlinedButton.icon`/`ActionChip`s, using short labels for all three - e.g. reuse short forms like "Programar", "Progreso", "Temas" (add short l10n keys next to the existing `mentorCapability*` strings in both `app_en.arb` and `app_es.arb`). Keep the icons. Each action should be single-line and share the same height and horizontal extent at every text scale; if a label must wrap at 2.0x, all three should wrap consistently rather than only the long ones.

Widget-level change in `mentor_screen.dart` plus new l10n keys.

## Acceptance
- [ ] Phone 375px (en and es): three capability actions share one consistent pill size, single-line labels, no clipping
- [ ] Text scale 2.0 at 1200px: no mixed pill heights; labels degrade consistently
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (no hardcoded strings - new keys added to both arb files)
