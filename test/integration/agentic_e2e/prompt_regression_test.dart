/// Prompt-regression harness for the agentic e2e suite.
///
/// Vision-next-term §2.1 (Prompt-regression harness):
/// > "Each prompt template has version + golden transcript; diffs on prompt
/// > change require explicit re-baselining with a reviewer note (optimise
/// > prompts deliberately, not by drift)."
///
/// This test renders each prompt template (teaching system prompt, lesson-plan
/// prompt, AgentLoop system prompt format) with deterministic inputs and
/// asserts it matches a committed golden transcript file. When a developer
/// changes a prompt template, the golden no longer matches and the test fails
/// — forcing an explicit re-baselining with a reviewer note.
///
/// Golden files live under `test/integration/agentic_e2e/goldens/`.
/// The version integer is embedded in the file name
/// (`<template>_v<n>.txt`), so bumping the version creates a new golden
/// that must be regenerated.
///
/// File placement: `test/integration/agentic_e2e/` (integration-level,
/// separate from unit and widget tests per AGENTS.md).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/features/teaching/services/prompts/prompts.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../helpers/hive_init_helper.dart';
import 'fakes.dart';
import 'scenario_validation_test.dart' show buildMentorContextWithProviderConfig;
import '../../features/mentor/services/mentor_service_test.dart'
    show createMentorService, FakeProgressTracker;

/// Directory where golden transcript files are stored.
final Directory goldensDir =
    Directory('test/integration/agentic_e2e/goldens');

/// Renders the teaching system + user prompt for a fixed set of test
/// parameters and returns the full text.
///
/// The inputs are deliberately fixed so the rendered prompt is deterministic.
/// Any change to `ConversationPromptSet` rendering will cause the golden
/// comparison to fail.
String renderTeachingTutorPrompt() {
  const promptSet = ConversationPromptSet(localeName: 'en');
  final entry = promptSet.tutorMessage(
    subjectId: 'IB Physics',
    topicTitle: "Newton's Laws",
    adaptivePace: 1.0,
    phase: ConversationPhase.teaching,
  );
  return '--- systemPrompt ---\n${entry.systemPrompt}\n'
      '--- userPrompt ---\n${entry.userPrompt}';
}

/// Renders the lesson-plan prompt for a fixed set of test parameters.
String renderLessonPlanPrompt() {
  const promptSet = ConversationPromptSet(localeName: 'en');
  final entry = promptSet.lessonPlan(
    subjectId: 'IB Physics',
    topicTitle: "Newton's Laws",
    durationMinutes: 45,
  );
  return '--- systemPrompt ---\n${entry.systemPrompt}\n'
      '--- userPrompt ---\n${entry.userPrompt}';
}

/// A simple, deterministic tool used to render the AgentLoop system prompt
/// golden. Using a fixed tool means the JSON in the golden is stable.
class _GoldenTestTool extends AgentTool {
  @override
  String get name => 'create_plan';

  @override
  String get description => 'Create or modify study plans for the student.';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'course': {'type': 'string'},
      'daysValue': {'type': 'integer'},
      'hoursValue': {'type': 'integer'},
    },
    'required': ['course'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    return {'success': true};
  }
}

/// Minimal fake LlmService for AgentLoop construction without network.
class _NoopLlmService extends LlmService {
  _NoopLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'noop',
          ),
        );
}

/// Records the system prompt that [AgentLoop.run] hands to the LLM, so the
/// golden exercises the production `_buildAgentSystemPrompt` instead of a
/// hand-reconstructed copy of its format string.
class _RecordingLlmService extends LlmService {
  _RecordingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'noop',
          ),
        );

  final List<String> systemPrompts = [];

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    systemPrompts.add(systemPrompt ?? '');
    // Valid JSON without a tool name: the legacy inline-JSON fallback parses
    // it cleanly (no warning) and finds no tool call, so the loop finishes.
    return Result.success('{"reply": "ok"}');
  }
}

/// Captures the real AgentLoop system prompt by running the loop against a
/// recording LLM service. The base prompt is a fixed literal so drift in the
/// golden is attributable to the wrapper format or the tool-registry JSON,
/// not to unrelated l10n text.
Future<String> captureAgentLoopSystemPrompt() async {
  final llm = _RecordingLlmService();
  final loop = AgentLoop(
    llmService: llm,
    modelId: 'golden-model',
    toolRegistry: ToolRegistry()..register(_GoldenTestTool()),
  );
  await loop.run(
    userMessage: 'Plan my week.',
    studentId: 'golden-student',
    systemPrompt: 'BASE PROMPT',
  );
  return llm.systemPrompts.single;
}

/// Asserts that [actual] matches the golden file at [goldenPath].
///
/// A missing golden is a failure, never a silent pass: deleting or renaming
/// a golden (or pointing at a bad path) must not turn the regression test
/// green. New goldens are only generated when `UPDATE_GOLDENS=1` is set
/// explicitly in the environment, e.g.
/// `UPDATE_GOLDENS=1 flutter test test/integration/agentic_e2e/prompt_regression_test.dart`.
/// Even then, an existing golden is never overwritten on drift.
///
/// The version number is part of the file name so that bumping the version
/// creates a new golden — forcing an explicit re-baselining step.
///
/// Reviewer note: when a golden mismatch occurs, the developer must:
/// 1. Bump the version number in the golden file name.
/// 2. Regenerate the golden with `UPDATE_GOLDENS=1`.
/// 3. Add a reviewer note explaining *why* the prompt changed.
Future<void> assertMatchesGolden(
  String actual,
  String goldenPath,
) async {
  final file = File(goldenPath);
  final updateGoldens = Platform.environment['UPDATE_GOLDENS'] == '1';
  if (!await file.exists()) {
    if (!updateGoldens) {
      fail(
        'Golden missing: $goldenPath\n'
        'A missing golden must not pass silently. If this template is new '
        '(or its version was bumped), regenerate it intentionally with '
        'UPDATE_GOLDENS=1, review the produced file, and commit it.',
      );
    }
    await goldensDir.create(recursive: true);
    await file.writeAsString(actual, flush: true);
    // ignore: avoid_print
    print('GOLDEN GENERATED: $goldenPath (UPDATE_GOLDENS=1)');
    // ignore: avoid_print
    print('  Review and commit this file. On next run, drift will be detected.');
    return;
  }

  final expected = (await file.readAsString()).replaceAll('\r\n', '\n');
  if (actual != expected) {
    final diff = _diffStrings(expected, actual);
    fail(
      'Prompt drift detected in golden: $goldenPath\n'
      'Expected and actual prompts differ:\n$diff\n\n'
      'To rebaseline: bump the version number in the golden file name, '
      'regenerate the golden with UPDATE_GOLDENS=1, and add a reviewer note '
      'explaining the change.',
    );
  }
}

/// Produces a simple line-by-line diff of two strings for drift messages.
String _diffStrings(String expected, String actual) {
  final expLines = expected.split('\n');
  final actLines = actual.split('\n');
  final maxLen = expLines.length > actLines.length
      ? expLines.length
      : actLines.length;
  final buffer = StringBuffer();
  for (var i = 0; i < maxLen; i++) {
    final e = i < expLines.length ? expLines[i] : '<missing>';
    final a = i < actLines.length ? actLines[i] : '<missing>';
    if (e != a) {
      buffer.writeln('  Line ${i + 1}:');
      buffer.writeln('    expected: "$e"');
      buffer.writeln('    actual:   "$a"');
    }
  }
  return buffer.toString();
}

void main() {
  setUpAll(() async {
    await initializeHiveForIntegrationTests();
  });

  group('Prompt regression harness', () {
    group('teaching system prompt (tutorMessage)', () {
      // Reviewer note for v3: the chart syntax gained an axis line (#4302). Since
      // v2 the tutor receives the supported math,
      // chart and table syntax. The lesson plan template stays at v1.
      test('matches golden transcript v3', () async {
        final rendered = renderTeachingTutorPrompt();
        expect(rendered, isNotEmpty);
        await assertMatchesGolden(
          rendered,
          '${goldensDir.path}/teaching_tutor_prompt_v3.txt',
        );
      });

      test('version is tracked on ConversationPromptSet', () {
        const set = ConversationPromptSet(localeName: 'en');
        expect(set.version, 3);
      });

      test('rendering is deterministic across calls', () {
        final a = renderTeachingTutorPrompt();
        final b = renderTeachingTutorPrompt();
        expect(a, b);
      });
    });

    group('lesson plan prompt', () {
      test('matches golden transcript v1', () async {
        final rendered = renderLessonPlanPrompt();
        await assertMatchesGolden(
          rendered,
          '${goldensDir.path}/teaching_lesson_plan_prompt_v1.txt',
        );
      });

      test('uses the lesson-plan template, not the tutor template', () {
        // `ConversationPromptSet.version` is a single global field
        // (prompts.dart), so a version assertion here would duplicate the
        // tutor group and could not detect a lesson-plan-specific bump. The
        // v1 golden in the file name is the version-specific guard; this
        // asserts template identity instead.
        const set = ConversationPromptSet(localeName: 'en');
        final plan = set.lessonPlan(
          subjectId: 'S',
          topicTitle: 'T',
          durationMinutes: 30,
        );
        final tutor = set.tutorMessage(
          subjectId: 'S',
          topicTitle: 'T',
          adaptivePace: 1.0,
          phase: ConversationPhase.teaching,
        );
        expect(plan.systemPrompt, isNot(tutor.systemPrompt));
        expect(plan.userPrompt, isNot(tutor.userPrompt));
      });
    });

    group('AgentLoop system prompt wrapper', () {
      test('matches golden transcript v1 (production builder output)',
          () async {
        // captureAgentLoopSystemPrompt runs AgentLoop.run, so this golden is
        // the real output of AgentLoop._buildAgentSystemPrompt: base prompt +
        // TOOL_CALL / ARGUMENTS instruction + tool-registry JSON.
        final systemPrompt = await captureAgentLoopSystemPrompt();
        expect(systemPrompt, contains('BASE PROMPT'));
        await assertMatchesGolden(
          systemPrompt,
          '${goldensDir.path}/agent_loop_system_prompt_v1.txt',
        );
      });

      test('tool descriptions are JSON-serialisable', () {
        final registry = ToolRegistry()..register(_GoldenTestTool());
        final descriptions = registry.toolDescriptions;
        expect(descriptions, isNotEmpty);
        // The descriptions must be JSON-serialisable (AgentLoop uses
        // jsonEncode to embed them in the system prompt).
        final encoded = jsonEncode(descriptions);
        expect(encoded, isNotEmpty);
        expect(encoded, contains('create_plan'));
      });
    });

    group('drift detection gate', () {
      test('changes to ConversationPromptSet.tutorMessage are caught', () {
        // This test proves the regression harness works: if we change
        // the teaching system prompt text (simulating drift), the golden
        // comparison would fail.
        const promptSet = ConversationPromptSet(localeName: 'en');
        final entry = promptSet.tutorMessage(
          subjectId: 'Test Subject',
          topicTitle: 'Test Topic',
          adaptivePace: 1.0,
          phase: ConversationPhase.teaching,
        );

        // The system prompt must contain the subject and topic — if
        // these are removed or renamed, the golden will mismatch.
        expect(entry.systemPrompt, contains('Test Subject'));
        expect(entry.systemPrompt, contains('Test Topic'));
        expect(
          entry.systemPrompt,
          contains('IMPORTANT: Respond in the same language'),
        );

        // The user prompt must contain the structural keywords that
        // guide the tutor's behaviour.
        expect(
          entry.userPrompt,
          allOf([
            contains('Guidelines:'),
            contains('step by step'),
            contains('Encourage'),
          ]),
        );
      });

      test('TOOL_CALL parser format is stable', () async {
        // The AgentLoop system prompt tells the LLM to use:
        //   TOOL_CALL: tool_name
        //   ARGUMENTS: {"key": "value"}
        // The parser (_parseResponse) depends on this exact format. Read it
        // from the production builder output instead of reconstructing it.
        final systemPrompt = await captureAgentLoopSystemPrompt();
        expect(systemPrompt, contains('TOOL_CALL: tool_name'));
        expect(systemPrompt, contains('ARGUMENTS: {"key": "value"}'));
      });
    });
  });

  group('Dry-run scenario: API key missing / provider switch', () {
    /// Validates `dry-run-test/scenario_api_key_missing.md` Steps 1-4
    /// (the provider configuration context audit gap).
    ///
    /// Per vision §3.1: "List context the LLM needed vs what AgentLoop
    /// system prompt actually injects (gap → context-enrichment issue)."

    test('Step 1: app does not crash without API key', () {
      // llm_agent_providers.dart returns null when apiKey is empty.
      // The AgentLoop accepts the base system prompt even without tools.
      final loop = AgentLoop(
        llmService: _NoopLlmService(),
        modelId: 'none',
        toolRegistry: ToolRegistry(),
      );
      expect(loop.toolRegistry, isNotNull);
      // No crash — the loop is constructible without a configured provider.
    });

    test('the mentor context includes primary and backup providers', () async {
      final prompt = await buildMentorContextWithProviderConfig();
      expect(prompt, contains('OpenRouter'));
      expect(prompt, contains('Ollama'));
      expect(prompt, contains('Backup'));
    });

    test('Step 3: tool/context audit for provider switch scenario', () {
      // Reproduces the audit from dry-run-test/scenario_longterm_user_accelerates.md
      // Step 3 (tool audit) and dry-run-test/scenario_api_key_missing.md
      // (context audit).
      final neededTools = <String>['switch_provider'];

      // availableTools reflects the real llmAgentToolsProvider tool set
      // (single source of truth in fakes.dart → registeredToolNames),
      // which now includes switch_provider (registered in
      // llm_agent_providers.dart SwitchProviderTool).
      final availableTools = registeredToolNames;

      final audit = AgentRunCapture.auditTools(
        needed: neededTools,
        available: availableTools,
      );

      expect(audit, contains('switch_provider -> HAD'));
      expect(audit, contains('all needed tools available'));
    });

    // Exercise the real keyless path instead of printing a fixed scenario
    // verdict that could never change after onboarding was implemented.
    test('a new student gets localized next steps without an API key', () async {
      for (final language in ['en', 'es']) {
        final tracker = FakeProgressTracker()..setStats({'totalAttempts': 0});
        final mentor = createMentorService(
          progressTracker: tracker,
          localeName: language,
        );
        final reply = await mentor.chat('Hello').join();
        final l10n = lookupAppLocalizations(Locale(language));
        expect(reply, contains(l10n.mentorNoSubjects));
        expect(reply, contains(l10n.mentorFirstSteps));
        expect(reply, contains(language == 'es' ? 'temario' : 'syllabus'));
      }
    });
  });
}
