import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/services/conversation_intent_resolver.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';

/// Hand-written fake [LlmService] returning scripted structured responses —
/// the test-side stand-in for the model's tool call (#2792). No mockito.
class ScriptedLlmService extends LlmService {
  final List<Result<String>> _responses;
  int callCount = 0;
  String? capturedMessage;
  String? capturedSystemPrompt;
  String? capturedFeature;
  String? capturedModelId;

  ScriptedLlmService(
    this._responses, {
    super.config = const LlmConfiguration(
      provider: LlmProvider.openRouter,
      apiKey: 'test-key',
    ),
  });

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
    capturedMessage = message;
    capturedSystemPrompt = systemPrompt;
    capturedFeature = feature;
    capturedModelId = modelId;
    if (callCount >= _responses.length) {
      return Result.failure('No scripted response left');
    }
    return _responses[callCount++];
  }
}

void main() {
  LlmConversationIntentResolver resolverFor(ScriptedLlmService llm) =>
      LlmConversationIntentResolver(llmService: llm, modelId: 'test-model');

  Future<Result<ConversationIntentDecision>> classifyStudent(
    ScriptedLlmService llm,
    String message,
  ) =>
      resolverFor(llm).classifyStudentMessage(
        message: message,
        phase: ConversationPhase.teaching,
      );

  group('LlmConversationIntentResolver.classifyStudentMessage', () {
    test('model selects a known syllabus and ambiguous or invalid targets are ignored', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[],"syllabusIndex":1}'),
        Result.success('{"intents":[],"syllabusIndex":0,"ambiguous":true}'),
        Result.success('{"intents":[],"syllabusIndex":2}'),
        Result.success('{"intents":[],"syllabusIndex":-1}'),
      ]);
      final resolver = LlmConversationIntentResolver(llmService: llm, modelId: 'm', syllabusTitles: ['Math','Physics']);
      for (final expected in [1, null, null, -1]) {
        final response = await resolver.classifyStudentMessage(message: 'Pasemos a física', phase: ConversationPhase.teaching);
        expect(response.data!.syllabusIndex, expected);
        expect(llm.capturedMessage, contains('Physics'));
      }
    });

    test('syllabus context lists the titles and the active syllabus', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
        Result.success('{"intents":[]}'),
      ]);
      final resolver = LlmConversationIntentResolver(
        llmService: llm,
        modelId: 'm',
        syllabusTitles: ['Math', 'Physics'],
      );
      await resolver.classifyStudentMessage(
        message: 'hola',
        phase: ConversationPhase.teaching,
      );
      expect(llm.capturedMessage, contains('Math'));
      expect(llm.capturedMessage, contains('Physics'));
      expect(llm.capturedMessage, contains('Current active syllabus: none'));

      await resolver.classifyStudentMessage(
        message: 'hola otra vez',
        phase: ConversationPhase.teaching,
        currentSyllabusTitle: 'Physics',
      );
      expect(
        llm.capturedMessage,
        contains('Current active syllabus: "Physics"'),
      );
    });

    test('tool description explains when to emit a syllabus index', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
      ]);
      await classifyStudent(llm, 'switch to Math');
      expect(llm.capturedSystemPrompt, contains('syllabusIndex'));
      expect(llm.capturedSystemPrompt, contains('cambiar a Matemáticas'));
    });

    test('an index without the intents list is ignored', () async {
      final llm = ScriptedLlmService([
        Result.success('{"syllabusIndex":1}'),
      ]);
      final resolver = LlmConversationIntentResolver(
        llmService: llm,
        modelId: 'm',
        syllabusTitles: ['Math', 'Physics'],
      );
      final result = await resolver.classifyStudentMessage(
        message: 'switch to physics',
        phase: ConversationPhase.teaching,
      );
      expect(result.data!.syllabusIndex, isNull);
    });

    test('explicit intent yields the structured decision', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":["confusion"]}'),
      ]);
      final result = await classifyStudent(llm, "I don't understand this at all");
      expect(result.isSuccess, isTrue);
      expect(result.data!.has(ConversationIntent.confusion), isTrue);
      expect(result.data!.isNoMatch, isFalse);
      expect(llm.capturedFeature, equals('conversation_intent'));
      expect(llm.capturedMessage, contains("I don't understand this at all"));
      expect(llm.capturedSystemPrompt, contains('resolve_conversation_intent'));
    });

    test('negation: "I\'m not confused" carries no confusion intent', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
      ]);
      final result = await classifyStudent(llm, "I'm not confused");
      expect(result.isSuccess, isTrue);
      expect(result.data!.has(ConversationIntent.confusion), isFalse);
      expect(result.data!.isNoMatch, isTrue);
    });

    test('mention-only: talking about quizzes requests no exercise', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
      ]);
      final result = await classifyStudent(
        llm,
        'I have a question about quiz formats',
      );
      expect(result.data!.has(ConversationIntent.exerciseRequest), isFalse);
      expect(result.data!.isNoMatch, isTrue);
    });

    test('ambiguous outcome is explicit and never an intent', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[],"ambiguous":true}'),
      ]);
      final result = await classifyStudent(llm, 'hmm, maybe?');
      expect(result.isSuccess, isTrue);
      expect(result.data!.ambiguous, isTrue);
      expect(result.data!.intents, isEmpty);
      expect(result.data!.isNoMatch, isFalse);
    });

    test('multiple intents are kept; unknown names are dropped', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":["pace_slower","bogus_intent"]}'),
      ]);
      final result = await classifyStudent(llm, 'slow down a bit');
      expect(result.data!.has(ConversationIntent.paceSlower), isTrue);
      expect(result.data!.intents, hasLength(1));
    });

    test('poses_exercise is rejected when no tutor reply is in context',
        () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":["poses_exercise"]}'),
      ]);
      final result = await classifyStudent(llm, 'is this an exercise?');
      expect(result.data!.intents, isEmpty);
      expect(llm.capturedMessage,
          isNot(contains('Previous tutor reply')));
    });

    test('fenced JSON is still parsed', () async {
      final llm = ScriptedLlmService([
        Result.success('```json\n{"intents":["continue"]}\n```'),
      ]);
      final result = await classifyStudent(llm, 'got it, next');
      expect(result.isSuccess, isTrue);
      expect(
        result.data!.has(ConversationIntent.continueConversation),
        isTrue,
      );
    });

    test('invalid JSON is a failure, not a guessed decision', () async {
      final llm = ScriptedLlmService([
        Result.success('not json at all'),
      ]);
      final result = await classifyStudent(llm, 'hello');
      expect(result.isFailure, isTrue);
    });

    test('non-object JSON is a failure', () async {
      final llm = ScriptedLlmService([
        Result.success('["confusion"]'),
      ]);
      final result = await classifyStudent(llm, 'hello');
      expect(result.isFailure, isTrue);
    });

    test('a non-list "intents" field is a failure, not an empty decision',
        () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":"confusion"}'),
      ]);
      final result = await classifyStudent(llm, "I'm confused");
      expect(result.isFailure, isTrue);
    });

    test('LLM failure propagates', () async {
      final llm = ScriptedLlmService([
        Result.failure('provider down'),
      ]);
      final result = await classifyStudent(llm, 'hello');
      expect(result.isFailure, isTrue);
    });

    test('no API key fails fast without calling the LLM', () async {
      final llm = ScriptedLlmService(
        [Result.success('{"intents":["confusion"]}')],
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        ),
      );
      final result = await classifyStudent(llm, "I'm confused");
      expect(result.isFailure, isTrue);
      expect(llm.callCount, equals(0));
    });

    test('phase and pending exercise question are given to the model',
        () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
      ]);
      await resolverFor(llm).classifyStudentMessage(
        message: 'the answer is 4',
        phase: ConversationPhase.feedback,
        pendingExerciseQuestion: 'Solve: what is 2 + 2?',
        localeName: 'es',
      );
      expect(llm.capturedMessage, contains('feedback'));
      expect(llm.capturedMessage, contains('Solve: what is 2 + 2?'));
      expect(llm.capturedMessage, contains('es'));
    });

    test('the previous tutor reply is judged in the same call (#3471)',
        () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":["poses_exercise"]}'),
      ]);
      final result = await resolverFor(llm).classifyStudentMessage(
        message: 'the answer is 4',
        phase: ConversationPhase.teaching,
        previousTutorReply: 'Try this: solve 2x + 3 = 7',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.has(ConversationIntent.posesExercise), isTrue);
      expect(llm.capturedMessage, contains('Try this: solve 2x + 3 = 7'));
      // One call carries both judgements; the feature stays attributable.
      expect(llm.callCount, equals(1));
      expect(llm.capturedFeature, equals('conversation_intent'));
    });

    test('the configured model id is used for the decision call', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
      ]);
      await LlmConversationIntentResolver(
        llmService: llm,
        modelId: 'classification-model',
      ).classifyStudentMessage(
        message: 'hello',
        phase: ConversationPhase.teaching,
      );
      expect(llm.capturedModelId, equals('classification-model'));
    });
  });

  group('LlmConversationIntentResolver.classifyTutorReply', () {
    test('a posed exercise is detected', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":["poses_exercise"]}'),
      ]);
      final result = await resolverFor(llm).classifyTutorReply(
        reply: 'Try this: solve 2x + 3 = 7',
      );
      expect(result.isSuccess, isTrue);
      expect(
        result.data!.has(ConversationIntent.posesExercise),
        isTrue,
      );
      expect(llm.capturedFeature, equals('conversation_intent'));
    });

    test('a rhetorical practice mention is not a posed exercise', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":[]}'),
      ]);
      final result = await resolverFor(llm).classifyTutorReply(
        reply: 'Practice makes perfect, does that make sense?',
      );
      expect(result.data!.has(ConversationIntent.posesExercise), isFalse);
      expect(result.data!.isNoMatch, isTrue);
    });

    test('a student-only intent in the reply is rejected', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intents":["confusion"]}'),
      ]);
      final result = await resolverFor(llm).classifyTutorReply(
        reply: 'Fractions are parts of a whole.',
      );
      expect(result.data!.intents, isEmpty);
    });
  });

  group('ConversationIntentDecision', () {
    test('toString names the intents and the ambiguity flag', () {
      final decision = ConversationIntentDecision(
        {ConversationIntent.confusion},
        ambiguous: true,
      );
      expect(decision.toString(), contains('confusion'));
      expect(decision.toString(), contains('ambiguous: true'));
    });
  });
}
