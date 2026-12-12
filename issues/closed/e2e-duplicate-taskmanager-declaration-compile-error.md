# Duplicate `taskManager` declaration in `llmAgentProvider` — compile break in entire agent path

Status: claimed by sk-agentic-fixer at 2026-10-17T19:51:39Z
## Vision ref

`vision_next_term.md` §2.1 (fake-mode AgentLoop parser tests), §2.2 (every agent tool has an e2e trace), §4.3 (prep tools wired through `AgentFactory.create` with `taskManager` + `usageMeter`).

## Closeness

**CLOSE** in intent (the provider wires all prep tools, `IdleExecutor` deferral, and `usageMeter` injection correctly), but **FRAGILE** at compile time — a duplicate local declaration makes `llmAgentProvider` uncompilable, which silently nullifies the entire e2e agentic suite. The vision is *coded* but the file does not build. Drifting → close only when the duplicate is removed and tests compile.

## Severity

**BLOCKER** — no file in `lib/` transitively importing `llmAgentProvider` can compile. Mentor screen, tutor screen, and the entire `test/integration/agentic_e2e/` suite fail at compile time.

## Affected area

`lib/core/providers/llm_agent_providers.dart` — `llmAgentProvider` (Provider.family at line 242).

## Student impact

A real student opening the mentor or tutor screen would hit a compile-time or runtime failure on any build that includes this provider (e.g. release builds, integration tests, dev builds after the next `flutter pub get`). The agent framework — the core of "live lesson rendering is not enough, preparation dominates" — is entirely unreachable. All 23 registered tools are dead code. The student cannot interact with the AI mentor or tutor at all.

## Steps to reproduce

1. Open any file that imports or transitively depends on `llmAgentProvider`.
2. Run `flutter test test/core/providers/llm_agent_providers_test.dart`.

Or, as a real student journey:
1. User enables "Use AI mentor" in Settings (enters an API key).
2. User opens the Mentor screen (which reads `llmAgentProvider(studentId)` at `mentor_providers.dart:84`).
3. Build fails: the mentor agent is `null` because the provider cannot compile; the screen shows an empty/dead-end state.

## Expected per vision vs Actual in code

**Expected (`vision_next_term.md` §2.2):** *Every agent tool (`CreatePlanTool`, `ScheduleLessonTool`, …) has an e2e trace proving it is reachable from a realistic student utterance.*

**Actual:** `dart analyze` emits `duplicate_definition` at `lib/core/providers/llm_agent_providers.dart:252:9`. `flutter test` fails with:

```
lib/core/providers/llm_agent_providers.dart:252:9: Error: 'taskManager' is already declared in this scope.
  final taskManager = ref.watch(llmTaskManagerProvider);
        ^^^^^^^^^^^
lib/core/providers/llm_agent_providers.dart:245:9: Context: Previous declaration of 'taskManager'.
  final taskManager = ref.watch(llmTaskManagerProvider);
        ^^^^^^^^^^^
```

The `llmAgentProvider` family at line 242 declares `final taskManager` twice — once before the early-return guard (line 245) and once after (line 252). The second declaration (line 252) is the one consumed by `AgentFactory.create` at line 265, so the first (line 245) is dead. Dart treats this as a hard error, not a warning.

## Code analysis

- `lib/core/providers/llm_agent_providers.dart:245` — first `final taskManager = ref.watch(llmTaskManagerProvider);` (before guard).
- `lib/core/providers/llm_agent_providers.dart:252` — duplicate `final taskManager = ref.watch(llmTaskManagerProvider);` (after guard, consumed at line 265).
- `lib/core/providers/llm_agent_providers.dart:253` — `final usageMeter = ref.watch(llmUsageMeterProvider);` — correctly placed after the guard, consumed at line 271.
- `lib/core/providers/llm_agent_providers.dart:250` — `if (llmService.config.apiKey.isEmpty) return null;` — guard that makes the post-guard block the correct location for both `taskManager` and `usageMeter`.
- `test/core/providers/llm_agent_providers_test.dart:264-291` — `group('llmAgentProvider', ...)` with three tests that cannot compile.
- `lib/features/mentor/providers/mentor_providers.dart:84` — `agent: ref.watch(llmAgentProvider(studentId))` — consumer that cannot build.
- `lib/features/teaching/presentation/tutor_screen.dart:107` — `final agent = ref.read(llmAgentProvider(studentId))` — consumer that cannot build.

The intended fix: remove the pre-guard `taskManager` at line 245, keeping only the post-guard declaration at line 252 (which is already correctly used by `AgentFactory.create`). `usageMeter` at line 253 is already correctly placed post-guard.

## Solidification criteria

1. `dart analyze lib/core/providers/llm_agent_providers.dart` reports **0 errors, 0 warnings**.
2. `flutter test test/core/providers/llm_agent_providers_test.dart` passes (returns null when apiKey empty; returns `LlmAgent` with `toolRegistry.toolNames.length ≥ 6` when apiKey configured; different student IDs yield different agents).
3. `flutter test test/integration/` (agentic e2e fake-mode suite) compiles and passes offline with zero keys.
4. `flutter build apk` (or equivalent) succeeds with no `duplicate_definition` error.
