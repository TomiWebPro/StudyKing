# Extra-mode card group has no section heading, unlike every other group on the Practice screen

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:43Z
Shard: flows
Screenshots:
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone, es)
Source:
- lib/features/practice/presentation/screens/practice_screen.dart (_buildBody, ~line 1378; _buildExtraModes, ~line 1388; _buildSubjectSection, ~line 1449)

## Current
The Practice screen has two labelled sections: "Practice Modes" (inside `PracticeModeGrid`) and "Your Subjects" (`SectionHeader`, only when there is more than one subject). Between them sits the five-card block (Exam Mode / Source Practice / At-Risk Questions / Question Bank / Exam History) with no heading at all, separated from the mode grid by `verticalSpacing * 2`. Because it follows the grid at double spacing, it reads as an unlabeled continuation of the modes rather than as its own group of entry points, and there is no cue that these cards are a different category (exam, source, at-risk, bank, history). At 1200px the gap makes the missing label more conspicuous.

## Proposed
Screen-level fix: add a `SectionHeader` (e.g. `Icons.more_horiz`, new l10n key "More practice" / "Más práctica") directly above the extra-mode `Wrap`, using the same `listPadding` gutter as "Your Subjects", and keep the existing spacing between header and cards. Add the key to both `app_en.arb` and `app_es.arb`.

## Acceptance
- [ ] Phone 375px and desktop 1200px+: a heading appears above the extra-mode cards in `en` and `es`, styled like "Your Subjects".
- [ ] Heading text is localized (no hard-coded string); es does not overflow or wrap awkwardly at 375px.
- [ ] The five cards, their order and their gutters are unchanged.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
