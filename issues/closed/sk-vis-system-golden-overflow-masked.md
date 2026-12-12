# Golden suite throws away RenderFlex overflow, so broken layouts can pass CI

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:46Z
Shard: system
Screenshots:
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/tutor_screen_en_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_en_375_light.png (375px phone)
Source:
- test/features/dashboard/presentation/dashboard_screen_golden_test.dart (no-op `FlutterError.onError` lines 565-569; `takeException()` drain line 585)
- test/features/teaching/presentation/tutor_screen_golden_test.dart (no-op handler + "overflow IS the regression" comment lines 342-355)
- test/features/practice/presentation/screens/practice_screen_golden_test.dart (`_drainPendingExceptions` lines 454-455, called at 508 and 540; comment lines 440-452: `renderWidgetToPng` triggers `RenderFlex` overflow at 375px)
- test/features/lessons/presentation/lesson_list_screen_golden_test.dart (dump-only handler lines 163-170)
- test/features/planner/presentation/planner_screen_golden_test.dart (dump-only handler lines 113-120)
- test/features/mentor/presentation/mentor_screen_golden_test.dart (dump-only handler lines 82-89)

## Current
All six screen golden tests deliberately neutralize overflow reporting: dashboard and tutor replace `FlutterError.onError` with a no-op, the other four only `dumpErrorToConsole`, and practice additionally drains the binding's pending exceptions after every render. The tests' own comments state that real RenderFlex overflows occur at 375px (e.g. the tutor's `LessonProgressBar` Row). Because the exception is consumed, the test still passes. Scanning every PNG in the current run for the yellow/black overflow indicator finds none, so the overflow is not preserved in the golden image either, contrary to the comments' assumption that it is "visible in the golden itself". Net effect: an overflowing phone layout is invisible both to the test result and to the baseline image, and when someone fixes it the golden diff looks like an unexplained regression.

## Proposed
Stop discarding the diagnostic in the six screen golden tests:
- Collect each `FlutterErrorDetails` per matrix cell and assert against a small explicit allowlist (e.g. `'tutor 375 en': 1`), failing on anything new; or fix the layouts first and assert the list is empty.
- Remove the `_drainPendingExceptions`/`takeException()` loops once layouts are clean.
- Keep console dumping for debugging if useful, but always re-record for the assertion.

## Acceptance
- [ ] Phone 375px matrix: a deliberately overflowing widget in any screen golden makes the test fail with the RenderFlex message
- [ ] Desktop 1200px+: unchanged goldens still match
- [ ] Current suite passes either with an explicit documented allowlist or with zero recorded overflows after the layout fixes
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
