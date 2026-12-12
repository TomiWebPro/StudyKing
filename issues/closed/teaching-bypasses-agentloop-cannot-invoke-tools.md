# Teaching mode bypasses AgentLoop — live lessons cannot invoke any tools

Status: claimed by builder at 2026-10-20T02:42:45Z
## Summary

During an active tutoring lesson (teaching mode), the LLM is unable to invoke
**any** of the 26 mentor tools (e.g. `explain_differently`, `suggest_practice`,
`create_practice_session`, `read_source_content`, `search_sources`). This is
because `ConversationManager.sendMessage` calls `LlmService.chatStream()`
directly — a raw chat completion with no tool-calling infrastructure — instead
of routing through `AgentLoop.run()` / `ToolRegistry` as the mentor flow does.

The system prompt is correctly enriched (confusion-detection directive at
`prompts.dart:89-92`, mastery context at `tutor_service.dart:273-288`), but the
LLM output is emitted as a plain string. Tool-call JSON in the response would be
rendered verbatim to the student rather than executed.

## Code Evidence

### 1. ConversationManager bypasses AgentLoop

`lib/features/teaching/services/conversation_manager.dart:293-301`:

```dart
await for (final chunk in _llmService.chatStream(
  message: content,
  modelId: _modelId,
  memory: _memory,
  systemPrompt: '${entry.systemPrompt}\n\n${entry.userPrompt}',
  feature: 'teaching',
))
```

A grep for `AgentLoop` across `lib/features/teaching/` returns **zero** matches.
`AgentLoop` and `ToolRegistry` are never imported, instantiated, or referenced
in the teaching feature.

### 2. LlmAgent in TutorService is only used for prep, not conversation

`lib/features/teaching/services/tutor_service.dart:65` declares:

```dart
LlmAgent? _llmAgent;
```

It is wired at line 107 and used **only** for `enqueuePrepTask` (lines 489, 509,
590):

```dart
_llmAgent!.enqueuePrepTask(...)
```

The `AgentLoop` that runs `_llmAgent` is only used during idle / off-line prep
window, never during a live tutoring turn.

### 3. 26 mentor tools are registered but unavailable to teaching

`lib/core/providers/llm_agent_providers.dart:49` — `llmAgentToolsProvider`
returns 26 tools, all from `lib/features/mentor/services/tools/`:

```dart
return [
  ExplainDifferentlyTool(...),           // explain_differently
  SuggestPracticeTool(...),               // suggest_practice
  ScheduleLessonTool(...),               // schedule_lesson
  CreatePracticeSessionTool(...),        // create_practice_session
  ReadSourceContentTool(...),             // read_source_content
  SearchSourcesTool(...),                 // search_sources
  RevisitSourcesTool(...),                // revisit_sources
  ReviewMistakesTool(...),                // review_mistakes
  SwitchProviderTool(...),                // switch_provider
  // ... 17 more mentor tools
];
```

These tools are consumed by `llmAgentProvider` (`lib/core/providers/llm_agent_providers.dart:321`),
which feeds `AgentFactory.create()`. That `AgentLoop` is only used in the mentor
chat flow. No equivalent wiring exists for `ConversationManager`.

## Why This Matters (Vision Alignment)

The StudyKing vision (Vision Next-Term §3.1–§3.3) expects the live tutor to be
able to:

- **Vary explanations** when confused (`explain_differently` tool) — the system
  prompt has a confusion-detection directive, but the LLM cannot invoke the tool
  to generate an alternative explanation.
- **Suggest practice** on weak topics (`suggest_practice` tool) mid-lesson.
- **Read source content** to ground answers in the student's ingested materials
  (`read_source_content`, `search_sources`).
- **Review past mistakes** (`review_mistakes`).

Without `AgentLoop`, these tools are dead code during teaching mode. The LLM may
generate tool-call text in its output, but it will be shown to the student
verbatim rather than executed.

## Related Closed Issues (sub-aspects already resolved)

- `e2e-teaching-missing-explanation-variation-tool.md` — resolved: the
  `explain_differently` tool **exists** and is **registered** for the mentor
  agent. But it is not wired into teaching mode because teaching bypasses
  `AgentLoop`.
- `e2e-teaching-missing-context-injection.md` — resolved: confusion-detection
  directive and mastery context are now injected into the teaching system prompt.
  But tool invocation still cannot happen.

Neither closed issue addressed the architectural bypass itself.
