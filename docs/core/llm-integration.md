# LLM Integration

## Overview

StudyKing is **model-agnostic** and supports multiple AI providers. The LLM layer handles chat completions, streaming, agent-based tool use, token tracking, and task management.

## Supported Providers

| Provider | Type | Streaming | Backup Failover |
|---|---|---|---|
| **OpenRouter** | Remote (recommended) | Yes | Yes |
| **OpenAI** | Remote (direct) | Yes | Yes |
| **Ollama** | Local | Yes | Yes |
| **Custom** | OpenAI-compatible API | Yes | Yes |

### Fallback / Failover (B4)

Each `LlmConfiguration` supports a backup provider. If the primary provider returns a server error (5xx, timeout, connection failure), the system automatically retries using the backup configuration.

```dart
final config = LlmConfiguration(
  provider: LlmProvider.openRouter,
  apiKey: primaryKey,
  backupProvider: LlmProvider.ollama,
  backupApiKey: null,          // Local, no key needed
  backupBaseUrl: 'http://localhost:11434',
  backupModel: 'llama3',
);
```

## Optional document preparation with Jev

In **Settings → API Keys → Document preparation with Jev**, enter a separate TypeSafe key and save. Clear the key and save to disable Jev. Native platforms use secure storage. Web keeps the key in session memory. Enabling this feature sends extracted material and candidate topic names to TypeSafe, even with a local primary LLM.

[Jev 1.16](https://docs.typesafe.ai/models) can choose **unsure** for every decision. That choice always defers to the existing LLM path, as do missing or invalid answers, errors, timeouts after five seconds, and scores below the cutoffs. The chosen option’s probability and the model’s confidence must both meet the cutoff. These initial cutoffs have not been calibrated on StudyKing materials.

| Decision | Cutoff | Effect |
|---|---|---|
| Choose an existing topic | 90% | Skip the classification call for that source or chunk. Up to 254 topics fit alongside the unsure option. |
| Identify a chunk containing only boilerplate | 98% | Skip its summary and question calls. Omit it from lesson, slide and flashcard prompts only when the chunk index covers the original text. |
| Confirm section boundaries in a mentor import | 98% | Use the existing headings and bodies directly. Unstructured input and rejected splits go to the LLM parser. |

Topic selection and screening share one request per chunk. If there are no candidate topics, Jev can still screen the chunks. Uncertain material stays in the LLM input. If every chunk is flagged, all chunks are retained. The source library keeps the original text, chunk indices and page references.

Every classifier answer - Jev's exact candidate title or the LLM's free text - is resolved to one canonical candidate topic before it is counted, so case or punctuation variants ("Biology", "biology.") never split the vote. Votes are tallied per classifier, and the stored confidence has one documented meaning: the winning vote count divided by every chunk attempted, with failures counting against it. The classifier(s) that earned the winning votes are stored alongside it as provenance (`jev`, `llm`, `jev+llm`).

The Jev classifier is described in one place (`JevClassifierDescriptor`: endpoint, model, credential service id, timeout, thresholds and pricing). Its key uses the same generic per-service credential API as other services, and the usage meter prices any model through a model→pricing lookup instead of a classifier-specific branch.

The usage meter records reported Jev tokens under ingestion, including decisions followed by an LLM call. Cost estimates use TypeSafe's standard endpoint input rate and free output. The existing LLMs still write all study materials and extract new syllabus topics.

## Core Services

### LlmService (`lib/core/services/llm/llm_chat_service.dart`)

The central LLM communication service. Supports both streaming and non-streaming chat.

- **Rate limiting:** Token-bucket per-user (20 tokens/sec) + 500ms minimum interval
- **Error mapping:** HTTP status codes → user-friendly error messages
- **Task tracking:** Integrates with `LlmTaskManager` for visibility
- **Usage metering:** Records token usage via `LlmUsageMeter`

```dart
// Stream a response
final stream = llmService.chatStream(
  message: 'Explain Newton\'s laws',
  modelId: 'gpt-4o',
  systemPrompt: 'You are a physics tutor...',
  feature: 'teaching',
);

// Non-streaming
final result = await llmService.chat(
  message: 'Summarize this topic',
  modelId: 'claude-3-haiku',
  feature: 'mentor',
);
```

### LlmTaskManager (`lib/core/services/llm_task_manager.dart`)

Provides visibility into active LLM operations. Used by the **LLM Task Manager Screen** to display running tasks, completed tasks, and failures.

- `createTask(feature, modelId)` → unique task ID
- `startTask(taskId)`, `completeTask(...)`, `failTask(...)` → lifecycle tracking

### LlmUsageMeter (`lib/core/services/llm_usage_meter.dart`)

Records token consumption per feature, model, and timestamp. Useful for cost tracking and analytics.

### EmbeddingService (`lib/core/services/llm/llm_embeddings_service.dart`)

Generates vector embeddings from text using any supported provider. Useful for semantic search and RAG.

```dart
// Generate embedding for a text
final result = await embeddingService.embed(
  text: 'What is Newton\'s first law?',
  modelId: 'text-embedding-3-small',
);
```

### ModelListingService (`lib/core/services/llm/llm_model_service.dart`)

Fetches available models from the configured provider. Supports OpenRouter, OpenAI, and Ollama model listing endpoints.

```dart
final result = await modelService.fetchAvailableModels();
final model = modelService.getModelById('gpt-4o', models);
```

## Agent System (`lib/core/services/llm_agent/`)

For complex multi-step AI interactions, StudyKing uses an agent pattern:

| Component | File | Purpose |
|---|---|---|
| `LlmAgent` | `llm_agent.dart` | Top-level agent orchestrator with loop control |
| `AgentLoop` | `agent_loop.dart` | Main execution loop: think → act → observe |
| `AgentTool` | `agent_tool.dart` | Abstract tool definition (name, description, execute) |
| `AgentMemoryStore` | `agent_memory.dart` | Persistent key-value store for student facts, session summaries, and student profiles |
| `IdleExecutor` | `idle_executor.dart` | Proactive agent triggers without user input |

### Mentor Tools (`lib/features/mentor/services/tools/`)

The mentor mode uses concrete tool implementations:

| Tool | Purpose |
|---|---|
| `CreatePlanTool` | Create or modify study plans |
| `GenerateLessonBlocksTool` | Generate lesson content blocks |
| `GetStudentStatsTool` | Retrieve student performance stats |
| `GetWeakTopicsTool` | Identify topics needing attention |
| `ScheduleLessonTool` | Book or reschedule lessons |
| `SearchQuestionsTool` | Search the question bank |

## Configuration

AI configuration flows through Riverpod providers (`lib/core/providers/llm_providers.dart`):

- `apiKeyProvider` — Primary API key
- `apiBaseUrlProvider` — Custom base URL
- `selectedModelProvider` — Active model ID
- `taskModelConfigProvider` — Models for single kinds of work (Settings > Models per task); ids of another provider are left out
- `llmProviderProvider` — Active provider enum
- `backupLlmProviderProvider` — Backup provider enum
- `backupApiKeyProvider` / `backupBaseUrlProvider` / `backupModelProvider` — Backup config

These are populated from saved settings during app initialization and writable through Settings.
