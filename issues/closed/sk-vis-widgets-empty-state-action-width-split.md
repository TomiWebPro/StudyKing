# EmptyStateWidget gives its primary CTA two width contracts depending on an unrelated footer

Status: claimed by codex at 2026-12-12T19:12:41Z
Shard: widgets
Screenshots:
- build/screenshots/20261212-174926-d35d279e/lessons_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-174926-d35d279e/practice_empty_en_375_light.png (375px phone)
- build/screenshots/20261212-174926-d35d279e/lessons_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-174926-d35d279e/practice_empty_en_1200_light.png (1200px desktop)
- build/screenshots/20261212-174926-d35d279e/lessons_empty_en_375x2.0_light.png (375px phone, 2x text)
- build/screenshots/20261212-174926-d35d279e/practice_empty_en_375x2.0_light.png (375px phone, 2x text)
Source:
- lib/core/widgets/empty_state_widget.dart (EmptyStateWidget, action `SizedBox(width: footer == null ? null : 320)` ~lines 61-79)
- lib/features/practice/presentation/widgets/practice_empty_state.dart (PracticeEmptyState passes a footer)

## Current
The same shared `EmptyStateWidget` renders its filled primary CTA with two unrelated width rules. With no footer the button hugs its label: measured 152x44 dp on `lessons_empty` at 375 and at 1200. With a footer it is pinned to `SizedBox(width: 320)`: measured 311x44 dp at 375 (content column minus padding) and 320x44 dp at 1200 on `practice_empty`. Only the hugging variant grows with text scale (255x63 dp at 2x), while the pinned one stays at 311x63 dp. So the width of the primary action is decided by whether an unrelated secondary footer exists, and "Add Subject" on Practice spans the whole column while "Start AI tutoring" / "Create study plan" render as a narrow pill.

## Proposed
Widget-level fix in `empty_state_widget.dart`: give the action one contract in both branches. Recommended: wrap the `FilledButton.icon` in `ConstrainedBox(constraints: BoxConstraints(maxWidth: 320))` so it hugs its label but never exceeds the footer's 320dp cap; alternatively make both branches full-width inside the existing 520dp content constraint. Delete the `footer == null ? null : 320` conditional so adding a footer cannot change the primary CTA width.

## Acceptance
- [ ] Phone 375px: lessons_empty, planner_empty and practice_empty show the same primary-CTA width rule (same width for comparable label lengths) in en and es
- [ ] Desktop 1200px+: the primary CTA is capped at 320dp (or consistently full-width) on every EmptyStateWidget call site
- [ ] At 2x text scale the primary CTA still fits or wraps inside the 520dp content column on phone
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
