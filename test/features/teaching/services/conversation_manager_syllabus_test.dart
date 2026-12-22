import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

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
  }) async =>
      Result.success('ok');

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield 'ok';
  }
}

class _CapturingLlmService extends LlmService {
  String? lastSystemPrompt;
  String? lastMessage;

  _CapturingLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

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
  }) async =>
      Result.success('ok');

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    lastSystemPrompt = systemPrompt;
    lastMessage = message;
    yield 'ok';
  }
}

class _FakeExerciseEvaluator extends ExerciseEvaluator {
  _FakeExerciseEvaluator()
      : super(llmService: _FakeLlmService(), modelId: 'm', localeName: 'en');
}

void main() {
  group('ConversationManager syllabus switching', () {
    late ConversationManager manager;

    setUp(() {
      manager = ConversationManager(
        llmService: _FakeLlmService(),
        modelId: 'm',
        sessionId: 's',
        studentId: 'u',
        topicTitle: 'T',
        subjectId: 'subj',
        topicId: 't',
        exerciseEvaluator: _FakeExerciseEvaluator(),
        localeName: 'en',
        availableSyllabi: [
          SyllabusGoal(subjectId: 'subj-math', subjectTitle: 'Math'),
          SyllabusGoal(subjectId: 'subj-science', subjectTitle: 'Science'),
        ],
      );
    });

    test('starts with no active syllabus', () {
      expect(manager.currentSyllabusId, isNull);
      expect(manager.currentSyllabusTitle, isNull);
    });

    test('switches active syllabus via /syllabus command', () async {
      await manager.initialize();
      final responses = <String>[];
      await for (final chunk in manager.sendMessage('/syllabus Math')) {
        responses.add(chunk);
      }
      final joined = responses.join();
      expect(joined, contains('Math'));
      expect(manager.currentSyllabusTitle, 'Math');
      expect(manager.currentSyllabusId, 'subj-math');
    });

    test('clears active syllabus via /syllabus all', () async {
      await manager.initialize();
      await for (final _ in manager.sendMessage('/syllabus Math')) {}
      expect(manager.currentSyllabusId, 'subj-math');

      final responses = <String>[];
      await for (final chunk in manager.sendMessage('/syllabus all')) {
        responses.add(chunk);
      }
      expect(responses.join(), contains('all syllabi')); // case-insensitive compare via l10n
      expect(manager.currentSyllabusId, isNull);
    });

    test('does not treat a normal message as a switch', () async {
      await manager.initialize();
      final responses = <String>[];
      await for (final chunk in manager.sendMessage('Can you explain integrals?')) {
        responses.add(chunk);
      }
      expect(responses.join(), isNot(contains('Switched active syllabus')));
      expect(manager.currentSyllabusId, isNull);
    });

    test('effective attribution scope follows the switched syllabus', () async {
      // No switch yet: attempts stay on the lesson's original identity.
      expect(manager.effectiveSubjectId, 'subj');
      expect(manager.effectiveTopicId, 't');

      await manager.initialize();
      await for (final _ in manager.sendMessage('/syllabus Math')) {}

      // After a switch both mastery attribution ids are the switched
      // syllabus: the original topic's mastery row must not absorb answers
      // about a different syllabus (#1651).
      expect(manager.effectiveSubjectId, 'subj-math');
      expect(manager.effectiveTopicId, 'subj-math');

      // A switch that clears the focus restores the lesson's identity.
      await for (final _ in manager.sendMessage('/syllabus all')) {}
      expect(manager.effectiveSubjectId, 'subj');
      expect(manager.effectiveTopicId, 't');
    });

    test('after syllabus switch, live tutor prompt reflects the active syllabus', () async {
      // Vision: agent_must_read.md §100 — "Student can dynamically switch
      // syllabi." The switch ack must be followed by tutoring context that
      // actually pivots to the switched syllabus (not the original subject).
      final capturingLlm = _CapturingLlmService();
      final switchingManager = ConversationManager(
        llmService: capturingLlm,
        modelId: 'm',
        sessionId: 's',
        studentId: 'u',
        topicTitle: 'Atomic structure',
        subjectId: 'chemistry',
        topicId: 't',
        exerciseEvaluator: _FakeExerciseEvaluator(),
        localeName: 'en',
        availableSyllabi: [
          SyllabusGoal(subjectId: 'subj-chem', subjectTitle: 'Chemistry'),
          SyllabusGoal(subjectId: 'subj-phys', subjectTitle: 'Physics'),
        ],
      );
      await switchingManager.initialize();

      await for (final _ in switchingManager.sendMessage('/syllabus Physics')) {}
      expect(switchingManager.currentSyllabusTitle, 'Physics');

      await for (final _ in switchingManager.sendMessage('Explain motion to me')) {}

      expect(capturingLlm.lastSystemPrompt, isNotNull);
      expect(
        capturingLlm.lastSystemPrompt,
        contains('Physics'),
        reason:
            'live prompt must reflect the dynamically switched syllabus, not the original chemistry subject',
      );
      expect(capturingLlm.lastSystemPrompt, isNot(contains('chemistry')));
    });
  });
}
