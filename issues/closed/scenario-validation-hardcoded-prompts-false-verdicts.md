# Scenario validation tests use hardcoded simplified prompts, producing false FAIL verdicts

Status: claimed by e2e-builder at 2026-10-20T01:46:28Z
## Summary

`test/integration/agentic_e2e/scenario_validation_test.dart` validates vision
scenarios against **hardcoded, simplified prompt strings** rather than the real
prompt-building functions (`ConversationPromptSet.tutorMessage()` in
`lib/features/teaching/services/prompts/prompts.dart`). This produces false FAIL
and PARTIAL verdicts that contradict the actual production code.

Two specific false verdicts undermine the vision scenario audits for §3.1
(confusion detection) and §3.2 (provider config / device awareness):

1. **False FAIL on confusion-detection**: The test hardcodes
   `'You are a helpful tutor teaching fractions. Explain concepts clearly and answer questions.'`
   (line 87-89) and asserts it "does not contain 'confusion'" (line 98). But the
   real `prompts.dart:89-92` injects `_buildConfusionDirective` when
   `confusionCount >= 2`.

2. **False FAIL on provider-config injection**: The test hardcodes
   `'You are a helpful academic mentor.'` (line 1457) and asserts it "does not
   contain 'Ollama' or 'provider'" (lines 1458-1459). But the real
   `mentor_context_builder.dart:358-366` injects `_buildProviderStatusLine()`
   when `_llmConfig` is available.

## Code Evidence

### False verdict 1: confusion detection

**Test (hardcoded prompt):**

`test/integration/agentic_e2e/scenario_validation_test.dart:81-101`:

```dart
group('Dry-run scenario: confused student (fractions)', () {
  /// Simulates the teaching-mode system prompt as it currently exists
  /// (no confusion-detection directive, no modality options). This is
  /// read from prompts.dart behaviour — the system prompt only injects
  /// optional learning-style hints when LearningPreference is set and
  /// optional feedbackContext. There is no "if confused, escalate" clause.
  const String currentTeachingSystemPrompt =
      'You are a helpful tutor teaching fractions. '
      'Explain concepts clearly and answer questions.';

  test('Step 1: no confusion-detection directive in system prompt', () {
    expect(currentTeachingSystemPrompt.contains('confusion'), isFalse);
    expect(currentTeachingSystemPrompt.contains('escalat'), isFalse);
    expect(currentTeachingSystemPrompt.contains('different'), isFalse);
  });
```

**Real code (has confusion directive):**

`lib/features/teaching/services/prompts/prompts.dart:89-92`:

```dart
if (confusionCount >= 2) {
  final confusionDirective = _buildConfusionDirective(confusionCount);
  systemPrompt = '$systemPrompt\n\n$confusionDirective';
}
```

The real `tutorMessage()` method accepts a `confusionCount` parameter and
conditionally injects a confusion-detection directive. The test does not call
`tutorMessage()` at all — it uses a 10-word hardcoded string and declares the
result a property of "prompts.dart behaviour", which is incorrect.

### False verdict 2: provider config in mentor context

**Test (hardcoded prompt):**

`test/integration/agentic_e2e/scenario_validation_test.dart:1454-1460`:

```dart
test('Tool/context audit: provider config NOT in mentor context', () {
  // Mentor context builder does NOT inject provider configuration.
  const mentorPrompt = 'You are a helpful academic mentor.';
  expect(mentorPrompt.contains('Ollama'), isFalse);
  expect(mentorPrompt.contains('provider'), isFalse);
});
```

**Real code (provider config IS injected):**

`lib/features/mentor/services/mentor_context_builder.dart:358-366`:

```dart
// Vision Next-Term §3.1 (scenario_provider_config): inject the active LLM
// provider and backup/failover status so the mentor LLM can reason about
// provider status ("I see you're on OpenRouter — switch to Ollama?") rather
// than guessing.
if (_llmConfig != null) {
  buffer.writeln('$bullet${_buildProviderStatusLine()}');
}
```

The real `build()` method calls `_buildProviderStatusLine()` (which produces
strings like "Provider: OpenRouter (backup: Ollama)") when `_llmConfig` is
non-null. The test hardcodes `'You are a helpful academic mentor.'` and
declares the result — producing a false FAIL.

### False verdict 3: `check_file_size` tool

**Test:**

`test/integration/agentic_e2e/scenario_validation_test.dart:1446-1451`:

```dart
final neededTools = <String>['check_file_size'];
final audit = AgentRunCapture.auditTools(
  needed: neededTools,
  available: registeredToolNames,
);
expect(audit, contains('check_file_size -> MISSING'));
```

The `check_file_size` tool **never existed** in the vision or the real codebase.
The actual file-size ceiling gap was tracked by the now-closed issue
`ingestion-file-size-token-ceiling-missing.md`. The test fabricates a non-existent
tool name and asserts it is missing, producing a misleading FAIL verdict for
Scenario Step 5.

## Impact

These false verdicts make the scenario validation suite unreliable as a vision
alignment gate. Specifically:

- §3.1 (confusion detection) is audited as **FAIL** when the real code already
  implements it (`prompts.dart:89-92`).
- §3.2 (provider config / device awareness) is audited as **FAIL** on the
  provider-config sub-point when the real code already implements it
  (`mentor_context_builder.dart:358-366`).

The offline-stress scenario verdict trace at line 1469 concludes
`'Step 4: PARTIAL — device status injected but provider config not'`, which is
factually incorrect — the provider config IS injected.

## Root Cause

The test file does not import or call the real prompt-building functions.
Instead it re-declares simplified string constants and asserts on those. When
the production code was updated to inject these directives (via the closed
issues `e2e-teaching-missing-context-injection.md` and
`scenario-provider-config-not-injected.md`), the test's hardcoded strings were
not updated, creating a permanent divergence.

## Recommended Fix

Replace all hardcoded prompt strings in `scenario_validation_test.dart` with
calls to the real builder functions:

- Use `ConversationPromptSet` (from `prompts.dart`) to construct the actual
  teaching system prompt, passing a real `confusionCount >= 2` for the
  confused-student scenario.
- Use `MentorContextBuilder.build()` (from `mentor_context_builder.dart`) with
  a real `LLMConfig` to construct the actual mentor context.
- Remove the fabricated `check_file_size` assertion and audit for tools that
  actually exist in the vision (or link to the closed
  `ingestion-file-size-token-ceiling-missing.md` issue for the real gap).
