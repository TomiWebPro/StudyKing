# Weak-areas row prints the weak-topic count twice

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-032101-d279eac1/overlay_weakPopulated_en_375_light.png (375px phone)
- build/screenshots/20261212-032101-d279eac1/overlay_weakPopulated_es_375_light.png (375px phone, es)
- build/screenshots/20261212-032101-d279eac1/overlay_weakPopulated_en_1200_light.png (1200px desktop)
Source:
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (WeakAreasSheet._buildContent, ~lines 80-87)
- lib/features/practice/presentation/widgets/subject_selection_sheet.dart (SubjectSelectionSheet row builder, ~line 10+)

## Current
In the populated weak-areas sheet the Algebra row shows the identical localized string twice: as the row subtitle ("1 weak topic", onSurfaceVariant, ~85-155dp from the start at 375px) and again inside the trailing primaryContainer pill ("1 weak topic", onPrimaryContainer, ~255-338dp). The source passes `l10n.weakTopicsCount(...)` to both `subtitleBuilder` and `trailingBuilder`, so every subject row repeats its count in two different type/colour treatments. The same duplication is rendered in en and es, on phone and desktop.

## Proposed
Widget-level: keep exactly one count presentation per row. Prefer keeping the trailing `_WeakTopicBadge` (it is the compact, scannable form) and either remove `subtitleBuilder` or make the subtitle carry different information (e.g. the subject's topic total or a "tap to practise" hint). If the subtitle is kept as the count, drop the badge instead. Do not change the sheet's width or the badge styling.

## Acceptance
- [ ] Phone 375px: each subject row shows the weak-topic count exactly once, in en and es; no row becomes empty or taller than before
- [ ] Desktop 1200px+: same single-count row inside the 640dp sheet
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
