/// Prompt-regression harness for the agentic e2e suite.
///
/// Vision-next-term §2.1 (Prompt-regression harness):
/// > "Each prompt template has version + golden transcript; diffs on prompt
/// > change require explicit re-baselining with a reviewer note (optimise
/// > prompts deliberately, not by drift)."
///
/// This test renders each prompt template in [promptGoldens] with deterministic
/// inputs and asserts it matches a committed golden transcript file. When a
/// developer changes a prompt template, the golden no longer matches and the
/// test fails — forcing an explicit re-baselining with a reviewer note. A new
/// prompt builder gets an entry in [promptGoldens].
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
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/idle_executor.dart';
import 'package:studyking/core/services/llm_agent/llm_agent.dart';
import 'package:studyking/core/services/llm_agent/agent_memory.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/lessons/services/lesson_agent_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/services/question_variant_prompts.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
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
    show createMentorService, FakeLlmService, FakeProgressTracker;

/// Directory where golden transcript files are stored.
final Directory goldensDir =
    Directory('test/integration/agentic_e2e/goldens');

/// Every prompt template with a golden: file name (with the version) → renderer.
///
/// Reviewer notes:
/// - teaching_tutor_prompt v3: the chart syntax gained an axis line (#4302).
///   Since v2 the tutor receives the supported math, chart and table syntax.
/// - mentor_agent_system_prompt and mentor_chat_prompt: the untrusted-content
///   notice comes before the student context, which holds stored text.
final Map<String, Future<String> Function()> promptGoldens = {
  'teaching_tutor_prompt_v3': () async => renderTeachingTutorPrompt(),
  'teaching_lesson_plan_prompt_v1': () async => renderLessonPlanPrompt(),
  'teaching_summary_prompt_v1': () async => _transcript(_promptSet.summary(
        topicTitle: "Newton's Laws",
        exerciseCount: 8,
        correctCount: 6,
        confidenceRating: 0.75,
        adaptivePace: 1.2,
      )),
  'teaching_recap_prompt_v1': () async => _transcript(_promptSet.recap(
        topicTitle: "Newton's Laws",
        exerciseCount: 8,
        correctCount: 6,
        confidencePercent: 75,
        conversation: 'Student: Why does the cart stop?\nTutor: Friction.',
      )),
  'teaching_evaluate_exercise_prompt_v1': () async =>
      _transcript(_promptSet.evaluateExercise(
        question: 'A 2 kg cart accelerates at 3 m/s². What force acts on it?',
        studentAnswer: '6 N',
        subjectId: 'IB Physics',
        topicTitle: "Newton's Laws",
      )),
  'question_variant_prompt_v1': () async => renderVariantPrompt(),
  'lesson_agent_prompt_v1': captureLessonAgentPrompt,
  'agent_loop_system_prompt_v1': captureAgentLoopSystemPrompt,
  'mentor_agent_system_prompt_v1': captureMentorAgentPrompt,
  'mentor_chat_prompt_v1': captureMentorChatPrompt,
};

const _promptSet = ConversationPromptSet(localeName: 'en');

String _transcript(PromptEntry entry) =>
    '--- systemPrompt ---\n${entry.systemPrompt}\n'
    '--- userPrompt ---\n${entry.userPrompt}';

/// Renders the teaching system + user prompt for a fixed set of test
/// parameters and returns the full text.
///
/// The inputs are deliberately fixed so the rendered prompt is deterministic.
/// Any change to `ConversationPromptSet` rendering will cause the golden
/// comparison to fail.
String renderTeachingTutorPrompt() {
  final entry = _promptSet.tutorMessage(
    subjectId: 'IB Physics',
    topicTitle: "Newton's Laws",
    adaptivePace: 1.0,
    phase: ConversationPhase.teaching,
  );
  return _transcript(entry);
}

/// Renders the lesson-plan prompt for a fixed set of test parameters.
String renderLessonPlanPrompt() {
  final entry = _promptSet.lessonPlan(
    subjectId: 'IB Physics',
    topicTitle: "Newton's Laws",
    durationMinutes: 45,
  );
  return _transcript(entry);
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
  final List<String> messages = [];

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
    messages.add(message);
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

/// Renders the variant prompt for a question that fills every optional line.
String renderVariantPrompt() => buildVariantGenerationPrompt(
      count: 3,
      source: Question(
        id: 'q-force',
        text: 'A 2 kg cart accelerates at 3 m/s². What force acts on it?',
        type: QuestionType.singleChoice,
        subjectId: 'physics',
        topicId: 'newton',
        difficulty: 2,
        options: const ['5 N', '6 N', '1.5 N'],
        tags: const ['forces', 'newton-2'],
        explanation: 'F = ma',
        markscheme: Markscheme(
          questionId: 'q-force',
          correctAnswer: '6 N',
          acceptableAnswers: const ['6 newtons'],
          steps: [
            MarkSchemeStep(
              stepNumber: '1',
              requiredAnswer: 'F = ma',
              points: 1,
              description: 'names the law',
            ),
          ],
        ),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );

/// The prompts [LessonAgentService.generateLesson] sends. The fake answer has
/// no lesson blocks, so the call ends before anything is stored.
Future<String> captureLessonAgentPrompt() async {
  final llm = _RecordingLlmService();
  await LessonAgentService(
    llmService: llm,
    modelId: 'golden-model',
    lessonRepository: LessonRepository(),
    database: DatabaseService(
      topicRepository: TopicRepository(),
      questionRepository: QuestionRepository(),
      attemptRepository: AttemptRepository(),
      lessonRepository: LessonRepository(),
      sessionRepository: SessionRepository(),
      subjectRepository: SubjectRepository(),
      conversationRepository: ConversationRepository(),
      tutorSessionRepository: TutorSessionRepository(),
    ),
  ).generateLesson(
    subjectId: 'physics',
    topicId: 'newton',
    topicTitle: "Newton's Laws",
    localeName: 'en',
  );
  return '--- systemPrompt ---\n${llm.systemPrompts.single}\n'
      '--- userPrompt ---\n${llm.messages.single}';
}

/// [LlmAgent] that keeps the system prompt instead of running the loop.
class _RecordingAgent extends LlmAgent {
  _RecordingAgent()
      : super(
          loop: AgentLoop(
            llmService: _NoopLlmService(),
            modelId: 'golden-model',
            toolRegistry: ToolRegistry(),
          ),
          toolRegistry: ToolRegistry(),
          memoryStore: AgentMemoryStore(),
          idleExecutor: IdleExecutor(),
          studentId: 'test-student',
        );

  final List<String> systemPrompts = [];

  @override
  Future<void> initMemory() async {}

  @override
  Stream<String> chatStream({
    required String message,
    required String systemPrompt,
    String feature = 'agent',
    List<Map<String, String>>? history,
    Future<void> Function(AgentToolCall call)? onToolCall,
    String? sessionId,
    String? imageDataUrl,
  }) async* {
    systemPrompts.add(systemPrompt);
    yield 'ok';
  }
}

/// The system prompt the mentor hands to its agent for a new student: persona,
/// context, onboarding note and the two agent rules.
Future<String> captureMentorAgentPrompt() async {
  final agent = _RecordingAgent();
  await createMentorService(agent: agent).chat('Hello').drain<void>();
  return agent.systemPrompts.single;
}

/// The prompts the mentor sends without an agent.
Future<String> captureMentorChatPrompt() async {
  final llm = FakeLlmService(apiKey: 'golden');
  await createMentorService(llmService: llm).chat('Hello').drain<void>();
  return '--- systemPrompt ---\n${llm.capturedSystemPrompt}\n'
      '--- userPrompt ---\n${llm.capturedMessage}';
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
  final diff = promptDrift(expected, actual);
  if (diff != null) {
    fail(
      'Prompt drift detected in golden: $goldenPath\n'
      'Expected and actual prompts differ:\n$diff\n\n'
      'To rebaseline: bump the version number in the golden file name, '
      'regenerate the golden with UPDATE_GOLDENS=1, and add a reviewer note '
      'explaining the change.',
    );
  }
}

/// Line-by-line difference of two prompts, null when they are the same.
String? promptDrift(String expected, String actual) {
  if (expected == actual) return null;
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
    for (final MapEntry(key: name, value: render) in promptGoldens.entries) {
      test('$name matches its golden and renders the same twice', () async {
        final rendered = await render();
        await assertMatchesGolden(rendered, '${goldensDir.path}/$name.txt');
        expect(await render(), rendered);
        // One changed character is drift, so the comparison above can fail.
        expect(promptDrift(rendered, '${rendered}x'), isNotNull);
      });
    }

    test('every golden file belongs to a prompt template', () {
      final files = goldensDir
          .listSync()
          .map((file) => file.uri.pathSegments.last)
          .toSet();
      expect(files, {for (final name in promptGoldens.keys) '$name.txt'});
    });

    group('teaching system prompt (tutorMessage)', () {
      test('version is tracked on ConversationPromptSet', () {
        const set = ConversationPromptSet(localeName: 'en');
        expect(set.version, 3);
      });
    });

    group('lesson plan prompt', () {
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
