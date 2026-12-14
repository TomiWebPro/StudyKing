# Test placement: only 2 mirrored test files missing (both mentor) + assertion-less smoke test

Status: claimed by sk-fixer-5h at 2026-12-13T23:39:38Z
## Severity
Minor — 438/440 sources mirrored (99.5%); both gaps are indirectly covered, and all 12 sampled provider tests already clear the behavioral-assertion bar.

## Audit source
Read-only code audit, test coverage (Dec 2026). Enumerated all in-scope `lib` files vs the AGENTS.md placement table; `mockito`/`mocktail` zero (12 hits are comments saying not to use them); zero skipped tests; zero files mixing unit + widget tests; `ProviderScope` overrides, hand-written fakes, `pumpAndSettle`, `NavigatorObserver` all pervasive. Placement table: core 108→164 (0 missing), dashboard 31→39, flashcards 14→14, focus_mode 9→10, ingestion 15→16, lessons 14→16, llm_tasks 4→7, mentor 40→44 (2 missing), onboarding 5→5, planner 57→67, practice 41→52, questions 21→30, quickguide 5→5, sessions 10→10, settings 12→28, subjects 21→27, teaching 33→37.

## Affected area
- `lib/features/mentor/services/syllabus_focus_service.dart` → missing `test/features/mentor/services/syllabus_focus_service_test.dart` (indirectly covered via `switch_syllabus_focus_tool_test`, `review_mistakes_tool_test`, `mentor_context_builder_test`).
- `lib/features/mentor/services/tools/prep_tool.dart` → missing `test/features/mentor/services/tools/prep_tool_test.dart` (indirectly covered via `refresh_mastery_tool_test`, `pre_generate_lesson_tool_test`, `ingest_pdf_to_kb_tool_test`, `enqueue_question_variants_tool_test`; base class for 3+ agent tools).
- `test/app_test.dart:7-9` — `testWidgets('App loads successfully')` (smoke `pumpWidget`) with **zero assertions**.

## How to resolve
1. Add the two mirrored test files (or record here that indirect coverage is deemed sufficient — either way close the 438→440 gap deliberately).
2. Give `app_test.dart:7` one expectation (e.g. shell renders / a destination exists) so the app's front door isn't assertion-free.

## Acceptance criteria
- [ ] Both mirrored files exist (or written decision recorded); smoke test asserts.
- [ ] Full `flutter test` passes.

## Related findings
`widget-tests-hive-io-and-empty-catches`. (Also see the data-layer test-gap issue for the missing `hive_init`/`adapter_typeid`/migration tests.)
