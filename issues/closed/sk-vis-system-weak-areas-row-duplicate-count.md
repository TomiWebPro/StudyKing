# Weak-areas subject row repeats the subject name and weak-topic count twice

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: system
Screenshots:
- build/screenshots/20261212-033857-101a3d99/overlay_weakPopulated_en_375_light.png (375px phone)
- build/screenshots/20261212-033857-101a3d99/overlay_weakPopulated_es_375_light.png (375px phone, es)
- build/screenshots/20261212-033857-101a3d99/overlay_weakPopulated_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (_buildContent subtitleBuilder ~lines 81-82; trailingBuilder ~lines 83-85; _WeakTopicBadge ~lines 108-121)
- lib/features/practice/presentation/widgets/subject_selection_sheet.dart (row Semantics wrapper ~lines 43-45; ListTile title/subtitle ~lines 53-54; trailing ~line 55)

## Current
The weak-areas row paints the weak-topic count twice: once as the ListTile subtitle and once in the trailing `StatusBadge`. OCR of the PNGs reads `Algebra 1 weak topic 1 weak topic` (en) and `Algebra 1 tema débil 1 tema débil` (es), and a semantics dump of the rendered row reports `Select Subject Algebra\nAlgebra\n1 weak topic\n1 weak topic` - the subject name is also announced twice (`Select Subject Algebra` from the outer `Semantics(label:)` plus the ListTile title `Algebra`), because the wrapper adds a label without replacing the child's semantics. The row therefore spends two of its three text slots on the same number, and TalkBack/VoiceOver hear four fragments where two would do.

## Proposed
Widget-level (single row + its semantics wrapper):
- Keep the trailing badge as the one visual carrier of the count and drop `subtitleBuilder` (or change the subtitle to non-duplicative information such as the subject code or a `Review needed` string from l10n).
- Replace the hand-written `Semantics(label: '${l10n.selectSubject} ${subject.name}')` with either no wrapper (ListTile already exposes title/subtitle/trailing) or `Semantics(container: true, excludeSemantics: true, button: true, label: '${subject.name}, ${l10n.weakTopicsCount(n)}')` so the label replaces instead of concatenating.
- Keep en/es labels localized; no new hardcoded English.

## Acceptance
- [ ] Phone 375px: the row shows the weak-topic count once, and its semantics reads exactly one subject name and one count (e.g. `Algebra, 1 weak topic, button`), in en and es
- [ ] Desktop 1200px+: same single-count row and semantics inside the 640dp sheet
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
