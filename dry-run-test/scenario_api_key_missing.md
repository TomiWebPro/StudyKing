# Scenario: API-key missing / provider switch; offline / low-end device

**Persona:** New or returning user, no API key configured

## Goal

> "I don't have an API key. I want to switch providers. I'm on a low-end
> device or have a poor network connection."

## Step expectations

| Step | Expectation | Current code | Status |
|------|------------|-------------|--------|
| 1. User opens the app without any API key | App should show an empty state with clear guidance: "No API provider configured. Go to Settings → AI Provider to set up your key or use a local Ollama provider." The app should NOT crash or show a blank screen. | `lib/core/providers/llm_agent_providers.dart` — `llmAgentProvider` returns `null` when `apiKey` is empty. `lib/core/services/llm/llm_chat_service.dart` — `chat()` returns `Result.failure('API key is empty')`. `lib/core/services/llm/llm_chat_service.dart` — `chatStream()` yields 'API key not configured.' | PASS |
| 2. User navigates to Settings → AI Provider | Should see: OpenRouter, OpenAI, Ollama (local), Custom. Each with fields for API key, base URL, model name. Ollama should default to `http://localhost:11434`. | `lib/features/settings/` — settings screen exists. `lib/core/constants/app_api_config.dart` — Ollama/OpenAI default URLs. | PASS |
| 3. User selects Ollama (local, no key) | App should work without an API key when using Ollama. No key field should be required. | `lib/core/constants/app_api_config.dart` — `ApiSecrets.fromEnvironment` throws only in production if `openRouterApiKey.isEmpty`; Ollama config has no key requirement (`backupApiKey: null` in B4 example, line 25). `lib/core/providers/llm_providers.dart` — provider config stored in settings. | PASS |
| 4. User is offline / has poor connection | If the API call times out or fails, the app should fall back to the backup provider (B4 failover) and show a retry option. | `lib/core/services/llm/llm_chat_service.dart` — `_streamWithFallback` and `_callWithFallback` retry with backup on 5xx/timeout/connection failure. `lib/core/constants/timeouts.dart` — timeouts defined per environment. | PASS |
| 5. User is on a low-end device (low battery, high CPU) | Heavy prep tasks (embeddings, question generation) should defer until conditions improve. | `lib/core/services/system_monitor_service.dart` — `SystemMonitorService.canRunHeavyPrepNow` checks battery + CPU + saver; `NoopSystemMonitorService` and `PlatformSystemMonitorService` implemented. `lib/core/services/llm_agent/idle_executor.dart` consults it before heavy tasks. Wired at `lib/core/providers/llm_providers.dart`. | PASS |
| 6. User has no subjects but opens the mentor chat | App should guide the user to create a plan or add a subject, not show a generic error. | `MentorService._buildEmptyStartGuidedMessage` answers without a provider: `mentorNoSubjects` plus `mentorFirstSteps` (plan, standard curriculum, upload). | PASS |

## Tool/context audit

### Tools needed vs. tools available

| Tool needed | Available? | File |
|---|---|---|
| `get_syllabus_structure` (works offline with local Ollama) | YES | `lib/features/mentor/services/tools/get_syllabus_structure_tool.dart` — wraps syllabus resolver, no direct network call. |
| `create_plan` (works offline with local model) | YES | `lib/features/mentor/services/tools/create_plan_tool.dart` — delegates to PlannerService which does not require LLM for plan structure. |
| `generate_lesson_blocks` (heavy, network-dependent) | YES but blocks | `lib/features/mentor/services/tools/generate_lesson_blocks_tool.dart` — calls LLM; fails gracefully if offline. |
| Offline mode toggle tool | NO — not an agent tool | Settings allow offline mode but no agent tool wraps it. |

No missing-tools issue for this scenario — all needed tools exist.

### Context the LLM needs vs. what AgentLoop injects

| Context needed | Injected? | File |
|---|---|---|
| Provider / model / failover configuration | YES | `lib/features/mentor/services/mentor_context_builder.dart` — `_buildProviderStatusLine` injects active provider and backup/failover status when `_llmConfig` is non-null. |
| Offline / low-battery status | YES | `lib/features/mentor/services/mentor_context_builder.dart` — `_buildDeviceStatusLine` injects battery, CPU, and network status via `SystemMonitorService`. |
| Network connectivity type | YES | `lib/core/services/system_monitor_service.dart` — `networkType` reports wifi/cellular/null, surfaced in device-status line. |

**Gap:** Provider configuration and device status are now injected into the mentor
context (`mentor_context_builder.dart`), so the agent can proactively
suggest "switch to Ollama" and defer heavy prep under load. No remaining open gap
for this scenario.

## Comprehension rubric

| Criterion | Assessment |
|---|---|
| Reading level | PASS — `l10n.mentorNoSubjects` and settings strings are localised. |
| Actionability (one clear next action) | PASS — settings screen guides user to configure provider. |
| Confirmation discipline | PASS — provider changes require user to save in Settings, never silent. |

## Validation Results

Traced against code at:
`lib/core/providers/llm_agent_providers.dart`,
`lib/core/services/llm/llm_chat_service.dart`,
`lib/core/services/llm/llm_chat_service.dart`,
`lib/core/constants/app_api_config.dart`,
`lib/core/constants/timeouts.dart`,
`lib/features/mentor/services/mentor_service.dart`.

- Step 1: PASS — null agent + empty-key guard prevent crashes.
- Step 2: PASS — Settings → AI Provider screen exists.
- Step 3: PASS — Ollama works without API key.
- Step 4: PASS — B4 failover + timeouts handle network issues.
- Step 5: PASS — SystemMonitorService implemented at `system_monitor_service.dart` with `canRunHeavyPrepNow`, consulted by `IdleExecutor` before heavy tasks.
- Step 6: PASS — `MentorService._buildEmptyStartContext()` directs the mentor to offer a plan to new students. When the agent is unavailable, the guided reply offers plan, curriculum, and upload options.

The context includes provider configuration, device state, network type, and material inventory.
**Last re-traced:** 2026-12-31 against commit `f11219e01`
Tool audit: no missing tools for this scenario.
RESULT: all needed tools available (0 missing).
