# Phone bottom bar hides every unselected label at 1.5x even though labels are clamped to 1.35x

Status: open
Shard: system
Screenshots:
- build/screenshots/20261214-054849-aa3c6119/app_shell_en_375x1.5_light.png (375px phone, 1.5x text)
Source:
- lib/main.dart (StudyKingShell NavigationBar `labelBehavior`, ~lines 917-936)

## Current
At 1.5x text scale on a 375px phone, the bottom NavigationBar shows only the selected destination's label ("Home"); Subjects, Practice, Mentor and Focus render as bare icons (visible in the PNG). The bar's text is wrapped in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.35)`, so no label can ever render larger than 1.35x, but `labelBehavior` is computed from the *unclamped* scaler: `MediaQuery.textScalerOf(context).scale(14) > 18` fires at ~1.286x. The labels are therefore dropped before the clamp limit they were designed around is reached, costing four destination labels with no layout benefit. The desktop NavigationRail keeps all labels (`labelType: all`), so the same user at 1.5x gets labels on a tablet/desktop and icons-only on a phone.

## Proposed
Evaluate the label-visibility decision against the same clamped scaler that renders the labels, so the two cannot disagree. Simplest: since the text is already clamped to 1.35x, keep `NavigationDestinationLabelBehavior.alwaysShow` on phones and let the clamp handle width; if a real overflow is measured in `es`, move the `labelBehavior` decision inside the clamped MediaQuery (e.g. a `Builder` child) and only switch to `onlyShowSelected` at a threshold above the clamp. Widget-level change in `StudyKingShell`; no screen changes.

## Acceptance
- [ ] Phone 375px: at 1.0x, 1.5x and 2.0x text (en and es, light and dark), all five destination labels remain visible, or labels are hidden only at a scale where the clamped label actually exceeds the available width
- [ ] Desktop 1200px+: NavigationRail behavior is unchanged
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
