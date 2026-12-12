# Accessibility guidelines (tap targets, labels, contrast) are never asserted automatically

Status: claimed by codex-vis-fixes at 2026-12-12T04:41:41Z
Shard: system
Screenshots:
- build/screenshots/20261212-031440-2cb4e765/app_shell_en_375_light.png (375px phone: 5 nav destinations)
- build/screenshots/20261212-031440-2cb4e765/dashboard_screen_es_375_light.png (375px phone, es: chips, icon buttons, KPI cards)
- build/screenshots/20261212-031440-2cb4e765/practice_screen_en_375_light.png (375px phone: mode cards, FAB)
- build/screenshots/20261212-031440-2cb4e765/tutor_screen_es_375_light.png (375px phone, es: chat bubbles, send button)
Source:
- test/helpers/visual_goldens.dart (visualMatrix ~lines 38-82; no accessibility assertions)
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (main ~lines 616-635)
- test/features/dashboard/presentation/dashboard_screen_test.dart (existing full-screen widget test to extend)
- lib/core/theme/app_theme.dart (chipTheme ~lines 139-147, iconButtonTheme ~lines 133-138, `_defaultTargetMin = 0` ~line 88)

## Current
Nothing in the repo asserts Flutter's built-in accessibility guidelines - a grep for `meetsGuideline`, `androidTapTargetGuideline`, `iOSTapTargetGuideline`, `labeledTapTargetGuideline` and `textContrastGuideline` across `test/` and `lib/` returns no matches. Accessibility is only checked by humans reading PNGs, which is exactly how the current open backlog accumulated dozens of a11y findings: chips whose tap targets shrink (`chip-tap-targets-shrink`), icon buttons below 48dp (`icon-button-touch-targets`), unlabeled icon buttons (`unlabeled-icon-buttons`), duplicated/missing semantics (`duplicate-semantics-labels`, `lesson-progress-semantics-bare-percent`), and hidden nav labels (`bottom-nav-six-tabs-hidden-labels`). Every one of those classes is caught automatically by `androidTapTargetGuideline`, `labeledTapTargetGuideline` or `textContrastGuideline`; without them, each fix depends on a scout noticing it again in a future screenshot run, and any regression passes CI silently. The existing screen tests already pump these exact screens with hand-written fakes at a default 800x600 surface, so the check is cheap to add.

## Proposed
Add guideline assertions to the existing pumped-screen tests (or a small dedicated `test/features/a11y_guidelines_test.dart` reusing their fakes), run at phone width in `en` and `es`:

```dart
tester.view.physicalSize = const Size(375, 800);
tester.view.devicePixelRatio = 1.0;
addTearDown(tester.view.reset);
final semantics = tester.ensureSemantics();
await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
await expectLater(tester, meetsGuideline(textContrastGuideline));
semantics.dispose();
```

Do this for dashboard, practice, mentor, planner, lessons and tutor. If the check currently fails, do not weaken it: record the failures in an explicit allowlist keyed by widget/semantics label, each pointing at its open issue, and fail on anything new (same pattern as the overflow-diagnostics issue). `textContrastGuideline` may be noisy for intentionally subdued text - exempt only what the Material spec exempts (disabled content), not body text.

## Acceptance
- [ ] Phone 375px: the guideline checks run for all six screens in en and es, and a deliberately undersized chip or unlabeled IconButton makes the suite fail
- [ ] Desktop 1200px+: contrast and tap-target checks also run on the wide layout
- [ ] Every current failure is either fixed or in a documented allowlist linked to its open issue; no check is skipped outright
- [ ] No `flutter analyze` warnings; affected widget tests pass
- [ ] Follows AGENTS.md (hand-written fakes, Riverpod overrides, i18n rules)
