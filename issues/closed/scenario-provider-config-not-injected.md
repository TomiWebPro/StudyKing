# Mentor context does not inject provider/model configuration — LLM cannot advise on provider status

Status: claimed by sk-provider-config at 2026-10-17T07:29:34Z
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List context the LLM needed vs what `AgentLoop` system prompt actually injects (gap →
> context-enrichment issue)."

Dry-run-test scenario `scenario_longterm_user_accelerates.md`:
> "Provider configuration is not injected into the agent context."

`agent_must_read.md`: "remain model-agnostic."

## Closeness: DRIFTING

`MentorContextBuilder.buildContextPrompt()` (`mentor_context_builder.dart:52-220`) injects
progress, mastery, plan, sessions, streak, and learning analytics — but **never queries
LLM provider configuration** (`SettingsService`, `LlmConfiguration`). The mentor LLM does
not know which provider is active, whether a backup is configured, or whether the current
provider is offline. So when a student says "I want to switch providers," the mentor
cannot accurately assess the current state.

## Severity

Minor — the mentor cannot give accurate provider advice; students must check Settings
manually.

## Affected area

`lib/features/mentor/services/mentor_context_builder.dart:52-220` — `buildContextPrompt()`
does not query LLM settings.

## Student impact

A student on a low-end device says "I'm having trouble connecting." The mentor cannot
say "I see you're on OpenRouter — would you like to switch to local Ollama?" because it
doesn't know the current provider.

## Steps to reproduce

1. Student has OpenRouter as primary, Ollama as backup.
2. Say in mentor chat: "Can you check my AI provider?"
3. Observe: mentor has no knowledge of which provider is configured — context doesn't
   include provider status.

## Expected per vision vs Actual

- **Expected:** System prompt includes current provider (OpenRouter/Ollama/OpenAI),
  whether backup is configured, and failover status.
- **Actual:** `MentorContextBuilder` imports and uses `StudyProgressTracker`,
  `MasteryGraphService`, `PlannerService`, `SessionRepository`, `LearningMethodAnalyticsService`
  — but **not** `SettingsService` or any LLM config provider.

## Code analysis

- `lib/features/mentor/services/mentor_context_builder.dart:1-21` — imports include
  `settings_service.dart:5` but `SettingsService` is only used for `getDailyCapMinutes()`
  (line 64), not provider config.
- `lib/features/mentor/services/mentor_context_builder.dart:52-220` — no provider/config
  query in `buildContextPrompt()`.
- `lib/core/providers/llm_providers.dart` — provider config exists but is not consumed by
  the context builder.

## Solidification criteria

A student on a failing provider says "Help me switch." The mentor responds: "I see
you're on OpenRouter and it's timing out. I can switch you to your Ollama backup —
confirm?" The provider and backup status are injected into the system prompt.
