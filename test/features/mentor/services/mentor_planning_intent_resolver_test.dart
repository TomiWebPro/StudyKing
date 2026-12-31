import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/mentor/services/mentor_planning_intent_resolver.dart';

/// Hand-written fake [LlmService] returning scripted structured responses —
/// the test-side stand-in for the model's tool call (#1468).
class ScriptedLlmService extends LlmService {
  final List<Result<String>> _responses;
  int callCount = 0;
  String? capturedMessage;
  String? capturedSystemPrompt;
  String? capturedFeature;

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
    if (callCount >= _responses.length) {
      return Result.failure('No scripted response left');
    }
    return _responses[callCount++];
  }
}

void main() {
  final candidates = [
    MentorLessonCandidate(
      sessionId: 'session-1',
      topicTitle: 'Algebra',
      startTime: DateTime(2026, 12, 17, 10),
    ),
    MentorLessonCandidate(
      sessionId: 'session-2',
      topicTitle: 'Calculus',
      topicId: 'topic-calculus',
      startTime: DateTime(2026, 12, 18, 10),
    ),
  ];

  final topicCandidates = [
    MentorTopicCandidate(
      topicId: 'topic-calculus',
      subjectId: 'subject-math',
      title: 'Calculus',
    ),
    MentorTopicCandidate(
      topicId: 'topic-physics',
      subjectId: 'subject-science',
      title: 'Physics',
    ),
    // Two topics sharing one title: the model cannot tell them apart, so a
    // request naming "Algebra" must come back ambiguous, never one of them.
    MentorTopicCandidate(
      topicId: 'topic-algebra-a',
      subjectId: 'subject-math',
      title: 'Algebra',
    ),
    MentorTopicCandidate(
      topicId: 'topic-algebra-b',
      subjectId: 'subject-math',
      title: 'Algebra',
    ),
  ];

  LlmMentorPlanningIntentResolver resolverFor(ScriptedLlmService llm) =>
      LlmMentorPlanningIntentResolver(llmService: llm, modelId: 'test-model');

  group('LlmMentorPlanningIntentResolver', () {
    test('carries a future start time and drops past or bare dates (#663)',
        () async {
      Future<DateTime?> timeFor(String startTime) async {
        final llm = ScriptedLlmService([
          Result.success('{"intent":"schedule","topicId":"topic-calculus",'
              '"startTime":"$startTime"}'),
        ]);
        final resolver = LlmMentorPlanningIntentResolver(
          llmService: llm,
          modelId: 'test-model',
          now: () => DateTime(2026, 12, 16, 9),
        );
        final result = await resolver.resolve(
          message: 'calculus tomorrow at 5pm',
          candidates: candidates,
          topicCandidates: topicCandidates,
        );
        expect(llm.capturedMessage, contains('2026-12-16T09:00'));
        return result.data!.requestedTime;
      }

      expect(await timeFor('2026-12-17T17:00'), DateTime(2026, 12, 17, 17));
      expect(await timeFor('2026-12-15T17:00'), isNull);
      expect(await timeFor('2026-12-17'), isNull);
    });

    test('explicit schedule JSON yields schedule decision with args', () async {
      final llm = ScriptedLlmService([
        Result.success(
          '{"intent":"schedule","topicId":"topic-calculus","durationMinutes":45}',
        ),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Schedule a calculus lesson for 45 minutes',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.intent, MentorPlanningIntent.schedule);
      expect(result.data!.topic!.topicId, equals('topic-calculus'));
      expect(result.data!.topic!.subjectId, equals('subject-math'));
      expect(result.data!.durationMinutes, equals(45));
    });

    test('schedule for a topic outside the candidate list is ambiguous, '
        'never guessed', () async {
      final llm = ScriptedLlmService([
        Result.success(
          '{"intent":"schedule","topicId":"topic-made-up"}',
        ),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Schedule a lesson about unicorns',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.ambiguous);
      expect(
        result.data!.ambiguousAction,
        MentorPlanningIntent.schedule,
      );
      expect(result.data!.topic, isNull);
    });

    test('two topics with the same title stay ambiguous (picker, no guess)',
        () async {
      final llm = ScriptedLlmService([
        Result.success('{"intent":"ambiguous","action":"schedule"}'),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Schedule an algebra lesson',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.ambiguous);
      expect(result.data!.ambiguousAction, MentorPlanningIntent.schedule);
    });

    test(
      'prompt carries candidates, student message, and tool description',
      () async {
        final llm = ScriptedLlmService([
          Result.success('{"intent":"no_match"}'),
        ]);
        await resolverFor(llm).resolve(
          message: 'Can you remove the lesson tomorrow?',
          candidates: candidates,
          topicCandidates: topicCandidates,
        );
        expect(llm.capturedFeature, equals('mentor_planning_intent'));
        expect(llm.capturedMessage, contains('session-1'));
        expect(llm.capturedMessage, contains('session-2'));
        expect(llm.capturedMessage, contains('topic-calculus'));
        expect(llm.capturedMessage, contains('topic-algebra-a'));
        expect(
          llm.capturedMessage,
          contains('Can you remove the lesson tomorrow?'),
        );
        final prompt = llm.capturedSystemPrompt!;
        expect(prompt, contains('resolve_mentor_planning_intent'));
        expect(prompt, contains('"no_match"'));
        expect(prompt, contains('Negations'));
        expect(prompt, contains('ambiguous'));
        expect(prompt, contains('solicitar'));
      },
    );

    test('mention-only message scripted as no_match passes through', () async {
      final llm = ScriptedLlmService([Result.success('{"intent":"no_match"}')]);
      final result = await resolverFor(llm).resolve(
        message: 'I have a question about scheduling in general',
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.noMatch);
    });

    test('negated reschedule scripted as no_match passes through', () async {
      final llm = ScriptedLlmService([Result.success('{"intent":"no_match"}')]);
      final result = await resolverFor(llm).resolve(
        message: "Don't reschedule anything, just checking in",
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.noMatch);
    });

    test('"remove the lesson" trap scripted as no_match', () async {
      final llm = ScriptedLlmService([Result.success('{"intent":"no_match"}')]);
      final result = await resolverFor(llm).resolve(
        message: 'Can you remove the lesson tomorrow?',
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.noMatch);
      expect(result.data!.lessonId, isNull);
    });

    test('"solicitar un plan" routes to plan, not schedule', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intent":"plan","days":30,"goal":"plan de estudio"}'),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Quiero solicitar un plan de estudio',
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.plan);
      expect(result.data!.goal, equals('plan de estudio'));
    });

    test('"promover" word trap scripted as no_match', () async {
      final llm = ScriptedLlmService([Result.success('{"intent":"no_match"}')]);
      final result = await resolverFor(llm).resolve(
        message: 'Quiero promover mi aprendizaje este mes',
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.noMatch);
    });

    test('reschedule with valid candidate id resolves that lesson', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intent":"reschedule","lessonId":"session-2"}'),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Please move my calculus lesson to Thursday',
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.reschedule);
      expect(result.data!.lessonId, equals('session-2'));
    });

    test(
      'reschedule with unknown lessonId becomes ambiguous, never first',
      () async {
        final llm = ScriptedLlmService([
          Result.success('{"intent":"reschedule","lessonId":"session-99"}'),
        ]);
        final result = await resolverFor(
          llm,
        ).resolve(message: 'Move my lesson please', candidates: candidates);
        expect(result.data!.intent, MentorPlanningIntent.ambiguous);
        expect(result.data!.lessonId, isNull);
      },
    );

    test('reschedule without lessonId becomes ambiguous', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intent":"reschedule"}'),
      ]);
      final result = await resolverFor(
        llm,
      ).resolve(message: 'Muéveme la clase', candidates: candidates);
      expect(result.data!.intent, MentorPlanningIntent.ambiguous);
    });

    test('schedule without topicId becomes ambiguous', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intent":"schedule","durationMinutes":30}'),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Schedule something sometime',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.ambiguous);
      expect(result.data!.ambiguousAction, MentorPlanningIntent.schedule);
    });

    test('code-fenced JSON is parsed', () async {
      final llm = ScriptedLlmService([
        Result.success(
          '```json\n{"intent":"plan","days":60,"goal":"chemistry"}\n```',
        ),
      ]);
      final result = await resolverFor(llm).resolve(
        message: 'Plan a 60 day roadmap for chemistry',
        candidates: candidates,
      );
      expect(result.data!.intent, MentorPlanningIntent.plan);
      expect(result.data!.days, equals(60));
      expect(result.data!.goal, equals('chemistry'));
    });

    test('string numbers are parsed; out-of-range values dropped', () async {
      final llm = ScriptedLlmService([
        Result.success(
          '{"intent":"schedule","topicId":"topic-physics","durationMinutes":"90"}',
        ),
        Result.success(
          '{"intent":"schedule","topicId":"topic-physics","durationMinutes":500}',
        ),
        Result.success('{"intent":"plan","days":999}'),
      ]);
      final resolver = resolverFor(llm);

      final first = await resolver.resolve(
        message: 'schedule 90 min physics',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(first.data!.durationMinutes, equals(90));

      final second = await resolver.resolve(
        message: 'schedule 500 min physics',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(second.data!.intent, MentorPlanningIntent.schedule);
      expect(second.data!.durationMinutes, isNull);

      final third = await resolver.resolve(
        message: 'plan something',
        candidates: candidates,
      );
      expect(third.data!.days, isNull);
    });

    test('oversized digit runs are dropped, never parsed into a guess',
        () async {
      final llm = ScriptedLlmService([
        Result.success(
          '{"intent":"schedule","topicId":"topic-physics",'
          '"durationMinutes":"123456789012345678901234567890"}',
        ),
        Result.success('{"intent":"plan","days":123456789012345678901234567890}'),
      ]);
      final resolver = resolverFor(llm);

      final schedule = await resolver.resolve(
        message: 'schedule physics for 123456789012345678901234567890 minutes',
        candidates: candidates,
        topicCandidates: topicCandidates,
      );
      expect(schedule.data!.intent, MentorPlanningIntent.schedule);
      expect(schedule.data!.durationMinutes, isNull);

      final plan = await resolver.resolve(
        message: 'plan for 123456789012345678901234567890 days',
        candidates: candidates,
      );
      expect(plan.data!.intent, MentorPlanningIntent.plan);
      expect(plan.data!.days, isNull);
    });

    test('unparseable output is a failure, not a guess', () async {
      final llm = ScriptedLlmService([
        Result.success('I think they want to schedule something!'),
      ]);
      final result = await resolverFor(
        llm,
      ).resolve(message: 'schedule something', candidates: candidates);
      expect(result.isFailure, isTrue);
    });

    test('unknown intent value is a failure', () async {
      final llm = ScriptedLlmService([
        Result.success('{"intent":"cancel_lesson"}'),
      ]);
      final result = await resolverFor(
        llm,
      ).resolve(message: 'cancel my lesson', candidates: candidates);
      expect(result.isFailure, isTrue);
    });

    test('LLM failure propagates as failure', () async {
      final llm = ScriptedLlmService([Result.failure('network down')]);
      final result = await resolverFor(
        llm,
      ).resolve(message: 'schedule a lesson', candidates: candidates);
      expect(result.isFailure, isTrue);
      expect(result.error, equals('network down'));
    });

    test('missing API key fails fast without calling the LLM', () async {
      final llm = ScriptedLlmService(
        [Result.success('{"intent":"schedule","topicTitle":"math"}')],
        config: const LlmConfiguration(
          provider: LlmProvider.openRouter,
          apiKey: '',
        ),
      );
      final result = await resolverFor(
        llm,
      ).resolve(message: 'schedule a math lesson', candidates: candidates);
      expect(result.isFailure, isTrue);
      expect(llm.callCount, equals(0));
    });

    test('keyless Ollama resolves without an API key', () async {
      final llm = ScriptedLlmService(
        [Result.success('{"intent":"no_match"}')],
        config: const LlmConfiguration(
          provider: LlmProvider.ollama,
          apiKey: '',
        ),
      );
      final result = await resolverFor(
        llm,
      ).resolve(message: 'hello mentor', candidates: candidates);
      expect(result.isSuccess, isTrue);
      expect(llm.callCount, equals(1));
    });
  });
}
