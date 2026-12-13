# Widget tests do real Hive I/O; ~15 empty `catch (_) {}` blocks in tests

Status: open

## Severity
Minor — slow/flaky-test risk and swallowed setup failures, not app behavior.

## Audit source
Read-only code audit, test coverage (Dec 2026). (Checked and compliant: `toStringAsFixed` in `lib` — 18 hits spot-checked, all in CSV invariant-`en`, logs, LLM prompts, or `double.parse(…)` rounding; `dashboard_screen_golden_test.dart` (673 lines, no literal `expect`) asserts via the `visualMatrix` helper (`helpers/visual_goldens.dart:73-82`); same for other `*_golden_test.dart` files and aggregator `*_test.dart` re-export mains.)

## Affected area
- `test/features/practice/presentation/screens/practice_screen_test.dart:297-305` — `Hive.init` + 8× `await Hive.openBox(...)` in `setUpAll` of a widget-test file; same file `:308-309` has empty `catch (_) {}`.
- `test/features/sessions/presentation/session_history_screen_test.dart:101,148,151,154,157,160,163,166,169` — `Hive.openBox` seeding inside widget-test helpers (file acknowledges it at `:120-123`, but still contradicts the "prefer `fixedStudentId`… to avoid Hive I/O" convention).
- `test/features/sessions/presentation/session_tracker_screen_test.dart:141` — `Hive.init(hivePath)` in a widget-test file.
- Empty/minimal catches in tests: `test/main_screen_test.dart:307`; `practice_providers_test.dart:515,553`; `exam_session_screen_test.dart:220,321,324,330`; `planner_service_scheduling_test.dart:26`, `planner_service_plan_mgmt_test.dart:41`, `planner_service_generation_test.dart:49`; `mentor_service_test.dart:66`; `lesson_providers_test.dart:312`; `planner_screen_test.dart:87` (+ `planner_screen_test_helpers.dart:86`); shared helpers `hive_test_utils.dart:247,250`, `hive_init_helper.dart:40,80`, `fakes.dart:325` (high blast radius if they swallow real failures).

## How to resolve
1. Replace Hive setup in the three widget-test files with hand-written fakes + `fixedStudentId`/overrides (the dashboard golden at `dashboard_screen_golden_test.dart:421-429` is the in-repo exemplar).
2. Sweep the listed empty catches: log-or-remove (tests should fail loudly on unexpected setup errors).
3. Keep the `ProviderScope`-override / fake patterns that are already pervasive — this is alignment work, not new infrastructure.

## Acceptance criteria
- [ ] No `Hive.init`/`openBox` in widget-test files; no empty `catch (_) {}` in tests (grep-verified).
- [ ] Full `flutter test` passes (same or better runtime).

## Related findings
`test-placement-gap-two-mentor-files-and-smoke-assert`.
