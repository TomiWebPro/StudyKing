import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/services/conversation_intent_resolver.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

import '../../../helpers/fakes.dart';

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

  String streamResponse = 'ok';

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
    yield streamResponse;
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

  group('ConversationManager structured syllabus switching (#1665)', () {
    const syllabi = [
      SyllabusGoal(subjectId: 'subj-math', subjectTitle: 'Matemáticas'),
      SyllabusGoal(subjectId: 'subj-science', subjectTitle: 'Ciencias'),
    ];

    ConversationManager buildManager({
      required FakeConversationIntentResolver intentResolver,
      String localeName = 'es',
      List<SyllabusGoal> availableSyllabi = syllabi,
      _FakeLlmService? llm,
    }) =>
        ConversationManager(
          llmService: llm ?? _FakeLlmService(),
          modelId: 'm',
          sessionId: 's',
          studentId: 'u',
          topicTitle: 'T',
          subjectId: 'subj',
          topicId: 't',
          exerciseEvaluator: _FakeExerciseEvaluator(),
          localeName: localeName,
          availableSyllabi: availableSyllabi,
          intentResolver: intentResolver,
        );

    test('switches on a Spanish request decided by the model', () async {
      final resolver = FakeConversationIntentResolver()
        ..scriptStudent(
          const ConversationIntentDecision({}, syllabusIndex: 0),
        );
      final manager = buildManager(intentResolver: resolver);
      await manager.initialize();

      final responses =
          await manager.sendMessage('cambiar a Matemáticas').toList();

      expect(resolver.studentMessages, ['cambiar a Matemáticas']);
      expect(resolver.lastLocaleName, 'es');
      expect(manager.currentSyllabusTitle, 'Matemáticas');
      expect(manager.currentSyllabusId, 'subj-math');
      expect(responses.join(), contains('Matemáticas'));
      expect(responses.join(), isNot(contains('Switched active syllabus')));
    });

    test('passes the newly active syllabus back as context', () async {
      final resolver = FakeConversationIntentResolver()
        ..scriptStudent(
          const ConversationIntentDecision({}, syllabusIndex: 1),
        )
        ..scriptStudent(ConversationIntentDecision.none);
      final manager = buildManager(intentResolver: resolver);
      await manager.initialize();

      await manager.sendMessage('cambiar a Ciencias').toList();
      await manager.sendMessage('sigo').toList();

      expect(resolver.lastCurrentSyllabusTitle, 'Ciencias');
    });

    test('clears the active syllabus when the decision is -1', () async {
      final resolver = FakeConversationIntentResolver()
        ..scriptStudent(
          const ConversationIntentDecision({}, syllabusIndex: 0),
        )
        ..scriptStudent(
          const ConversationIntentDecision({}, syllabusIndex: -1),
        );
      final manager = buildManager(intentResolver: resolver);
      await manager.initialize();

      await manager.sendMessage('cambiar a Matemáticas').toList();
      expect(manager.currentSyllabusTitle, 'Matemáticas');

      final responses = await manager.sendMessage('todos los syllabi').toList();
      expect(manager.currentSyllabusTitle, isNull);
      expect(manager.currentSyllabusId, isNull);
      expect(responses.join(), contains('syllabi'));
    });

    test('ignores an out-of-range index and tutors the message', () async {
      final llm = _FakeLlmService()..streamResponse = 'Tutor reply';
      final resolver = FakeConversationIntentResolver()
        ..scriptStudent(
          const ConversationIntentDecision({}, syllabusIndex: 7),
        );
      final manager = buildManager(intentResolver: resolver, llm: llm);
      await manager.initialize();

      final responses = await manager.sendMessage('cambiar a Física').toList();

      expect(manager.currentSyllabusTitle, isNull);
      expect(responses.join(), contains('Tutor reply'));
    });

    test('ignores an ambiguous decision even with an index', () async {
      final resolver = FakeConversationIntentResolver()
        ..scriptStudent(
          const ConversationIntentDecision(
            {},
            ambiguous: true,
            syllabusIndex: 0,
          ),
        );
      final manager = buildManager(intentResolver: resolver);
      await manager.initialize();

      await manager.sendMessage('no sé, ¿cambio?').toList();

      expect(manager.currentSyllabusTitle, isNull);
    });

    test('does not switch when the resolver fails, and still tutors', () async {
      final llm = _FakeLlmService()..streamResponse = 'Tutor reply';
      final resolver = FakeConversationIntentResolver()
        ..throwOnStudentMessage = true;
      final manager = buildManager(intentResolver: resolver, llm: llm);
      await manager.initialize();

      final responses = await manager.sendMessage('cambiar a Matemáticas').toList();

      expect(manager.currentSyllabusTitle, isNull);
      expect(responses.join(), contains('Tutor reply'));
    });

    test('never switches on a mention or a negation without a decision',
        () async {
      final llm = _FakeLlmService()..streamResponse = 'Tutor reply';
      final manager = buildManager(
        intentResolver: FakeConversationIntentResolver(),
        localeName: 'en',
        availableSyllabi: const [
          SyllabusGoal(subjectId: 'subj-math', subjectTitle: 'Math'),
          SyllabusGoal(subjectId: 'subj-science', subjectTitle: 'Science'),
        ],
        llm: llm,
      );
      await manager.initialize();

      for (final message in [
        'I have a question about Math',
        "don't switch to Math",
      ]) {
        final responses = await manager.sendMessage(message).toList();
        expect(manager.currentSyllabusTitle, isNull);
        expect(responses.join(), contains('Tutor reply'));
      }
    });
  });
}
