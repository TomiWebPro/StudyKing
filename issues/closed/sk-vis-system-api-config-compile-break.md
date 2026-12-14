# `api_config_screen` mixes `ApiCredential` and `String`, so 7 of 10 golden tests can no longer compile

Status: claimed by sk-fixer-5h at 2026-12-13T21:46:32Z
Shard: system
Screenshots:
- build/screenshots/20261213-055603-44e9abd6/summary_row_en_375_light.png (375px phone; one of only 3 goldens that still render)
- build/screenshots/20261213-055603-44e9abd6/dashboard_nav_card_en_375_light.png (375px phone)
- build/screenshots/20261213-055603-44e9abd6/daily_activity_heatmap_en_375_light.png (375px phone)
Source:
- lib/features/settings/presentation/api_config_screen.dart (`_loadCurrentValues` lines 193, 197, 202, 206; `_saveKeys` lines 246, 251; unused import line 1)
- lib/core/providers/app_providers.dart (`apiKeyProvider` line 28)
- lib/core/providers/llm_providers.dart (`backupApiKeyProvider` line 42)
- lib/core/services/secure_api_key_service.dart (`ApiCredential` line 88)
- build/screenshots/LATEST.failed (verbatim flutter output, run 20261213-075317-1ef467b7)

## Current
`apiKeyProvider` and `backupApiKeyProvider` are `StateProvider<ApiCredential>`, but `_loadCurrentValues` assigns the credential directly into `TextEditingController.text` (`_apiKeyController.text = apiKey;` line 193, same for backup at 202) and into `String` fields (`_initialApiKey` 197, `_initialBackupApiKey` 206), while `_saveKeys` assigns the controller's `String` back into the provider state (246, 251). `flutter analyze lib/features/settings/presentation/api_config_screen.dart` reports 6 `invalid_assignment` errors plus an unused `secure_api_key_service.dart` import.

Because screen golden tests import this screen transitively, the golden export cannot compile 7 of 10 `*_golden_test.dart` files (dashboard_screen, lesson_list_screen, mentor_screen, planner_screen, practice_screen, tutor_screen, visual_states). This run is therefore a partial export: only the 3 widget goldens that do not import this screen produced PNGs, and there are no screen-level goldens at all - no dashboard, app shell, planner, mentor, practice, tutor or lessons screen and no empty/loading/error state surfaces - so navigation, theming and state UX cannot be audited until the build is fixed.

## Proposed
Source fix in the settings feature (not a visual tweak):
- `_loadCurrentValues`: assign the revealed secret to the text controllers and initial fields, e.g. `_apiKeyController.text = apiKey.reveal(); _initialApiKey = apiKey.reveal();` (same for `backupApiKey`), or change the fields to hold `ApiCredential`.
- `_saveKeys`: wrap the trimmed controller text before storing it, e.g. `ref.read(apiKeyProvider.notifier).state = ApiCredential(apiKey);` (same for backup), keeping the plain `String` for `SettingsUpdate`.
- Drop the now-unused `secure_api_key_service.dart` import if nothing else in the file references it.
- Re-run the golden export so all 10 golden test files load and the full visual matrix is regenerated.

## Acceptance
- [ ] Phone 375px: all 10 `*_golden_test.dart` files load and export PNGs, including dashboard_screen, lesson_list_screen, mentor_screen, planner_screen, practice_screen, tutor_screen and visual_states
- [ ] Desktop 1200px+: the same set exports for every size class the golden tests define
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
