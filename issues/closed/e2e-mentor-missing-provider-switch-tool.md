# No agent tool for switching AI provider at runtime — mentor cannot confirm provider changes

Status: claimed by e2e-provider-switch-owner at 2026-10-17T13:52:41Z (took over from e2e-agentic-builder, stale)
## Vision ref

`docs/vision_next_term.md` §3.1 (Scenario simulations):
> "List tools the agent needed vs tools it had (gap → new-tool issue)."

Dry-run-test scenario `scenario_longterm_user_accelerates.md` Step 3 (PASS but GAP):
> "Settings → AI Provider screen exists… But no `AgentTool` wraps it."

`agent_must_read.md`: "The platform should support both local and remote AI providers…
remain model-agnostic."

## Closeness: MISSING

All 11 registered mentor tools (`llmAgentToolsProvider`,
`lib/core/providers/llm_agent_providers.dart:27-83`) are domain tools (plan, schedule,
stats, etc.). **No agent tool wraps provider/model configuration.** The mentor LLM can
discuss switching to Ollama but cannot execute the change via a tool call and get
confirmation. The `LlmConfiguration` model supports providers and backup failover
(`lib/core/services/llm/llm_chat_service.dart:19-64`) but is only reachable via the
Settings UI, not via the agent tool registry.

## Severity

Minor — provider switching is available via Settings UI, but the agent cannot perform or
confirm the switch conversationally.

## Affected area

`lib/core/providers/llm_agent_providers.dart:27-83` — tool registry. No provider-config tool.
`lib/features/settings/` — settings UI exists but no agent tool wraps it.

## Student impact

A student says "Switch to Ollama instead of OpenRouter." The mentor can explain the
trade-offs but cannot call a tool to apply the change and confirm it with the student.

## Steps to reproduce

1. Student has OpenRouter configured.
2. In mentor chat, say: "Switch to Ollama instead of OpenRouter."
3. Observe: the mentor can discuss it but has no `SwitchProviderTool` to execute the
   change — it must instruct the student to go to Settings manually.

## Expected per vision vs Actual

- **Expected:** A `SwitchProviderTool` (or `ConfigureProviderTool`) registered in
  `llmAgentToolsProvider` that updates `LlmConfiguration` and returns the new provider.
- **Actual:** No such tool exists. Settings UI (`lib/features/settings/`) handles provider
  config but is not exposed to the agent. The B4 failover mechanism
  (`llm_chat_service.dart:180-234`) is automatic on failure, not agent-initiated.

## Code analysis

- `lib/core/providers/llm_agent_providers.dart:27-83` — 11 tools registered; none for
  provider configuration.
- `lib/features/settings/data/models/settings_model.dart` — `LlmConfiguration` / provider
  config exists but is UI-only.
- `lib/core/services/llm/llm_chat_service.dart:19-64` — `LlmConfiguration` supports
  `backupProvider`/`backupModel` but no agent tool modifies it.

## Solidification criteria

A student says "Use Ollama locally," the mentor calls `switch_provider` with
`provider: 'ollama'`, and responds: "Switched to Ollama. You can update your default
model in Settings." The change takes effect immediately for subsequent chats.
