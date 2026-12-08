# Flutter test failure log - 2026-12-01

Status: open

## Verification run

- Command: `flutter test`
- Toolchain: Flutter 3.47.9, Dart 3.13.7
- Result: exit 1; `+13771 ~1 -87`; **87 failing tests**; 13,771 passing; 1 skipped; 44m50s
- `flutter analyze`: exit 0; `No issues found!`
- Commit tested: `c457810f` on base `4d215fc8`, before this logging-only commit and before rebasing onto `origin/master 8484e4f4`
- No test source, golden file, or application code was changed by this log; no failures were hidden or converted to passes.
- Raw local output at verification time: `$env:TEMP/studyking_test.log`; sanitized 87-line list: `$env:TEMP/studyking_failing_tests_clean.txt` (not versioned).
- Existing local `issues/open` was empty; 94 historical entries remain in `issues/closed`. This log records current failures without reopening or editing those entries.
- Separate already-addressed issue in this session: `test/widget_test.dart` referenced nonexistent `MyApp`; it was removed, and `flutter analyze` subsequently passed. It is not counted among the 87 test failures.
- Local agent issue `issues/claim.py` cross-platform `FileLock` change remains committed separately and is not a test failure.

## All 87 failing tests

One line per captured `[E]`, sorted lexicographically. `test/...` is repository-relative; raw output prefixed it with `C:/Users/Tomi/Documents/StudyKing/`. No causes are inferred without inspecting individual failure output.

```text
test/architecture/architectural_constraints_test.dart: Architectural constraints Core → Feature imports no core imports from feature modules
test/architecture/architectural_constraints_test.dart: Architectural constraints Feature → Feature imports no feature imports from other features
test/core/data/extraction/transcription_extractor_test.dart: TranscriptionExtractor transcribeAudio with file:// returns file_read_error for restricted file
test/core/services/llm_service_test.dart: LlmService task manager integration marks task as failed on error
test/core/services/llm/llm_chat_service_test.dart: LlmService backup provider fallback in chat does not cache the backup response under the primary model
test/core/services/llm/llm_chat_service_test.dart: LlmService backup provider fallback in chatStream does not cache the backup stream under the primary model
test/core/services/llm/llm_chat_service_test.dart: LlmService backup provider fallback in chatStream uses backup provider on server error
test/core/services/llm/llm_chat_service_test.dart: LlmService task manager integration marks task as failed on error
test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart: DailyActivityHeatmap goldens matches goldens across locale x theme
test/features/dashboard/presentation/widgets/daily_activity_heatmap_golden_test.dart: DailyActivityHeatmap goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart: DashboardNavCard goldens matches goldens across locale x width x theme
test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart: DashboardNavCard goldens RTL chevron flips compared to LTR
test/features/dashboard/presentation/widgets/dashboard_nav_card_golden_test.dart: DashboardNavCard goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/dashboard/presentation/widgets/summary_row_golden_test.dart: SummaryRow goldens matches goldens across locale x width x theme
test/features/dashboard/presentation/widgets/summary_row_golden_test.dart: SummaryRow goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/ingestion/providers/ingestion_providers_test.dart: ingestionProviders webScraperProvider behavioral: provider wires a scrape cache that serves fetches without network
test/features/lessons/presentation/lesson_list_screen_golden_test.dart: LessonListScreen goldens matches goldens across locale x width x theme
test/features/lessons/presentation/lesson_list_screen_golden_test.dart: LessonListScreen goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic clear conversation cancel does not remove messages
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic clear conversation confirm clears messages and shows welcome
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic reduce motion uses jump scroll behavior
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic sending plan message shows plan details
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic sends a message and shows response
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic sends multiple messages
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic shows error message when LLM fails
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic shows list view with messages
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic shows loading indicator while sending
test/features/mentor/presentation/mentor_screen_basic_test.dart: MentorScreen - Basic uses jump scroll with reduce motion enabled
test/features/mentor/presentation/mentor_screen_golden_test.dart: MentorScreen goldens matches goldens across locale x width x theme
test/features/mentor/presentation/mentor_screen_golden_test.dart: MentorScreen goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning plan message triggers roadmap confirmation dialog
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning plan without goal shows plan days message
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning roadmap dialog confirm creates roadmap and shows success
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning schedule confirmation dialog confirm schedules lesson
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning schedule dialog cancel returns to chat
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning sending schedule message shows schedule dialog
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Scheduling & Planning sends message with schedule intent and dialog shows topic
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Voice & Nudges shows voice input button when voice is available
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Voice & Nudges voice button starts listening on tap when available
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Voice & Nudges voice button stops listening on second tap
test/features/mentor/presentation/mentor_screen_interactions_test.dart: MentorScreen - Voice & Nudges voice input button hidden when voice not available
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic clear conversation cancel does not remove messages
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic clear conversation confirm clears messages and shows welcome
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic reduce motion uses jump scroll behavior
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic sending plan message shows plan details
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic sends a message and shows response
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic sends multiple messages
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic shows error message when LLM fails
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic shows list view with messages
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic shows loading indicator while sending
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Basic uses jump scroll with reduce motion enabled
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning plan message triggers roadmap confirmation dialog
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning plan without goal shows plan days message
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning roadmap dialog confirm creates roadmap and shows success
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning schedule confirmation dialog confirm schedules lesson
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning schedule dialog cancel returns to chat
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning sending schedule message shows schedule dialog
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Scheduling & Planning sends message with schedule intent and dialog shows topic
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Voice & Nudges shows voice input button when voice is available
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Voice & Nudges voice button starts listening on tap when available
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Voice & Nudges voice button stops listening on second tap
test/features/mentor/presentation/mentor_screen_test.dart: MentorScreen - Voice & Nudges voice input button hidden when voice not available
test/features/planner/presentation/planner_screen_golden_test.dart: PlannerScreen goldens matches goldens across locale x width x theme
test/features/planner/presentation/planner_screen_golden_test.dart: PlannerScreen goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/planner/presentation/widgets/daily_plans_section_test.dart: DailyPlansSection does not eagerly build all DailyPlanCards for large plan
test/features/planner/presentation/widgets/daily_plans_section_test.dart: DailyPlansSection renders large plan via virtualized ListView not eager Column spread
test/features/practice/services/practice_session_service_test.dart: PracticeSessionService autoSaveSession generates unique session IDs
test/features/settings/presentation/settings_screen_dialogs_test.dart: SettingsScreen - Dialogs tapping timeout shows timeout dialog with slider
test/features/settings/presentation/settings_screen_dialogs_test.dart: SettingsScreen - Dialogs timeout dialog has slider that can be adjusted
test/features/settings/presentation/settings_screen_extended_test.dart: SettingsScreen - Content & Session Tracking renders total cost tile
test/features/settings/presentation/settings_screen_extended_test.dart: SettingsScreen - Content & Session Tracking renders total tokens tile with correct count
test/features/settings/presentation/settings_screen_extended_test.dart: SettingsScreen - Sign Out Flow sign out clears API key and model providers
test/features/settings/presentation/settings_screen_extended_test.dart: SettingsScreen - Slider Validation timeout slider clamps to 30-300 range
test/features/settings/presentation/settings_screen_extended_test.dart: SettingsScreen - State Verification timeout value persists after dialog closes
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - Content & Session Tracking renders total cost tile
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - Content & Session Tracking renders total tokens tile with correct count
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - Dialogs tapping timeout shows timeout dialog with slider
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - Dialogs timeout dialog has slider that can be adjusted
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - Sign Out Flow sign out clears API key and model providers
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - Slider Validation timeout slider clamps to 30-300 range
test/features/settings/presentation/settings_screen_test.dart: SettingsScreen - State Verification timeout value persists after dialog closes
test/features/teaching/presentation/tutor_screen_golden_test.dart: TutorScreen goldens matches goldens across locale x width x theme
test/features/teaching/presentation/tutor_screen_golden_test.dart: TutorScreen goldens text-scale sweep stays readable at 1.0x/1.5x/2.0x
test/features/teaching/providers/teaching_providers_test.dart: tutorServiceProvider is singleton (behavioral)
test/integration/agentic_e2e/prompt_regression_test.dart: Prompt regression harness lesson plan prompt matches golden transcript v1
test/integration/agentic_e2e/prompt_regression_test.dart: Prompt regression harness teaching system prompt (tutorMessage) matches golden transcript v1
test/integration/agentic_e2e/scenario_validation_test.dart: Scenario .md verdict lint against current code §3.2: every issues/open/ reference in scenario .md files resolves to a real open issue
```
