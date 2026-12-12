# Sheet titles and ListTile rows sit on different gutters

Status: claimed by codex-study at 2026-12-12T10:38:21Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-063816-d756e1ac/overlay_weakPopulated_en_375_light.png (375px phone)
- build/screenshots/20261212-063816-d756e1ac/overlay_weakEmpty_en_375_light.png (375px phone)
Source:
- lib/features/practice/presentation/widgets/subject_selection_sheet.dart (SubjectSelectionSheet.build, sheetPadding ~lines 28-31; ListTile ~line 54)
- lib/features/practice/presentation/widgets/practice_sheet_template.dart (PracticeSheetTemplate.build, screenPadding ~lines 33-36; ListTile consumer in topic_selection_sheet.dart ~line 23)
- lib/features/practice/presentation/widgets/weak_areas_sheet.dart (_buildEmptyState ~lines 87-106; delegates to SubjectSelectionSheet ~line 76)
- lib/core/utils/responsive.dart (sheetPadding ~lines 98-104; screenPadding 12/16/24/32 ~lines 78-90)

## Current

In `overlay_weakPopulated_en_375_light.png` the sheet title "Weak Areas" starts on the 16px sheet gutter, but the subject row below is indented another 16px: the leading avatar starts at x=32 and the "Algebra" label at x=88. `SubjectSelectionSheet` wraps its body in `ResponsiveUtils.sheetPadding` (16px at 375, 32px at 1200) and then renders default `ListTile`s, which add their own 16px horizontal `contentPadding`. The empty state of the same sheet (`overlay_weakEmpty_en_375_light.png`) draws its check icon on the title gutter, so the content edge visibly shifts by 16px depending on which state the sheet is in. `PracticeSheetTemplate` has the same double inset (it pads with `screenPadding`, 12px on phone, and `TopicSelectionSheet` feeds it plain `ListTile`s). On desktop the row indent becomes 32 + 16 = 48px.

## Proposed

Widget-level: give every `ListTile` rendered inside a padded sheet `contentPadding: EdgeInsets.zero` (`SubjectSelectionSheet`, `TopicSelectionSheet`) so the sheet's own padding is the single gutter; or add a small shared `SheetListTile` under `lib/core/widgets/` that defaults to zero content padding and use it in both templates. Keep the title on the sheet padding, and do not change the sheet shape, width cap or copy.

## Acceptance

- [ ] Phone 375px: in Weak Areas (populated) the leading avatar and the title share one 16px left edge, the empty state keeps that same edge, and no row clips in `en` or `es`.
- [ ] Desktop 1200px+: title, avatar and row text share the 32px sheet gutter (no 48px row indent).
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
