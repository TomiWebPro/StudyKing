# Subject practice rows ignore the subject's stored identity colour

Status: claimed by codex-dec13 at 2026-12-13T00:11:10Z
Shard: flows
Screenshots:
- build/screenshots/20261212-212159-fb257e71/practice_screen_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-212159-fb257e71/practice_screen_es_1200_light.png (1200px desktop, es)
Source:
- lib/features/practice/presentation/widgets/subject_practice_card.dart (SubjectPracticeCard leading tile, ~line 26 and ~line 41)
- lib/core/utils/color_utils.dart (getSubjectColor, ~line 48)
- lib/features/subjects/presentation/subject_list_screen.dart (subject tile colour, ~line 142)

## Current
The "Your Subjects" rows on the Practice screen derive their leading tile colour from a hash of the subject's localised name (`ColorUtils.getSubjectColor(context, subject.name)`) and always draw `Icons.school`, instead of using the subject's stored `color` (hex) and `icon` fields. In the 1200px goldens the fixture subjects are Mathematics (`#4CAF50`) and Physics (`#2196F3`), yet neither stored colour occurs anywhere in the image (0 pixels counted for both), while the theme primary `(0,102,93)` is painted heavily in the same band. Because the hash is taken over the localised name, the same subject can also change colour when the locale changes (e.g. "Physics" and "Física" hash to different buckets), so the row's identity colour is neither stable across locales nor consistent with the Subjects screens, which use `ColorUtils.stringToColor(subject.color)`.

## Proposed
Widget-level change in `SubjectPracticeCard`: replace `ColorUtils.getSubjectColor(context, subject.name)` with `ColorUtils.stringToColor(subject.color)` (keeping the existing default for invalid hex) and pass `subject.icon` to `RowLeading.tile` instead of the hardcoded `Icons.school`. Keep the chevron and the due-count subtitle unchanged; no layout change intended.

## Acceptance
- [ ] Phone 375px (Your Subjects section): each row uses the subject's stored colour and icon, and the colour does not change when switching en ↔ es
- [ ] Desktop 1200px+: same, with the due-count subtitle and trailing chevron unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
