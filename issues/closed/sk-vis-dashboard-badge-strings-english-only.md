# Achievement names and descriptions are hardcoded English in BadgeDefinitions

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:42Z
Shard: dashboard
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_light.png (375px phone, es)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_1200_light.png (1200px desktop)
Source:
- lib/features/dashboard/data/models/badge_model.dart (BadgeDefinitions.all, ~lines 64-126)
- lib/features/dashboard/presentation/widgets/badges_card.dart (BadgesCard, Chip label ~line 60)
- lib/features/dashboard/services/dashboard_service.dart (BadgeDisplay mapping ~line 166)

## Current
All six badge definitions carry English literals for their user-facing text:
'First Step' / 'Answered your first question!', 'Century Club' /
'Answered 100+ questions!', 'Accuracy Gold' / 'Achieved 90%+ accuracy!',
'Daily Scholar' / 'Studied consistently today!', 'Dedicated Learner' /
'Studied 10+ hours total!', 'Weekly Warrior' / 'Active for a full week!'.
`BadgesCard` renders `badge.name` directly as a Chip label
(badges_card.dart:60) and the same strings are persisted into `BadgeModel` and
surfaced through `BadgeDisplay`, so in the `es` locale the achievements section
still shows English names. The dashboard golden only captures the top 800px
(the achievements card is further down the same screen), but the en/es
dashboard goldens are the surface where this leaks: none of these strings goes
through `AppLocalizations`, so the localization pipeline cannot translate them.

## Proposed
Model/presentation change: keep the stable English ids ('first_attempt',
'century', ...) but stop storing display text in the model. Either add ARB keys
per badge (`badgeFirstStepName`/`Desc`, ... `badgeWeeklyWarriorName`/`Desc`,
en + es) and resolve them by id in the widget, or store `nameKey` /
`descriptionKey` and translate at render time. Persisted `BadgeModel`s should
store the id and resolve the label on display so a locale switch re-renders in
the new language (AGENTS.md locale-switching rule).

## Acceptance
- [ ] es: achievements chips show Spanish badge names (no English "First Step"/"Daily Scholar")
- [ ] en: names and descriptions unchanged
- [ ] Badge ids remain stable English keys; no user-facing English literals remain in `BadgeDefinitions`
- [ ] Switching locale re-renders badge labels without restarting the screen
- [ ] Desktop 1200px+: same labels, chip row wraps without overflow
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
