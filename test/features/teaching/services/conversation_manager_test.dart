import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/vision_interpretation_service.dart';
import 'package:studyking/core/services/llm/model_router.dart';
import 'package:studyking/core/services/llm_agent/agent_loop.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/evaluated_exercise_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:studyking/features/teaching/data/models/evaluated_exercise_model.dart';
import 'package:studyking/features/teaching/services/conversation_intent_resolver.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/core/data/models/session_model.dart';
import '../../../helpers/fakes.dart';

const _jpegPayload = '/9j/4AAQSkZJRg==';

class FakeConversationRepo extends ConversationRepository {
  final List<ConversationMessage> _messages = [];
  final List<String> deletedSessionIds = [];
  bool failDelete = false;

  List<ConversationMessage> get savedMessages => List.unmodifiable(_messages);

  @override
  Future<Result<void>> saveMessage(ConversationMessage message) async {
    _messages.add(message);
    return Result.success(null);
  }

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(String sessionId) async {
    return Result.success(_messages.where((m) => m.sessionId == sessionId).toList());
  }

  @override
  Future<Result<void>> deleteSessionMessages(String sessionId) async {
    if (failDelete) return Result.failure('Simulated delete failure');
    deletedSessionIds.add(sessionId);
    _messages.removeWhere((m) => m.sessionId == sessionId);
    return Result.success(null);
  }
}

class FakeLlmService extends LlmService {
  FakeLlmService({LlmConfiguration? config})
      : super(
          config: config ??
              const LlmConfiguration(
                provider: LlmProvider.openRouter,
                apiKey: '',
              ),
        );

  String chatResponse = '{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}';
  String streamResponse = 'Mock tutor response';
  List<String>? streamChunks;
  String summaryResponse = 'Lesson summary mock';
  bool shouldThrowOnChat = false;
  bool shouldThrowStream = false;

  /// When true, [chatStream] yields [streamChunks] and then throws,
  /// simulating a mid-stream provider failure with partial content.
  bool shouldThrowAfterChunks = false;

  /// Mock token counts passed to [onTokenUsage], simulating API-returned
  /// usage data so ConversationManager.totalTokensUsed can be validated
  /// against real counts rather than the chars/4 heuristic.
  int mockInputTokens = 100;
  int mockOutputTokens = 200;

  /// Captures the last systemPrompt passed to chatStream, for asserting prompt directives.
  String? lastSystemPrompt;

  /// Captures the last `feature` passed to chatStream / chat, for asserting
  /// token attribution (Vision Next-Term §0: students must see where tokens go).
  String? lastFeature;

  /// Captures the `message` and rendered history of the last chatStream
  /// call (#861), so tests can assert the current student message reaches
  /// the LLM exactly once across `message + history`.
  String? lastStreamMessage;
  List<Map<String, String>>? lastStreamHistory;

  /// Captures the multimodal image passed to chatStream (#2427).
  String? lastImageDataUrl;

  /// Model id of every [chat] call, in call order, so tests can prove the
  /// intent call is routed to the classification model (#3471).
  final List<String> chatModelIds = [];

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
    chatModelIds.add(modelId);
    if (shouldThrowOnChat) return Result.failure('Simulated LLM chat error');
    // Simulate the real LlmService._recordCompletion path that invokes the
    // onTokenUsage callback with actual API-returned token counts.
    dispatchTokenUsage(
      mockInputTokens,
      mockOutputTokens,
      modelId,
      sessionId: sessionId,
    );
    if (message.contains('Summarize what was covered')) {
      return Result.success(summaryResponse);
    }
    return Result.success(chatResponse);
  }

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
    lastFeature = feature;
    lastStreamMessage = message;
    lastImageDataUrl = imageDataUrl;
    // Render the request the way LlmService._buildMessages does: memory
    // history (materialised now, before the assistant reply is added) or
    // the explicit history list, followed by `message` appended after.
    lastStreamHistory = memory != null
        ? ConversationMemory.fromConversationMessages(memory.getHistory())
        : history?.map((m) => Map<String, String>.from(m)).toList();
    if (shouldThrowStream) throw Exception('Simulated stream error');
    if (streamChunks != null) {
      for (final chunk in streamChunks!) {
        yield chunk;
      }
      if (shouldThrowAfterChunks) throw Exception('Simulated mid-stream error');
      // Simulate onTokenUsage invoked from _recordCompletion after the
      // streaming response completes.
      dispatchTokenUsage(
        mockInputTokens,
        mockOutputTokens,
        modelId,
        sessionId: sessionId,
      );
      return;
    }
    yield streamResponse;
    // Simulate onTokenUsage invoked from _recordCompletion after the
    // streaming response completes.
    dispatchTokenUsage(
      mockInputTokens,
      mockOutputTokens,
      modelId,
      sessionId: sessionId,
    );
  }
}

/// LLM whose stream is driven manually by the test, so an in-flight tutor turn
/// can be interrupted between chunks (agent_must_read.md §25-30).
class ControllableStreamLlmService extends LlmService {
  ControllableStreamLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
        );

  bool streamCancelled = false;
  late final StreamController<String> controller = StreamController<String>(
    onCancel: () {
      streamCancelled = true;
    },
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
      Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');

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
  }) =>
      controller.stream;
}

class FakeExerciseEvaluator extends ExerciseEvaluator {
  bool shouldThrow = false;
  bool shouldReturnFailure = false;
  final List<String> recordedQuestions = [];

  FakeExerciseEvaluator()
      : super(
          llmService: FakeLlmService(),
          modelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    recordedQuestions.add(question);
    if (shouldThrow) throw Exception('Simulated evaluator error');
    if (shouldReturnFailure) return Result.failure('Simulated evaluator failure');
    final lower = studentAnswer.toLowerCase();
    if (lower.contains('correct') || lower.contains('right') || lower.contains('yes')) {
      return Result.success(EvaluationResult(score: 0.9, explanation: 'Correct answer.'));
    } else if (lower.contains('wrong') || lower.contains('incorrect') || lower.contains('no')) {
      return Result.success(EvaluationResult(score: 0.2, explanation: 'Incorrect answer.'));
    }
    return Result.success(EvaluationResult(score: 0.5, explanation: 'Partial answer.'));
  }
}

class RichResultEvaluator extends ExerciseEvaluator {
  RichResultEvaluator()
      : super(
          llmService: FakeLlmService(),
          modelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    return Result.success(EvaluationResult(
      score: 0.85,
      explanation: 'Good work, mostly correct.',
      partialCredit: 0.5,
      conceptBreakdown: {'ConceptA': 0.9, 'ConceptB': 0.7},
    ));
  }
}

/// Hand-written fake [AgentTool] that records whether it was invoked and with
/// what arguments, returning a scripted alternative explanation. Used to assert
/// that live teaching turns route through the AgentLoop and actually execute
/// teaching tools (Vision Next-Term §3.1: explain differently when confused).
class _ExplainDifferentlyFakeTool extends AgentTool {
  bool invoked = false;
  Map<String, dynamic> capturedArgs = {};
  int executeCallCount = 0;

  @override
  String get name => 'explain_differently';

  @override
  String get description => 'Re-explain a concept with an alternative approach';

  @override
  Map<String, dynamic> get parameters => {
        'concept': {'type': 'string', 'description': 'The concept to re-explain'},
      };

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    invoked = true;
    executeCallCount++;
    capturedArgs = Map<String, dynamic>.from(args);
    return {'explanation': 'Imagine fractions as slices of a pizza.'};
  }
}

/// Hand-written fake [LlmService] that scripts streaming replies — including
/// `TOOL_CALL:` / `ARGUMENTS:` markers — so the AgentLoop tool-calling path
/// can be exercised end-to-end during teaching turns. Each scripted response is
/// yielded word-by-word to exercise progressive streaming. Records the
/// messages/history the loop sends on each LLM call so the think→act→observe
/// turn structure can be asserted.
class _ToolCallFakeLlmService extends LlmService {
  final List<String> responses;
  final List<String> messageCalls = [];
  final List<List<Map<String, String>>> historyCalls = [];

  _ToolCallFakeLlmService(this.responses)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  /// Mock token counts for simulating API-returned usage.
  int mockInputTokens = 50;
  int mockOutputTokens = 150;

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
    messageCalls.add(message);
    historyCalls.add(List<Map<String, String>>.from(history ?? []));

    final response = responses.removeAt(0);
    final words = response.split(' ');
    for (var i = 0; i < words.length; i++) {
      final chunk = words[i] + (i < words.length - 1 ? ' ' : '');
      yield chunk;
    }
    // Simulate onTokenUsage invoked from _recordCompletion after streaming.
    dispatchTokenUsage(
      mockInputTokens,
      mockOutputTokens,
      modelId,
      sessionId: sessionId,
    );
  }
}

/// Hand-written fake [OcrExtractor] returning scripted text, so image-answer
/// grading can be exercised without on-device OCR or network access.
class _FakeOcrExtractor extends OcrExtractor {
  final Future<OcrExtractionResult> Function(String rawContent, String? sourceUrl)
      _onExtract;

  _FakeOcrExtractor(this._onExtract)
      : super(modelId: 'fake-model', localeName: 'en');

  @override
  Future<OcrExtractionResult> extractText({
    required String rawContent,
    required String? sourceUrl,
    String? pickedFilePath,
  }) =>
      _onExtract(rawContent, sourceUrl);
}

/// Wraps a fake OCR extractor into a real [VisionInterpretationService] that
/// recognizes [text] from any image.
VisionInterpretationService fakeVisionService(String text) {
  return VisionInterpretationService(
    ocrExtractor: _FakeOcrExtractor(
      (_, __) async => OcrExtractionResult(
        text: text,
        extractionMethod: 'ocr_llm',
      ),
    ),
  );
}

class FixedClock extends Clock {
  final DateTime fixedTime;
  FixedClock(this.fixedTime);

  @override
  DateTime now() => fixedTime;
}

/// Clock whose time the test advances explicitly, so time-budget behaviour can
/// be asserted without waiting real minutes.
class AdvancingClock extends Clock {
  DateTime current;
  AdvancingClock(this.current);

  void advance(Duration duration) => current = current.add(duration);

  @override
  DateTime now() => current;
}

/// Compact structured decision for scripting [FakeConversationIntentResolver].
ConversationIntentDecision decided(ConversationIntent intent) =>
    ConversationIntentDecision({intent});

void main() {
  group('ConversationManager', () {
    late FakeLlmService llmService;
    late FakeExerciseEvaluator exerciseEvaluator;
    late FakeConversationIntentResolver intentResolver;
    late ConversationManager manager;

    setUp(() {
      llmService = FakeLlmService();
      exerciseEvaluator = FakeExerciseEvaluator();
      intentResolver = FakeConversationIntentResolver();
      manager = ConversationManager(
        llmService: llmService,
        modelId: 'test-model',
        sessionId: 'test-session',
        studentId: 'student-123',
        topicTitle: 'Algebra Basics',
        subjectId: 'math',
        topicId: 'topic-1',
        exerciseEvaluator: exerciseEvaluator,
        localeName: 'en',
        intentResolver: intentResolver,
      );
    });

    test('call turns enter lesson history without grading', () async {
      final result = await manager.recordCall([
        (student: true, text: 'Can you repeat?'),
        (student: false, text: 'Divide both sides.'),
      ]);
      expect(result.isSuccess, isTrue);
      expect(manager.messages.map((m) => m.role), [MessageRole.student, MessageRole.tutor]);
      expect(manager.messages.last.content, 'Divide both sides.');
      expect(manager.exerciseCount, 0);
    });

    group('initial state', () {
      test('starts with default values', () {
        expect(manager.messages, isEmpty);
        expect(manager.phase, equals(ConversationPhase.greeting));
        expect(manager.exerciseCount, equals(0));
        expect(manager.correctCount, equals(0));
        expect(manager.adaptivePace, equals(1.0));
        expect(manager.studentId, equals('student-123'));
        expect(manager.sessionId, equals('test-session'));
        expect(manager.subjectId, equals('math'));
        expect(manager.topicId, equals('topic-1'));
        expect(manager.topicTitle, equals('Algebra Basics'));
      });
    });

    group('slides usage tracking', () {
      test('defaults to false and becomes true once marked', () {
        expect(manager.slidesUsed, isFalse);
        manager.markSlidesUsed();
        expect(manager.slidesUsed, isTrue);
      });

      test('stays true when marked more than once', () {
        manager.markSlidesUsed();
        manager.markSlidesUsed();
        expect(manager.slidesUsed, isTrue);
      });
    });

    group('slide answers', () {
      test('records a graded correct answer for lesson-end write-through', () async {
        await manager.recordSlideAnswer(
          questionText: 'Capital of France?',
          studentAnswer: 'Paris',
          isCorrect: true,
        );

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(1));
        final recorded = manager.evaluatedExercises.single;
        expect(recorded.questionText, equals('Capital of France?'));
        expect(recorded.studentAnswer, equals('Paris'));
        expect(recorded.isCorrect, isTrue);
        expect(recorded.evaluable, isTrue);
        // Attribution follows the scope the answer was given in (#3307).
        expect(recorded.subjectId, equals('math'));
        expect(recorded.topicId, equals('topic-1'));
      });

      test('records a wrong answer without counting it correct', () async {
        await manager.recordSlideAnswer(
          questionText: 'Capital of France?',
          studentAnswer: 'Rome',
          isCorrect: false,
        );

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(0));
        expect(manager.evaluatedExercises.single.isCorrect, isFalse);
        expect(manager.evaluatedExercises.single.evaluable, isTrue);
      });

      test('records an ungraded answer as non-evaluable', () async {
        await manager.recordSlideAnswer(
          questionText: 'Explain your reasoning.',
          studentAnswer: 'Because it follows.',
          isCorrect: null,
        );

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(0));
        final recorded = manager.evaluatedExercises.single;
        expect(recorded.evaluable, isFalse);
        expect(recorded.result.score, equals(0.5));
      });
    });

    group('remaining class time', () {
      ConversationManager buildWithClock({
        required Clock clock,
        int plannedDurationMinutes = 30,
      }) {
        return ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'test-session',
          studentId: 'student-123',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          topicId: 'topic-1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          clock: clock,
          plannedDurationMinutes: plannedDurationMinutes,
        );
      }

      test('reports the full requested duration before time elapses', () {
        final clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        final timedManager = buildWithClock(clock: clock);

        expect(timedManager.plannedDurationMinutes, equals(30));
        expect(timedManager.remainingMinutes, equals(30));
      });

      test('decreases as the lesson clock advances', () {
        final clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        final timedManager = buildWithClock(clock: clock);

        clock.advance(const Duration(minutes: 12));

        expect(timedManager.remainingMinutes, equals(18));
      });

      test('never reports negative remaining time after the hour is spent', () {
        final clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        final timedManager = buildWithClock(clock: clock);

        clock.advance(const Duration(minutes: 45));

        expect(timedManager.remainingMinutes, equals(0));
      });

      test('injects the live remaining time into the tutor system prompt', () async {
        final clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        final timedManager = buildWithClock(clock: clock);

        clock.advance(const Duration(minutes: 10));
        await timedManager.sendMessage('Explain the next step').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('TIME BUDGET'));
        expect(llmService.lastSystemPrompt!, contains('20 of 30 minutes'));
      });

      test('tells the tutor to close once the class hour is spent', () async {
        final clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        final timedManager = buildWithClock(clock: clock);

        clock.advance(const Duration(minutes: 31));
        await timedManager.sendMessage('What else should we cover?').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('CLASS TIME IS UP'));
      });

      test('image-analysis turns also respect the class-hour budget', () async {
        final clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        final timedManager = buildWithClock(clock: clock);

        clock.advance(const Duration(minutes: 27));
        await timedManager.processImage(_jpegPayload).toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(
          llmService.lastSystemPrompt!,
          contains('only 3 of 30 minutes remain'),
        );
      });
    });

    group('initialize', () {
      test('sets phase to greeting', () async {
        manager.phase = ConversationPhase.teaching;
        await manager.initialize();
        expect(manager.phase, equals(ConversationPhase.greeting));
      });
    });

    group('generateLessonPlan', () {
      test('returns LessonPlan from LLM service', () async {
        final planResult = await manager.generateLessonPlan(
          durationMinutes: 45,
        );

        expect(planResult.isSuccess, isTrue);
        final plan = planResult.data!;
        expect(plan.goals, isNotEmpty);
        expect(plan.sections, isNotEmpty);
        expect(plan.totalDurationMinutes, greaterThan(0));
        expect(manager.lessonPlan, isNotNull);
      });

      test('falls back to default plan on malformed JSON', () async {
        llmService.chatResponse = 'invalid json';
        final planResult = await manager.generateLessonPlan(
          durationMinutes: 30,
        );

        expect(planResult.isSuccess, isTrue);
        final plan = planResult.data!;
        expect(plan.goals, isNotEmpty);
        expect(plan.totalDurationMinutes, equals(30));
      });

      test('falls back to default plan when LLM returns failure', () async {
        llmService.shouldThrowOnChat = true;
        final planResult = await manager.generateLessonPlan(
          durationMinutes: 45,
        );

        expect(planResult.isSuccess, isTrue);
        final plan = planResult.data!;
        expect(plan.goals, isNotEmpty);
        expect(plan.totalDurationMinutes, equals(45));
        expect(manager.lessonPlan, isNotNull);
      });

      test('recovers after LLM failure for subsequent plan generation', () async {
        llmService.shouldThrowOnChat = true;
        await manager.generateLessonPlan(durationMinutes: 30);

        llmService.shouldThrowOnChat = false;
        final planResult = await manager.generateLessonPlan(durationMinutes: 45);

        expect(planResult.isSuccess, isTrue);
        final plan = planResult.data!;
        expect(plan.goals, isNotEmpty);
        expect(plan.sections, isNotEmpty);
        expect(manager.lessonPlan, isNotNull);
      });

      test('an integral double duration keeps the tailored plan (#2618)',
          () async {
        llmService.chatResponse = '{"goals":["Tailored"],"sections":'
            '[{"title":"T","duration":10.0,"type":"explanation"}]}';

        final planResult = await manager.generateLessonPlan(
          durationMinutes: 30,
        );

        final plan = planResult.data!;
        expect(plan.goals, ['Tailored']);
        expect(plan.totalDurationMinutes, 10);
        expect(manager.lessonPlanFallbackReason, isNull);
      });

      test('a fenced valid plan is used instead of the default (#2655)',
          () async {
        llmService.chatResponse = '```json\n'
            '{"goals":["Tailored"],"sections":'
            '[{"title":"T","duration":12,"type":"quiz"}]}\n'
            '```';

        final planResult = await manager.generateLessonPlan(
          durationMinutes: 30,
        );

        final plan = planResult.data!;
        expect(plan.goals, ['Tailored']);
        expect(plan.totalDurationMinutes, 12);
        expect(manager.lessonPlanFallbackReason, isNull);
      });

      test('records why the default plan was substituted (#2618)', () async {
        llmService.chatResponse = 'invalid json';

        await manager.generateLessonPlan(durationMinutes: 30);

        expect(manager.lessonPlanFallbackReason, isNotNull);
        expect(manager.lessonPlanFallbackReason, contains('could not be parsed'));
      });

      test('clears the fallback reason when a tailored plan parses (#2618)',
          () async {
        llmService.chatResponse = 'invalid json';
        await manager.generateLessonPlan(durationMinutes: 30);
        expect(manager.lessonPlanFallbackReason, isNotNull);

        llmService.chatResponse = '{"goals":["Tailored"],"sections":'
            '[{"title":"T","duration":10,"type":"explanation"}]}';
        await manager.generateLessonPlan(durationMinutes: 30);

        expect(manager.lessonPlanFallbackReason, isNull);
      });
    });

    group('sendMessage', () {
      setUp(() async {
        await manager.initialize();
      });

      test('adds user and tutor messages to the list', () async {
        await manager.sendMessage('Hello').toList();

        expect(manager.messages.length, equals(2));
        expect(manager.messages[0].role, equals(MessageRole.student));
        expect(manager.messages[0].content, equals('Hello'));
        expect(manager.messages[1].role, equals(MessageRole.tutor));
        expect(manager.messages[1].content, contains('Mock tutor response'));
      });

      test('transitions from greeting to teaching phase on first message', () async {
        expect(manager.phase, equals(ConversationPhase.greeting));

        await manager.sendMessage('I am ready to learn').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('a throwing student-intent classification degrades to no-match',
          () async {
        intentResolver.throwOnStudentMessage = true;

        await manager.sendMessage('Hello').toList();

        // The turn still completes and the tutor reply is delivered; the
        // failed classification must not abort the lesson (#2792).
        expect(manager.messages.length, equals(2));
        expect(manager.messages[1].role, equals(MessageRole.tutor));
      });

      test(
          'a throwing classification after a tutor reply leaves the phase '
          'unchanged', () async {
        await manager.sendMessage('Hello').toList();
        intentResolver.throwOnStudentMessage = true;

        await manager.sendMessage('next').toList();

        // The folded pose judgement is lost with the failed call, exactly
        // like the old separate reply call: no exercise phase is entered and
        // the turn still completes (#3471).
        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.messages.length, equals(4));
      });

      test('one intent call per turn, routed to intentModelId (#3471)',
          () async {
        final llm = FakeLlmService(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );
        final m = ConversationManager(
          llmService: llm,
          modelId: 'tutor-model',
          intentModelId: 'classification-model',
          sessionId: 'intent-model-session',
          studentId: 'student-123',
          topicTitle: 'Fractions',
          subjectId: 'math',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
        );
        await m.initialize();

        await m.sendMessage('Hello').toList();

        // Exactly one extra LLM call for the turn, and it is the intent
        // decision on the cheap classification model - never the tutor model.
        expect(llm.chatModelIds, equals(['classification-model']));
      });

      test('a wrap-up turn is never flipped back into an exercise answer',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.transitionToClosing();

        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('thanks, bye').toList();

        // The previous reply is judged but the closing guard drops it: no
        // exercise answer is recorded during wrap-up (#3471).
        expect(manager.phase, equals(ConversationPhase.closing));
        expect(manager.evaluatedExercises, isEmpty);
      });

      test('re-initializing drops the pending reply judgement', () async {
        await manager.sendMessage('Hello').toList();
        await manager.initialize();

        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('fresh lesson topic').toList();

        expect(intentResolver.previousTutorReplies.last, isNull);
        expect(manager.evaluatedExercises, isEmpty);
      });

      test('a failed folded judgement is re-classified exactly once (#3473)',
          () async {
        await manager.sendMessage('Hello').toList();

        // The folded student-intent call fails: the reply judgement is not a
        // confident no-match and must not be dropped.
        intentResolver.throwOnStudentMessage = true;
        await manager.sendMessage('failed turn').toList();
        intentResolver.throwOnStudentMessage = false;

        intentResolver.scriptTutorReply(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('Next').toList();

        // One bounded retry through the dedicated reply classification, then
        // the confirmed exercise is captured and the answer graded against it
        // instead of losing mastery.
        expect(
          intentResolver.tutorReplies
              .where((r) => r == 'Mock tutor response'),
          hasLength(1),
        );
        expect(
          exerciseEvaluator.recordedQuestions,
          equals(['Mock tutor response']),
        );
        expect(manager.evaluatedExercises, hasLength(1));
      });

      test('yields stream chunks to the caller', () async {
        final chunks = await manager.sendMessage('Hello').toList();

        expect(chunks.isNotEmpty, isTrue);
      });

      test('yields each streamed byte exactly once across chunks', () async {
        llmService.streamChunks = ['Hel', 'lo wo', 'rld'];

        final chunks = await manager.sendMessage('Hello').toList();

        expect(chunks.join(), equals('Hello world'));
        expect(manager.messages.length, equals(2));
        expect(manager.messages[1].role, equals(MessageRole.tutor));
        expect(manager.messages[1].content, equals('Hello world'));
      });

      test('requestStop ends the turn early and persists the partial reply once',
          () async {
        final controllable = ControllableStreamLlmService();
        final stoppedManager = ConversationManager(
          llmService: controllable,
          modelId: 'test-model',
          sessionId: 'test-session',
          studentId: 'student-123',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          topicId: 'topic-1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
        );
        await stoppedManager.initialize();

        final chunks = <String>[];
        final done = Completer<void>();
        final subscription = stoppedManager.sendMessage('Explain this').listen(
          chunks.add,
          onDone: done.complete,
        );
        await Future<void>.delayed(Duration.zero);

        controllable.controller.add('Partial explanation');
        await Future<void>.delayed(Duration.zero);
        expect(chunks.join(), contains('Partial explanation'));

        stoppedManager.requestStop();
        await done.future.timeout(const Duration(seconds: 2));
        await subscription.cancel();

        expect(controllable.streamCancelled, isTrue);
        expect(
          stoppedManager.messages
              .where((m) => m.role == MessageRole.tutor)
              .map((m) => m.content)
              .toList(),
          equals(['Partial explanation']),
        );

        await controllable.controller.close();
      });

      test('throws when LLM stream fails during sendMessage', () async {
        llmService.shouldThrowStream = true;

        // Nothing arrived to preserve, so the failure surfaces to the
        // caller (TutorScreen shows its init-error/retry UI, #1011)
        // instead of silently ending an empty turn.
        expect(
          () => manager.sendMessage('Hello').toList(),
          throwsA(isA<Exception>()),
        );
      });

      test(
          'preserves partial content but surfaces the failure when LLM '
          'stream fails mid-reply', () async {
        llmService.streamChunks = ['Partial reply'];
        llmService.shouldThrowAfterChunks = true;

        // Partial content is preserved in memory, but the failure still
        // surfaces: a failed turn must never look like a successful
        // completion (failure-as-empty).
        await expectLater(
          manager.sendMessage('Hello').toList(),
          throwsA(isA<Exception>()),
        );
        expect(
          manager.messages.map((m) => m.content).join(),
          contains('Partial reply'),
        );
      });

      test('handles exercise evaluator throw gracefully with fallback result', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        exerciseEvaluator.shouldThrow = true;

        final chunks = await manager.sendMessage('answer').toList();

        expect(chunks.isNotEmpty, isTrue);
        expect(manager.lastEvaluationResult, isNotNull);
        expect(manager.lastEvaluationResult!.score, equals(0.5));
        expect(manager.phase, equals(ConversationPhase.feedback));
      });

      test('handles evaluator Result.failure gracefully with fallback', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        exerciseEvaluator.shouldReturnFailure = true;

        final chunks = await manager.sendMessage('answer').toList();

        expect(chunks.isNotEmpty, isTrue);
        expect(manager.lastEvaluationResult, isNotNull);
        expect(manager.lastEvaluationResult!.score, equals(0.5));
        expect(manager.lastEvaluationResult!.explanation, contains('Simulated evaluator failure'));
        expect(manager.phase, equals(ConversationPhase.feedback));
      });

      test('marks the recorded exercise unevaluable on evaluator failure',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        exerciseEvaluator.shouldReturnFailure = true;

        await manager.sendMessage('answer').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.last.evaluable, isFalse);
        expect(manager.evaluatedExercises.last.result.score, equals(0.5));
      });

      test('marks the recorded exercise unevaluable on evaluator throw',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        exerciseEvaluator.shouldThrow = true;

        await manager.sendMessage('answer').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.last.evaluable, isFalse);
      });

      test('marks graded exercises evaluable', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        await manager.sendMessage('correct').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.last.evaluable, isTrue);
      });

      test('preserves exercise count after evaluator error during exercise', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        exerciseEvaluator.shouldThrow = true;

        await manager.sendMessage('answer').toList();

        expect(manager.exerciseCount, equals(1));
      });
    });

    group('exercise evaluation', () {
      setUp(() async {
        await manager.initialize();
      });

      test('evaluates correct response in exercise phase', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        await manager.sendMessage('correct').toList();

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(1));
        expect(manager.adaptivePace, greaterThan(1.0));
        expect(manager.lastEvaluationResult, isNotNull);
        expect(manager.lastEvaluationResult!.score, greaterThanOrEqualTo(0.7));
      });

      test('evaluates incorrect response in exercise phase', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        await manager.sendMessage('wrong').toList();

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(0));
        expect(manager.adaptivePace, lessThan(1.0));
        expect(manager.lastEvaluationResult!.score, lessThanOrEqualTo(0.3));
      });

      test('records every evaluated exercise for lesson-end attempts', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('correct').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();

        expect(manager.evaluatedExercises, hasLength(2));
        expect(manager.evaluatedExercises.first.isCorrect, isTrue);
        expect(manager.evaluatedExercises.first.studentAnswer, equals('correct'));
        expect(manager.evaluatedExercises.last.isCorrect, isFalse);
        expect(manager.evaluatedExercises.last.studentAnswer, equals('wrong'));
        expect(manager.evaluatedExercises.last.result.explanation, isNotEmpty);
      });

      test('evaluates neutral response as neither correct nor incorrect', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        await manager.sendMessage('maybe').toList();

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(0));
        expect(manager.adaptivePace, equals(1.0));
        expect(manager.lastEvaluationResult!.score, equals(0.5));
      });

      test('transitions to feedback after exercise evaluation', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        await manager.sendMessage('correct').toList();

        expect(manager.phase, equals(ConversationPhase.feedback));
      });

      test('adaptive pace caps at 1.5 maximum', () async {
        await manager.sendMessage('Hello').toList();

        for (int i = 0; i < 10; i++) {
          manager.phase = ConversationPhase.exercise;
          await manager.sendMessage('correct').toList();
          manager.phase = ConversationPhase.feedback;
          await manager.sendMessage('next').toList();
        }

        expect(manager.adaptivePace, lessThanOrEqualTo(1.5));
      });

      test('adaptive pace floors at 0.5 minimum', () async {
        await manager.sendMessage('Hello').toList();

        for (int i = 0; i < 10; i++) {
          manager.phase = ConversationPhase.exercise;
          await manager.sendMessage('wrong').toList();
          manager.phase = ConversationPhase.feedback;
          await manager.sendMessage('continue').toList();
        }

        expect(manager.adaptivePace, greaterThanOrEqualTo(0.5));
      });
    });

    group('exercise question capture', () {
      setUp(() async {
        await manager.initialize();
      });

      test('captures the generated exercise question on request',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));

        await manager.sendMessage('give me an exercise').toList();

        expect(manager.phase, equals(ConversationPhase.exercise));
        expect(manager.capturedExerciseQuestion,
            equals('Solve: what is 2 + 2?'));
      });

      test('evaluates the student answer against the captured question',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        exerciseEvaluator.recordedQuestions.clear();
        await manager.sendMessage('4').toList();

        expect(exerciseEvaluator.recordedQuestions,
            equals(['Solve: what is 2 + 2?']));
      });

      test('follow-up teaching reply does not overwrite the captured question',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        llmService.streamResponse = 'Great job! Moving on.';
        await manager.sendMessage('4').toList();

        expect(manager.capturedExerciseQuestion,
            equals('Solve: what is 2 + 2?'));
      });

      test('evaluates two consecutive answers in one exercise block',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        await manager.sendMessage('wrong').toList();
        expect(manager.phase, equals(ConversationPhase.feedback));
        expect(manager.consecutiveIncorrectCount, equals(1));

        // Still in the exercise block (pending question not yet cleared):
        // this second answer must be evaluated, not treated as plain chat.
        await manager.sendMessage('correct').toList();

        expect(manager.evaluatedExercises, hasLength(2));
        expect(manager.evaluatedExercises.first.studentAnswer,
            equals('wrong'));
        expect(manager.evaluatedExercises.last.studentAnswer,
            equals('correct'));
        expect(exerciseEvaluator.recordedQuestions, hasLength(2));
        expect(manager.consecutiveIncorrectCount, equals(0));
      });

      test('continue signal clears the pending question without evaluating',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();
        await manager.sendMessage('correct').toList();
        expect(manager.evaluatedExercises, hasLength(1));

        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('next').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.capturedExerciseQuestion, equals(''));
        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('confusion signal is not evaluated as an exercise answer',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();
        await manager.sendMessage('correct').toList();
        expect(manager.evaluatedExercises, hasLength(1));

        intentResolver.scriptStudent(decided(ConversationIntent.confusion));
        await manager.sendMessage("I don't get it").toList();

        expect(manager.evaluatedExercises, hasLength(1));
      });
    });

    group('exercise interval measurement', () {
      late AdvancingClock clock;

      setUp(() async {
        clock = AdvancingClock(DateTime(2026, 1, 1, 9));
        manager = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'test-session',
          studentId: 'student-123',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          topicId: 'topic-1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          intentResolver: intentResolver,
          clock: clock,
        );
        await manager.initialize();
      });

      test('measures unequal intervals per attempt, not class-time shares',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        clock.advance(const Duration(minutes: 3));
        await manager.sendMessage('4').toList();
        // A second answer to the same pending question restarts the lap: its
        // interval must not overlap the first answer's.
        clock.advance(const Duration(minutes: 7));
        await manager.sendMessage('5').toList();

        expect(manager.evaluatedExercises, hasLength(2));
        expect(manager.evaluatedExercises[0].activeDurationMs, equals(180000));
        expect(manager.evaluatedExercises[1].activeDurationMs, equals(420000));
      });

      test('leaves the interval unmeasured without a posed question',
          () async {
        manager.phase = ConversationPhase.exercise;
        clock.advance(const Duration(minutes: 3));
        await manager.sendMessage('answer').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.single.activeDurationMs, isNull);
      });

      test('measures an inline tutor-posed exercise from its reply time',
          () async {
        // #3471 defers the "poses exercise?" judgement to the next turn;
        // the interval must still start when the question was delivered,
        // not when it was classified (#3312).
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        await manager.sendMessage('Teach me algebra').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));

        clock.advance(const Duration(minutes: 4));
        intentResolver
            .scriptStudent(decided(ConversationIntent.posesExercise));
        await manager.sendMessage('4').toList();

        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.single.activeDurationMs,
            equals(240000));
      });

      test('clears the measurement when the exercise block closes',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();
        await manager.sendMessage('4').toList();

        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('continue').toList();
        expect(manager.capturedExerciseQuestion, equals(''));

        manager.transitionToExercise();
        clock.advance(const Duration(minutes: 2));
        await manager.sendMessage('new answer').toList();

        // The prior block's pose time must not leak into the new one: the
        // fresh block starts unmeasured until its question is captured.
        expect(manager.evaluatedExercises.last.activeDurationMs, isNull);
      });
    });

    group('exercise history cap (#2572)', () {
      ConversationManager buildCappedManager({
        Future<void> Function(List<EvaluatedExercise>, Set<int>)? onOverflow,
      }) {
        return ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'cap-session',
          studentId: 'student-123',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          topicId: 'topic-1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          onExerciseBufferOverflow: onOverflow,
        );
      }

      Future<void> answerExercises(ConversationManager m, int count) async {
        for (var i = 0; i < count; i++) {
          m.transitionToExercise();
          await m.sendMessage('answer $i').toList();
        }
      }

      test('flushes answers past the cap through the overflow sink', () async {
        final flushed = <EvaluatedExercise>[];
        final capped = buildCappedManager(
          onOverflow: (evicted, resolved) async {
            flushed.addAll(evicted);
            resolved.addAll(List.generate(evicted.length, (i) => i));
          },
        );

        await answerExercises(capped, 61);

        // Memory stays bounded at the cap...
        expect(capped.evaluatedExercises, hasLength(60));
        // ...and the evicted answer was handed to persistence, not dropped.
        expect(flushed, hasLength(1));
        expect(flushed.single.studentAnswer, equals('answer 0'));
        expect(capped.evaluatedExercises.first.studentAnswer, equals('answer 1'));
      });

      test('trims only resolved entries when the sink partially fails',
          () async {
        final persisted = <String>[];
        final capped = buildCappedManager(
          onOverflow: (evicted, resolved) async {
            for (var i = 0; i < evicted.length; i++) {
              // Simulate a per-answer write failure for the oldest entry.
              if (evicted[i].studentAnswer == 'answer 0') continue;
              persisted.add(evicted[i].studentAnswer);
              resolved.add(i);
            }
          },
        );

        // First answer past the cap fails to persist and stays buffered, so
        // the next answer evicts two entries at once.
        await answerExercises(capped, 62);

        expect(persisted, equals(['answer 1']));
        // The failed entry is still buffered for a retry...
        expect(capped.evaluatedExercises, hasLength(61));
        expect(capped.evaluatedExercises.first.studentAnswer, equals('answer 0'));
      });

      test('trims entries resolved before a mid-batch sink throw', () async {
        var calls = 0;
        final capped = buildCappedManager(
          onOverflow: (evicted, resolved) async {
            calls++;
            if (calls == 1) {
              // Nothing was persisted: the whole batch stays buffered.
              throw StateError('flush failed');
            }
            // Second batch: the first entry persisted, the second throws.
            resolved.add(0);
            throw StateError('flush failed after partial persistence');
          },
        );

        await answerExercises(capped, 62);

        // answer 0 was persisted before the throw and must be trimmed;
        // answer 1 failed and stays buffered for a retry.
        expect(capped.evaluatedExercises, hasLength(61));
        expect(capped.evaluatedExercises.first.studentAnswer, equals('answer 1'));
      });

      test('pendingExerciseFlush completes only after the sink finishes',
          () async {
        final gate = Completer<void>();
        final capped = buildCappedManager(
          onOverflow: (evicted, resolved) async {
            await gate.future;
            resolved.addAll(List.generate(evicted.length, (i) => i));
          },
        );
        await answerExercises(capped, 60);

        final recording = capped.recordSlideAnswer(
          questionText: 'q',
          studentAnswer: 'slide 0',
          isCorrect: true,
        );
        var flushed = false;
        final pending = capped.pendingExerciseFlush.then((_) => flushed = true);
        await Future<void>.delayed(Duration.zero);
        expect(flushed, isFalse,
            reason: 'the flush is still awaiting the sink');

        gate.complete();
        await recording;
        await pending;
        expect(flushed, isTrue);
        expect(capped.evaluatedExercises, hasLength(60));
      });

      test('serializes overlapping flushes: no answer persisted twice or lost',
          () async {
        final persisted = <String>[];
        final gates = [Completer<void>(), Completer<void>()];
        var calls = 0;
        final capped = buildCappedManager(
          onOverflow: (evicted, resolved) async {
            final gate = gates[calls++];
            await gate.future;
            for (var i = 0; i < evicted.length; i++) {
              persisted.add(evicted[i].studentAnswer);
              resolved.add(i);
            }
          },
        );

        await answerExercises(capped, 60);

        // Two answers arrive while the first flush is awaiting its sink.
        final first = capped.recordSlideAnswer(
          questionText: 'slide question 1',
          studentAnswer: 'slide 0',
          isCorrect: true,
        );
        final second = capped.recordSlideAnswer(
          questionText: 'slide question 2',
          studentAnswer: 'slide 1',
          isCorrect: true,
        );

        // Resolve the second flush first: with overlapping flushes the second
        // one evicts the entries the first one is still persisting.
        gates[1].complete();
        await Future<void>.delayed(Duration.zero);
        gates[0].complete();
        await first;
        await second;

        // Every evicted answer reached the sink exactly once, none skipped.
        expect(persisted, equals(['answer 0', 'answer 1']));
        // The buffer stays bounded and keeps the newest answers in order.
        expect(capped.evaluatedExercises, hasLength(60));
        expect(capped.evaluatedExercises.first.studentAnswer, equals('answer 2'));
        expect(capped.evaluatedExercises.last.studentAnswer, equals('slide 1'));
      });

      test('keeps evicted answers buffered when the overflow sink fails',
          () async {
        final capped = buildCappedManager(
          onOverflow: (_, __) async => throw StateError('flush failed'),
        );

        await answerExercises(capped, 61);

        // A failed flush must not discard answers that were never persisted.
        expect(capped.evaluatedExercises, hasLength(61));
      });
    });

    group('phase transitions', () {
      setUp(() async {
        await manager.initialize();
      });

      test('transitionToExercise sets phase to exercise', () {
        manager.transitionToExercise();
        expect(manager.phase, equals(ConversationPhase.exercise));
      });

      test('transitionToClosing sets phase to closing', () {
        manager.transitionToClosing();
        expect(manager.phase, equals(ConversationPhase.closing));
      });
    });

    group('recordCorrectAnswer', () {
      setUp(() async {
        await manager.initialize();
      });

      test('increments correct count and exercise count', () {
        manager.recordCorrectAnswer();
        expect(manager.correctCount, equals(1));
        expect(manager.exerciseCount, equals(1));
      });

      test('increases adaptive pace', () {
        final before = manager.adaptivePace;
        manager.recordCorrectAnswer();
        expect(manager.adaptivePace, greaterThan(before));
      });
    });

    group('recordIncorrectAnswer', () {
      setUp(() async {
        await manager.initialize();
      });

      test('increments exercise count but not correct count', () {
        manager.recordIncorrectAnswer();
        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(0));
      });

      test('decreases adaptive pace', () {
        final before = manager.adaptivePace;
        manager.recordIncorrectAnswer();
        expect(manager.adaptivePace, lessThan(before));
      });
    });

    group('confidenceRating', () {
      setUp(() async {
        await manager.initialize();
      });

      test('returns 0.5 when no exercises have been done', () {
        expect(manager.confidenceRating, equals(0.5));
      });

      test('increases with more correct answers', () {
        manager.recordCorrectAnswer();
        expect(manager.confidenceRating, greaterThan(0.5));
      });

      test('decreases with incorrect answers', () {
        manager.recordCorrectAnswer();
        final afterCorrect = manager.confidenceRating;
        manager.recordIncorrectAnswer();
        expect(manager.confidenceRating, lessThan(afterCorrect));
      });

      test('stays within 0.0 to 1.0 range', () {
        for (int i = 0; i < 20; i++) {
          manager.recordCorrectAnswer();
        }
        expect(manager.confidenceRating, greaterThanOrEqualTo(0.0));
        expect(manager.confidenceRating, lessThanOrEqualTo(1.0));

        for (int i = 0; i < 20; i++) {
          manager.recordIncorrectAnswer();
        }
        expect(manager.confidenceRating, greaterThanOrEqualTo(0.0));
        expect(manager.confidenceRating, lessThanOrEqualTo(1.0));
      });
    });

    group('generateSummary', () {
      test('returns summary from LLM service', () async {
        await manager.initialize();

        final result = await manager.generateSummary();

        expect(result.isSuccess, isTrue);
        expect(result.data, equals('Lesson summary mock'));
      });

      test('returns failure Result when LLM service fails', () async {
        await manager.initialize();
        llmService.shouldThrowOnChat = true;

        final result = await manager.generateSummary();

        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });

      test('recovers after LLM error on subsequent call', () async {
        await manager.initialize();
        llmService.shouldThrowOnChat = true;
        final firstResult = await manager.generateSummary();
        expect(firstResult.isFailure, isTrue);

        llmService.shouldThrowOnChat = false;
        final secondResult = await manager.generateSummary();
        expect(secondResult.isSuccess, isTrue);
        expect(secondResult.data, equals('Lesson summary mock'));
      });

      test('failure Result distinguishable from empty success', () async {
        await manager.initialize();
        llmService.shouldThrowOnChat = true;
        final failure = await manager.generateSummary();
        expect(failure.isFailure, isTrue);
        // empty string success would be isSuccess with ''
        final emptySuccess = Result<String>.success('');
        expect(emptySuccess.isSuccess, isTrue);
        expect(failure.isFailure, isNot(equals(emptySuccess.isFailure)));
      });
    });

    group('toSession', () {
      test('creates a TutorSession with manager state', () async {
        await manager.initialize();

        await manager.sendMessage('Hello').toList();
        manager.recordCorrectAnswer();
        manager.recordCorrectAnswer();
        manager.recordIncorrectAnswer();

        final session = manager.toSession();

        expect(session.id, equals('test-session'));
        expect(session.studentId, equals('student-123'));
        expect(session.subjectId, equals('math'));
        expect(session.topicId, equals('topic-1'));
        expect(session.topicTitle, equals('Algebra Basics'));
        expect(session.status, equals(SessionStatus.completed));
        expect(session.questionsAsked, equals(3));
        expect(session.questionsCorrect, equals(2));
        expect(session.topicsCovered, contains('Algebra Basics'));
      });

      test('session contains adaptive pace in tutor notes', () async {
        await manager.initialize();

        await manager.sendMessage('Hello').toList();
        manager.recordCorrectAnswer();

        final session = manager.toSession();
        expect(session.tutorNotes, contains('Adaptive pace'));
      });

      test('session keeps the requested planned duration (#1202)', () async {
        for (final minutes in [30, 90]) {
          final timed = ConversationManager(
            llmService: llmService,
            modelId: 'test-model',
            sessionId: 'test-session-$minutes',
            studentId: 'student-123',
            topicTitle: 'Algebra Basics',
            subjectId: 'math',
            topicId: 'topic-1',
            exerciseEvaluator: exerciseEvaluator,
            localeName: 'en',
            plannedDurationMinutes: minutes,
          );
          expect(timed.toSession().plannedDurationMinutes, equals(minutes));
        }
      });

      test('session uses clock for endTime', () async {
        await manager.initialize();

        final session = manager.toSession();
        expect(session.endTime, isNotNull);
        expect(session.endTime!.isAfter(session.startTime) || session.endTime == session.startTime, isTrue);
      });

      test('session includes lesson plan JSON', () async {
        await manager.generateLessonPlan(durationMinutes: 45);
        await manager.initialize();

        final session = manager.toSession();
        expect(session.lessonPlanJson, contains('goals'));
      });

      test('session includes totalTokensUsed tracked from LLM calls', () async {
        await manager.initialize();
        await manager.sendMessage('Hello').toList();

        final session = manager.toSession();
        expect(session.totalTokensUsed, greaterThan(0));
      });

      test('totalTokensUsed reflects actual API token counts, not chars/4', () async {
        // Vision Next-Term §0: students must see actual token counts, not
        // a chars/4 heuristic. The FakeLlmService simulates onTokenUsage
        // being called with (inputTokens: 100, outputTokens: 200) for each
        // LLM call. After one sendMessage, totalTokensUsed should be 300.
        llmService.mockInputTokens = 100;
        llmService.mockOutputTokens = 200;

        await manager.initialize();
        await manager.sendMessage('Hello').toList();

        // 100 + 200 = 300, NOT content.length ~/ 4 (which would be ~3 for "Mock tutor response")
        expect(manager.totalTokensUsed, equals(300));
        final session = manager.toSession();
        expect(session.totalTokensUsed, equals(300));
      });

      test('totalTokensUsed accumulates across multiple turns', () async {
        llmService.mockInputTokens = 150;
        llmService.mockOutputTokens = 250;

        await manager.initialize();
        await manager.sendMessage('Hello').toList();
        await manager.sendMessage('Tell me more').toList();

        // Each turn triggers one onTokenUsage call: 2 × (150 + 250) = 800
        expect(manager.totalTokensUsed, equals(800));
      });

      test(
        'two live managers on one service each count only their own calls (#888)',
        () async {
          llmService.mockInputTokens = 100;
          llmService.mockOutputTokens = 200;
          final other = ConversationManager(
            llmService: llmService,
            modelId: 'test-model',
            sessionId: 'other-session',
            studentId: 'student-456',
            topicTitle: 'Geometry',
            subjectId: 'math',
            topicId: 'topic-2',
            exerciseEvaluator: exerciseEvaluator,
            localeName: 'en',
          );
          addTearDown(other.dispose);

          await manager.initialize();
          await other.initialize();
          await manager.sendMessage('Hello').toList();
          expect(manager.totalTokensUsed, equals(300));
          expect(other.totalTokensUsed, equals(0));

          await other.sendMessage('Hello').toList();
          expect(other.totalTokensUsed, equals(300));
          expect(manager.totalTokensUsed, equals(300));
        },
      );

      test('disposed manager no longer receives token callbacks (#888)',
          () async {
        llmService.mockInputTokens = 100;
        llmService.mockOutputTokens = 200;

        await manager.initialize();
        await manager.sendMessage('Hello').toList();
        expect(manager.totalTokensUsed, equals(300));

        manager.dispose();
        // Direct dispatch on the shared service (as _recordCompletion
        // would for a later call in this session) must not reach the
        // disposed manager.
        llmService.dispatchTokenUsage(
          100,
          200,
          'test-model',
          sessionId: 'test-session',
        );
        expect(manager.totalTokensUsed, equals(300));

        // Idempotent.
        manager.dispose();
      });

      test(
        'legacy failover marker is neither streamed nor persisted, and '
        'failover is signalled out of band (#1140)',
        () async {
          // Even if a stream still yields the old English control text,
          // it must not become answer content or a persisted message.
          llmService.streamChunks = [
            llmProviderFailoverMarker,
            'Backup answer',
          ];
          var failoverCallbacks = 0;
          manager.onProviderFailover = () => failoverCallbacks++;

          await manager.initialize();
          final streamed = await manager.sendMessage('Hello').toList();

          expect(streamed.join(), equals('Backup answer'));
          final persisted = manager.messages
              .where((m) => m.role == MessageRole.tutor)
              .map((m) => m.content)
              .join();
          expect(persisted, equals('Backup answer'));
          expect(persisted, isNot(contains('Primary provider failed')));
          expect(manager.providerFailoverOccurred, isTrue);
          expect(failoverCallbacks, equals(1));
        },
      );

      test('totalTokensUsed reflects actual counts from generateLessonPlan', () async {
        // generateLessonPlan uses the non-streaming chat() path.
        llmService.mockInputTokens = 500;
        llmService.mockOutputTokens = 300;

        await manager.generateLessonPlan(durationMinutes: 45);

        // 500 + 300 = 800, NOT response.length ~/ 4
        expect(manager.totalTokensUsed, equals(800));
      });

      test('an in-progress snapshot has no end time and keeps the status',
          () async {
        await manager.initialize();

        final checkpoint =
            manager.toSession(status: SessionStatus.inProgress);

        expect(checkpoint.status, SessionStatus.inProgress);
        expect(checkpoint.endTime, isNull);
        // The completed default is unchanged for endLesson.
        expect(manager.toSession().status, SessionStatus.completed);
        expect(manager.toSession().endTime, isNotNull);
      });

      test('encodes answered exercises for the checkpoint (#3495)', () async {
        await manager.initialize();
        await manager.sendMessage('Hello').toList();
        manager.transitionToExercise();
        await manager.sendMessage('2x = 4').toList();
        expect(manager.evaluatedExercises, hasLength(1));

        final encoded =
            jsonDecode(manager.toSession().evaluatedExercisesJson) as List;

        expect(encoded, hasLength(1));
        expect(encoded.single['studentAnswer'], '2x = 4');
      });

      test('restoreEvaluatedExercises replaces the in-memory list', () async {
        await manager.initialize();
        final restored = manager.evaluatedExercises.length;
        manager.restoreEvaluatedExercises([
          EvaluatedExercise(
            questionText: 'Restored question',
            studentAnswer: 'Restored answer',
            result: const EvaluationResult(score: 0.9, explanation: 'ok'),
            evaluatedAt: DateTime(2026, 12, 19, 8),
          ),
        ]);

        expect(restored, 0);
        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.single.questionText,
            'Restored question');
        expect(manager.toSession().evaluatedExercisesJson, contains('Restored question'));
      });
    });

    group('clearMessages', () {
      test('removes all messages', () async {
        await manager.initialize();

        await manager.sendMessage('Hello').toList();
        expect(manager.messages.length, equals(2));

        final result = await manager.clearMessages();
        expect(result.isSuccess, isTrue);
        expect(manager.messages, isEmpty);
      });

      test('a cleared pending exercise is not graded on the next chat '
          'message (#3756)', () async {
        await manager.initialize();

        // Tutor poses an exercise: the question becomes the pending one.
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver.scriptStudent(
          decided(ConversationIntent.exerciseRequest),
        );
        await manager.sendMessage('give me an exercise').toList();
        expect(manager.phase, equals(ConversationPhase.exercise));

        // A wrong answer moves to feedback with the question still pending.
        llmService.streamResponse = 'Not quite - try again.';
        await manager.sendMessage('wrong').toList();
        expect(manager.phase, equals(ConversationPhase.feedback));
        expect(
          manager.capturedExerciseQuestion,
          equals('Solve: what is 2 + 2?'),
        );
        expect(manager.consecutiveIncorrectCount, equals(1));
        final exerciseCountBefore = manager.exerciseCount;
        final evaluatedBefore = manager.evaluatedExercises.length;
        final evaluatorCallsBefore = exerciseEvaluator.recordedQuestions.length;
        expect(evaluatedBefore, equals(1));

        final result = await manager.clearMessages();
        expect(result.isSuccess, isTrue);

        // The next message is plain chat, not an answer to the erased
        // question: nothing is evaluated and the session totals stay put.
        llmService.streamResponse = 'Fresh start: what shall we learn?';
        await manager.sendMessage('hello').toList();

        expect(manager.evaluatedExercises, hasLength(evaluatedBefore));
        expect(manager.exerciseCount, equals(exerciseCountBefore));
        expect(
          exerciseEvaluator.recordedQuestions,
          hasLength(evaluatorCallsBefore),
        );
        expect(manager.capturedExerciseQuestion, equals(''));
        expect(manager.consecutiveIncorrectCount, equals(0));
        expect(manager.phase, equals(ConversationPhase.teaching));
      });
    });

    group('clock injection', () {
      test('uses injected clock for sessionStartTime', () {
        final fixedNow = DateTime(2024, 1, 15, 10, 30);
        final fixedClock = FixedClock(fixedNow);

        final m = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'clock-test',
          studentId: 's1',
          topicTitle: 'Test',
          subjectId: 'test',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          clock: fixedClock,
          localeName: 'en',
        );

        expect(m.sessionStartTime, equals(fixedNow));
      });
    });

    group('exercise request intent detection', () {
      setUp(() async {
        await manager.initialize();
      });

      test('transitions to exercise when the LLM decides the student requests practice', () async {
        await manager.sendMessage('Hello').toList();
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('I need practice problems').toList();
        expect(manager.phase, equals(ConversationPhase.exercise));
      });

      test('a mention of exercises without a request does not transition', () async {
        await manager.sendMessage('Hello').toList();
        // The model decides this is talk ABOUT exercises, not a request.
        await manager.sendMessage('I have a question about quiz formats').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('transitions from adaptiveReview to teaching when student indicates understanding', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.adaptiveReview;
        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('I understand now').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test(
          're-entering adaptiveReview starts a full 3-exchange budget (#2191)',
          () async {
        await manager.sendMessage('Hello').toList();

        // Two wrong answers build a streak of 2 and enter adaptive review.
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        await manager.sendMessage('ok').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        await manager.sendMessage('ok').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));

        // Two exchanges used, then an exercise request leaves the review
        // without consuming the budget (the leftover is 2).
        await manager.sendMessage('tell me more').toList();
        // Master's structured intent decision (#3471) replaces the old
        // keyword detection this test was written against.
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('Give me an exercise').toList();
        expect(manager.phase, equals(ConversationPhase.exercise));

        // Re-enter the review from feedback after two more wrong answers.
        // The exercise-request reply posed a question (#3471 capture), so the
        // first feedback turn is an understanding signal that clears the
        // pending question before the streak rebuilds, mirroring the
        // first-entry sequence above.
        await manager.sendMessage('wrong').toList();
        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('ok').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        await manager.sendMessage('ok').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));

        // The first review message must not be forced back to teaching by a
        // stale counter; the full budget is available again.
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('stays in adaptiveReview when student does not indicate understanding', () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.adaptiveReview;
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));
      });

      test('transitionToTeaching explicitly sets phase to teaching', () async {
        manager.phase = ConversationPhase.adaptiveReview;
        manager.transitionToTeaching();
        expect(manager.phase, equals(ConversationPhase.teaching));
      });
    });

    group('consecutive incorrect feedback transition', () {
      setUp(() async {
        await manager.initialize();
      });

      test('transitions to adaptiveReview when consecutiveIncorrect >= 2 stays in adaptiveReview until understanding', () async {
        await manager.sendMessage('Hello').toList();

        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        expect(manager.phase, equals(ConversationPhase.feedback));

        await manager.sendMessage('ok').toList();

        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        expect(manager.phase, equals(ConversationPhase.feedback));

        await manager.sendMessage('ok').toList();

        // Stays in adaptiveReview after feedback transition
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));

        // Transitions to teaching on understanding
        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('I understand now').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('adaptiveReview overridden by exercise request intent when consecutiveIncorrect >= 2', () async {
        await manager.sendMessage('Hello').toList();

        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();

        await manager.sendMessage('ok').toList();

        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();

        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('I need practice').toList();

        expect(manager.phase, equals(ConversationPhase.exercise));
      });
    });

    group('confusion detection directive', () {
      setUp(() async {
        await manager.initialize();
      });

      test('injects confusion directive into system prompt after 2 consecutive incorrect',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        // Two incorrect answers → _consecutiveIncorrect == 2
        await manager.sendMessage('wrong').toList();
        await manager.sendMessage('ok').toList(); // transitions to adaptiveReview
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();

        expect(manager.consecutiveIncorrectCount, equals(2));

        // Next sendMessage should include confusion directive in the prompt
        manager.phase = ConversationPhase.teaching;
        intentResolver.scriptStudent(decided(ConversationIntent.confusion));
        await manager.sendMessage("I don't get it").toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('STUDENT CONFUSION DETECTED'));
        expect(llmService.lastSystemPrompt!, contains('Switch explanation modality'));
      });

      test('does not inject confusion directive when no confusion history',
          () async {
        await manager.sendMessage('Hello').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, isNot(contains('STUDENT CONFUSION DETECTED')));
      });

      test('injects confusion directive via repeated free-text confusion signals',
          () async {
        await manager.sendMessage('Hello').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));

        // First confusion signal → count = 1, directive not yet fired (needs >= 2)
        intentResolver.scriptStudent(decided(ConversationIntent.confusion));
        await manager.sendMessage("I don't get it").toList();
        expect(manager.confusionSignalCount, equals(1));
        expect(llmService.lastSystemPrompt!, isNot(contains('STUDENT CONFUSION DETECTED')));

        // Second confusion signal → count = 2, directive fires
        intentResolver.scriptStudent(decided(ConversationIntent.confusion));
        await manager.sendMessage("I'm confused").toList();
        expect(manager.confusionSignalCount, equals(2));

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('STUDENT CONFUSION DETECTED'));
        expect(llmService.lastSystemPrompt!, contains('Switch explanation modality'));
      });

      test('resets confusion signal when student indicates understanding',
          () async {
        await manager.sendMessage('Hello').toList();

        // Accumulate two confusion signals
        intentResolver.scriptStudent(decided(ConversationIntent.confusion));
        await manager.sendMessage("I don't get it").toList();
        intentResolver.scriptStudent(decided(ConversationIntent.confusion));
        await manager.sendMessage("I'm confused").toList();
        expect(manager.confusionSignalCount, equals(2));
        expect(llmService.lastSystemPrompt!, contains('STUDENT CONFUSION DETECTED'));

        // Understanding marker resets the signal and clears the directive
        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('I understand now').toList();
        expect(manager.confusionSignalCount, equals(0));
        expect(llmService.lastSystemPrompt!, isNot(contains('STUDENT CONFUSION DETECTED')));
      });
    });

    group('explicit pacing feedback', () {
      setUp(() async {
        await manager.initialize();
      });

      test('slows the lesson down when the student says it is too fast',
          () async {
        await manager.sendMessage('Hello').toList();
        expect(manager.adaptivePace, equals(1.0));

        intentResolver.scriptStudent(decided(ConversationIntent.paceSlower));
        await manager.sendMessage('This is too fast, please slow down').toList();

        expect(manager.adaptivePace, lessThan(0.8));
        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('STUDENT PACING FEEDBACK'));
        expect(llmService.lastSystemPrompt!, contains('slow down'));
      });

      test('speeds the lesson up when the student says it is too slow',
          () async {
        await manager.sendMessage('Hello').toList();

        intentResolver.scriptStudent(decided(ConversationIntent.paceFaster));
        await manager.sendMessage('This is too slow, can we go faster?').toList();

        expect(manager.adaptivePace, greaterThan(1.2));
        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('STUDENT PACING FEEDBACK'));
        expect(llmService.lastSystemPrompt!, contains('move faster'));
      });

      test('honours pacing feedback even when pace is clamped at the floor',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.adaptivePace = 0.5;

        intentResolver.scriptStudent(decided(ConversationIntent.paceSlower));
        await manager.sendMessage('Please slow down').toList();

        expect(manager.adaptivePace, equals(0.5));
        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('STUDENT PACING FEEDBACK'));
      });

      test('pacing directive is transient and the adjusted pace persists',
          () async {
        await manager.sendMessage('Hello').toList();
        intentResolver.scriptStudent(decided(ConversationIntent.paceSlower));
        await manager.sendMessage('This is too fast').toList();
        expect(llmService.lastSystemPrompt!, contains('STUDENT PACING FEEDBACK'));

        await manager.sendMessage('Tell me more about fractions').toList();

        expect(
          llmService.lastSystemPrompt!,
          isNot(contains('STUDENT PACING FEEDBACK')),
        );
        // The directive is one-turn, but the numeric pace adjustment persists.
        expect(manager.adaptivePace, lessThan(0.8));
      });

      test('detects localized pacing feedback', () async {
        // Intent is decided by the LLM tool call, not a per-locale keyword
        // table, so a Spanish student asking to slow down is recognised
        // without an English phrase.
        manager.localeName = 'es';
        await manager.sendMessage('Hola').toList();

        intentResolver.scriptStudent(decided(ConversationIntent.paceSlower));
        await manager.sendMessage('Esto es demasiado rápido, más despacio').toList();

        expect(manager.adaptivePace, lessThan(0.8));
        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('STUDENT PACING FEEDBACK'));
      });
    });

    group('mastery context injection', () {
      setUp(() async {
        await manager.initialize();
      });

      test('injects masteryContext into the lesson system prompt', () async {
        await manager.sendMessage('Hello').toList();
        manager.masteryContext = 'Student mastery context (weak areas to watch): - topic-fractions: accuracy 40%, 3 attempts';

        await manager.sendMessage('Tell me more').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('Student mastery context'));
        expect(llmService.lastSystemPrompt!, contains('topic-fractions'));
      });

      test('omits mastery context when unset', () async {
        await manager.sendMessage('Hello').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(
          llmService.lastSystemPrompt!,
          isNot(contains('Student mastery context')),
        );
      });
    });

    group('lesson plan context injection', () {
      setUp(() async {
        await manager.initialize();
      });

      test('injects lessonPlanContext into the tutor system prompt', () async {
        await manager.sendMessage('Hello').toList();
        manager.lessonPlanContext =
            'Current lesson plan:\n- Type: example\n  Section: Worked Example';

        await manager.sendMessage('Show me the example from my lesson').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(llmService.lastSystemPrompt!, contains('Current lesson plan'));
        expect(llmService.lastSystemPrompt!, contains('Type: example'));
        expect(llmService.lastSystemPrompt!, contains('Section: Worked Example'));
      });

      test('omits lesson-plan context when unset', () async {
        await manager.sendMessage('Hello').toList();

        expect(llmService.lastSystemPrompt, isNotNull);
        expect(
          llmService.lastSystemPrompt!,
          isNot(contains('Current lesson plan')),
        );
      });
    });

    group('adaptive streaming chunks', () {
      setUp(() async {
        await manager.initialize();
      });

      test('yields 2 chunks with fast adaptive pace (1.5)', () async {
        manager.adaptivePace = 1.5;
        final chunks = await manager.sendMessage('Hello').toList();
        expect(chunks.length, equals(2));
        expect(chunks[0], equals('Mock tutor'));
        expect(chunks[1], equals(' response'));
      });

      test('yields 4 chunks with default adaptive pace (1.0)', () async {
        final chunks = await manager.sendMessage('Hello').toList();
        expect(chunks.length, equals(4));
        expect(chunks[0], equals('Mock '));
        expect(chunks[1], equals('tutor'));
        expect(chunks[2], equals(' resp'));
        expect(chunks[3], equals('onse'));
      });

      test('yields 7 chunks with slow adaptive pace (0.5)', () async {
        manager.adaptivePace = 0.5;
        final chunks = await manager.sendMessage('Hello').toList();
        expect(chunks.length, equals(7));
        expect(chunks[0], equals('Moc'));
        expect(chunks[1], equals('k t'));
        expect(chunks[2], equals('uto'));
        expect(chunks[3], equals('r r'));
        expect(chunks[4], equals('esp'));
        expect(chunks[5], equals('ons'));
        expect(chunks[6], equals('e'));
      });
    });

    group('persistence repo integration', () {
      test('handles repo failure gracefully on initialize', () async {
        final failingRepo = FakeConversationRepo();
        final m = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'fail-session',
          studentId: 'student-123',
          topicTitle: 'Test',
          subjectId: 'test',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          persistenceRepo: failingRepo,
          localeName: 'en',
        );

        await m.initialize();

        expect(m.messages, isEmpty);
        expect(m.phase, equals(ConversationPhase.greeting));
      });

      test('loads persisted messages on initialize when repo is provided', () async {
        final persistedMessages = [
          ConversationMessage(
            id: 'p1',
            sessionId: 'persist-session',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Welcome back!',
            timestamp: DateTime(2024, 1, 1),
          ),
          ConversationMessage(
            id: 'p2',
            sessionId: 'persist-session',
            role: MessageRole.student,
            type: MessageType.text,
            content: 'Hello again!',
            timestamp: DateTime(2024, 1, 1, 0, 1),
          ),
        ];

        final persistRepo = FakeConversationRepo();
        for (final msg in persistedMessages) {
          await persistRepo.saveMessage(msg);
        }

        final m = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'persist-session',
          studentId: 'student-123',
          topicTitle: 'Test',
          subjectId: 'test',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          persistenceRepo: persistRepo,
          localeName: 'en',
        );

        await m.initialize();

        expect(m.messages.length, equals(2));
        expect(m.messages[0].content, equals('Welcome back!'));
        expect(m.messages[1].content, equals('Hello again!'));
      });

      ConversationManager persistedManager(FakeConversationRepo repo) =>
          ConversationManager(
            llmService: llmService,
            modelId: 'test-model',
            sessionId: 'persist-session',
            studentId: 'student-123',
            topicTitle: 'Test',
            subjectId: 'test',
            topicId: 't1',
            exerciseEvaluator: exerciseEvaluator,
            persistenceRepo: repo,
            localeName: 'en',
            intentResolver: intentResolver,
          );

      test('clearMessages deletes the persisted session messages (#2190)',
          () async {
        final repo = FakeConversationRepo();
        final m = persistedManager(repo);
        await m.initialize();
        await m.sendMessage('Hello').toList();
        expect(repo.savedMessages, isNotEmpty);

        final result = await m.clearMessages();

        expect(result.isSuccess, isTrue);
        expect(repo.deletedSessionIds, equals(['persist-session']));
        // Hive no longer holds the transcript a reload would bring back.
        expect(repo.savedMessages, isEmpty);
        expect(m.messages, isEmpty);
      });

      test('clearMessages keeps the transcript when the delete fails (#2190)',
          () async {
        final repo = FakeConversationRepo()..failDelete = true;
        final m = persistedManager(repo);
        await m.initialize();
        await m.sendMessage('Hello').toList();
        final messagesBefore = m.messages.length;

        final result = await m.clearMessages();

        expect(result.isFailure, isTrue);
        // Not half-cleared: memory still matches what is on disk.
        expect(m.messages, hasLength(messagesBefore));
      });

      test(
          'retry after a failed stream neither re-persists the message nor '
          're-evaluates the exercise answer (#2251)', () async {
        final repo = FakeConversationRepo();
        final m = persistedManager(repo);
        await m.initialize();

        // Tutor poses an exercise, so the next student turn is graded.
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await m.sendMessage('give me an exercise').toList();
        expect(m.phase, equals(ConversationPhase.exercise));

        // The answer is persisted and evaluated, then the reply stream fails.
        llmService.shouldThrowStream = true;
        await expectLater(
          m.sendMessage('correct').toList(),
          throwsA(isA<Exception>()),
        );
        int studentRows() => repo.savedMessages
            .where((msg) =>
                msg.role == MessageRole.student && msg.content == 'correct')
            .length;
        expect(studentRows(), equals(1));
        expect(m.evaluatedExercises, hasLength(1));
        expect(m.exerciseCount, equals(1));

        // Retry: only the reply is regenerated.
        llmService.shouldThrowStream = false;
        llmService.streamResponse = 'Great job!';
        await m.sendMessage('correct').toList();

        expect(studentRows(), equals(1));
        expect(
          m.messages
              .where((msg) =>
                  msg.role == MessageRole.student && msg.content == 'correct')
              .length,
          equals(1),
        );
        expect(m.evaluatedExercises, hasLength(1));
        expect(m.exerciseCount, equals(1));
        // The retry does not re-enter the pending exercise: the failed
        // attempt already graded this answer and left the tutor in feedback.
        expect(m.phase, equals(ConversationPhase.feedback));
      });

      test(
          'an image turn between a failed answer and its retry keeps the '
          'retry markers (#2251)', () async {
        final repo = FakeConversationRepo();
        final m = persistedManager(repo);
        await m.initialize();

        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await m.sendMessage('give me an exercise').toList();
        expect(m.phase, equals(ConversationPhase.exercise));

        llmService.shouldThrowStream = true;
        await expectLater(
          m.sendMessage('correct').toList(),
          throwsA(isA<Exception>()),
        );
        int studentRows() => repo.savedMessages
            .where((msg) =>
                msg.role == MessageRole.student && msg.content == 'correct')
            .length;
        expect(studentRows(), equals(1));
        expect(m.exerciseCount, equals(1));

        // A successful image turn is not the failed text turn and does not
        // complete it: it must not discard the retry marker, or the retry
        // below re-persists the message and re-grades the answer.
        llmService.shouldThrowStream = false;
        llmService.streamResponse = 'I can see your work!';
        await m.processImage(_jpegPayload).toList();

        // Retry: only the reply is regenerated.
        llmService.streamResponse = 'Great job!';
        await m.sendMessage('correct').toList();

        expect(studentRows(), equals(1));
        expect(m.exerciseCount, equals(1));
      });

      test(
          'a completed turn clears the retry markers: sending the same '
          'message again is a new turn (#2251)', () async {
        final repo = FakeConversationRepo();
        final m = persistedManager(repo);
        await m.initialize();

        await m.sendMessage('Hello').toList();
        await m.sendMessage('Hello').toList();

        expect(
          repo.savedMessages.where((msg) =>
              msg.role == MessageRole.student && msg.content == 'Hello'),
          hasLength(2),
        );
        expect(
          m.messages
              .where((msg) =>
                  msg.role == MessageRole.student && msg.content == 'Hello')
              .length,
          equals(2),
        );
      });
    });

    group('processImage', () {
      setUp(() async {
        await manager.initialize();
      });

      test('processes image and adds messages', () async {
        final chunks = await manager.processImage(_jpegPayload).toList();

        expect(chunks.isNotEmpty, isTrue);
        expect(manager.messages.length, equals(2));
        // The persisted turn is exactly the outbound text, not a placeholder.
        expect(manager.messages[0].content, contains('submitted handwritten work'));
      });

      test('sends exactly one user message to the LLM for an image turn (#2252)', () async {
        await manager.processImage(_jpegPayload).toList();

        final history = llmService.lastStreamHistory ?? const [];
        final userInHistory =
            history.where((m) => m['role'] == 'user').length;
        final asMessage = llmService.lastStreamMessage != null ? 1 : 0;
        expect(userInHistory + asMessage, equals(1));
        expect(llmService.lastStreamMessage, contains('submitted handwritten work'));
      });

      test('transitions to teaching when image is submitted during greeting', () async {
        expect(manager.phase, equals(ConversationPhase.greeting));

        await manager.processImage(_jpegPayload).toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('throws when LLM stream fails during processImage', () async {
        llmService.shouldThrowStream = true;

        expect(
          () => manager.processImage(_jpegPayload).toList(),
          throwsA(isA<Exception>()),
        );
      });

      test(
          'an image answer to a folded tutor-posed exercise is still recorded '
          '(#2099, #3471)', () async {
        // The text reply poses an exercise; with the fold it is judged on the
        // next turn, which here is the image turn.
        llmService.streamResponse = "Let's practice: what is 2 + 2?";
        await manager.sendMessage('Teach me fractions').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));

        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.processImage(_jpegPayload).toList();

        // The folded judgement ran on the image turn and captured the
        // pending question before the image was routed as an answer.
        expect(intentResolver.previousTutorReplies.last,
            equals("Let's practice: what is 2 + 2?"));
        // No vision service in this test: the answer is still recorded as
        // unevaluable instead of vanishing.
        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.single.questionText,
            equals("Let's practice: what is 2 + 2?"));
        expect(manager.evaluatedExercises.single.evaluable, isFalse);
        expect(manager.phase, equals(ConversationPhase.feedback));
      });

      test(
          'preserves partial content but surfaces the failure when image '
          'stream fails mid-reply', () async {
        llmService.streamChunks = ['Partial image reply'];
        llmService.shouldThrowAfterChunks = true;

        // Partial content is preserved in memory, but the failure still
        // surfaces: a failed turn must never look like a successful
        // completion (failure-as-empty).
        await expectLater(
          manager.processImage(_jpegPayload).toList(),
          throwsA(isA<Exception>()),
        );
        expect(
          manager.messages.map((m) => m.content).join(),
          contains('Partial image reply'),
        );
      });

      test('attributes image-analysis tokens under the tutor task type', () async {
        // processImage is visual tutoring; its chatStream call must pass a
        // feature that classifies as LlmTaskType.tutor (Vision Next-Term §0:
        // students steer where tokens go), not the 'general' default that
        // leaks into the 'unknown' bucket.
        await manager.processImage(_jpegPayload).toList();

        expect(llmService.lastFeature, isNotNull);
        expect(llmService.lastFeature, contains('teaching'));
        expect(llmService.lastFeature, isNot('general'));
        expect(
          LlmTaskType.fromFeature(llmService.lastFeature!),
          equals(LlmTaskType.tutor),
        );
      });

      test('sends the image as image data, not embedded in the prompt text',
          () async {
        await manager.processImage(_jpegPayload).toList();

        expect(
          llmService.lastImageDataUrl,
          'data:image/jpeg;base64,$_jpegPayload',
          reason: 'the pixel payload must travel as a multimodal part (#2427)',
        );
        expect(
          llmService.lastStreamMessage,
          isNot(contains(_jpegPayload)),
          reason: 'the text prompt must not carry the raw base64 blob',
        );
      });

      test('rejects invalid base64 before recording or sending an image', () async {
        final before = manager.messages.length;
        await expectLater(
          manager.processImage('!invalid!').toList(),
          throwsFormatException,
        );
        expect(llmService.lastImageDataUrl, isNull);
        expect(manager.messages, hasLength(before));
      });

      test('declares png for a PNG drawing payload (#3311)', () async {
        // The drawing canvas encodes PNG (drawing_capture.dart); the declared
        // media type must follow the bytes instead of hardcoding JPEG.
        final png = base64Encode(const [
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
          0x00, 0x00, 0x00, 0x0D,
        ]);

        await manager.processImage(png).toList();

        expect(llmService.lastImageDataUrl, 'data:image/png;base64,$png');
      });

      test('declares jpeg for a JPEG photo payload (#3311)', () async {
        final jpeg = base64Encode(const [
          0xFF, 0xD8, 0xFF, 0xE0, //
          0x00, 0x10, 0x4A, 0x46,
        ]);

        await manager.processImage(jpeg).toList();

        expect(llmService.lastImageDataUrl, 'data:image/jpeg;base64,$jpeg');
      });

      test('an explicit media type wins over sniffing (#3311)', () async {
        final png = base64Encode(const [
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        ]);

        await manager.processImage(png, mediaType: 'image/png').toList();

        expect(llmService.lastImageDataUrl, 'data:image/png;base64,$png');
      });

      test(
          'records an evaluated exercise when an image answers a pending '
          'exercise (#2099)', () async {
        final imageManager = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'image-exercise-session',
          studentId: 'student-123',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          topicId: 'topic-1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          visionInterpretationService: fakeVisionService('x = 5'),
        );
        await imageManager.initialize();
        imageManager.phase = ConversationPhase.exercise;

        // Valid base64 image payload.
        await imageManager.processImage('ZmFrZQ==').toList();

        expect(imageManager.evaluatedExercises, hasLength(1));
        final exercise = imageManager.evaluatedExercises.single;
        // The OCR text is what gets graded, not the raw image payload.
        expect(exercise.studentAnswer, equals('x = 5'));
        expect(exercise.evaluable, isTrue);
        expect(imageManager.lastEvaluationResult, isNotNull);
        expect(imageManager.phase, equals(ConversationPhase.feedback));
      });

      test(
          'records an unreadable image answer as unevaluable instead of '
          'fabricating a grade', () async {
        final imageManager = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'image-exercise-session',
          studentId: 'student-123',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          topicId: 'topic-1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          // Empty OCR text: the vision service reports "no text recognized".
          visionInterpretationService: fakeVisionService(''),
        );
        await imageManager.initialize();
        imageManager.phase = ConversationPhase.exercise;

        await imageManager.processImage('ZmFrZQ==').toList();

        expect(imageManager.evaluatedExercises, hasLength(1));
        final exercise = imageManager.evaluatedExercises.single;
        expect(exercise.evaluable, isFalse);
        expect(exercise.result.score, equals(0.5));
      });
    });

    group('evaluation result with partialCredit and conceptBreakdown', () {
      test('includes partialCredit and conceptBreakdown in system message', () async {
        final richEvaluator = RichResultEvaluator();
        final m = ConversationManager(
          llmService: llmService,
          modelId: 'test-model',
          sessionId: 'eval-detail-session',
          studentId: 'student-123',
          topicTitle: 'Test',
          subjectId: 'test',
          topicId: 't1',
          exerciseEvaluator: richEvaluator,
          localeName: 'en',
        );
        await m.initialize();
        await m.sendMessage('Hello').toList();

        m.phase = ConversationPhase.exercise;
        await m.sendMessage('anything').toList();

        expect(m.lastEvaluationResult, isNotNull);
        expect(m.lastEvaluationResult!.partialCredit, equals(0.5));
        expect(m.lastEvaluationResult!.conceptBreakdown, isNotNull);
        expect(m.lastEvaluationResult!.conceptBreakdown!.length, equals(2));

        final systemMsgs = m.messages.where((msg) => msg.role == MessageRole.system);
        expect(systemMsgs.isNotEmpty, isTrue);
        final evalMsg = systemMsgs.first;
        expect(evalMsg.content, contains('partialCredit'));
        expect(evalMsg.content, contains('conceptBreakdown'));
      });
    });

    group('agentLoop tool-calling', () {
      test('usesAgentLoop is true when an AgentLoop is provided', () {
        final llm = _ToolCallFakeLlmService([]);
        final loop = AgentLoop(
          llmService: llm,
          modelId: 'test-model',
          toolRegistry: ToolRegistry()..register(_ExplainDifferentlyFakeTool()),
        );
        final m = ConversationManager(
          llmService: llm,
          modelId: 'test-model',
          sessionId: 'agent-session',
          studentId: 'student-123',
          topicTitle: 'Fractions',
          subjectId: 'math',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          agentLoop: loop,
        );

        expect(m.usesAgentLoop, isTrue);
      });

      test('routes teaching turns through AgentLoop so tools are invoked', () async {
        // Scripted LLM output: a preamble, then a TOOL_CALL marker, then (after
        // the tool executes) a follow-up reply. This exercises the full
        // think→act→observe loop during a live teaching turn.
        final llm = _ToolCallFakeLlmService([
          'Let me think.\nTOOL_CALL: explain_differently\nARGUMENTS: {"concept": "fractions"}',
          'Imagine fractions as slices of a pizza, like cutting a pie.',
        ]);
        final tool = _ExplainDifferentlyFakeTool();
        final loop = AgentLoop(
          llmService: llm,
          modelId: 'test-model',
          toolRegistry: ToolRegistry()..register(tool),
        );

        final m = ConversationManager(
          llmService: llm,
          modelId: 'test-model',
          sessionId: 'agent-turn-session',
          studentId: 'student-123',
          topicTitle: 'Fractions',
          subjectId: 'math',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          agentLoop: loop,
          intentResolver: intentResolver,
        );
        await m.initialize();

        final responses = <String>[];
        await for (final chunk in m.sendMessage('I do not understand fractions.')) {
          responses.add(chunk);
        }

        // The registered teaching tool was actually invoked by the AgentLoop.
        expect(tool.invoked, isTrue);
        expect(tool.capturedArgs['concept'], equals('fractions'));

        // Multiple LLM turns ran (think → act → observe), and the tool result
        // was fed back to the LLM as the next message.
        expect(llm.messageCalls.length, greaterThan(1));
        expect(llm.messageCalls[0], equals('I do not understand fractions.'));
        expect(llm.messageCalls[1], contains('Tool result for explain_different'));

        // Tool-call syntax is never surfaced to the student.
        expect(responses.any((c) => c.contains('TOOL_CALL')), isFalse);
        expect(responses.any((c) => c.contains('ARGUMENTS')), isFalse);
        expect(responses.any((c) => c.contains('explain_differently')), isFalse);

        // The human-readable preamble and the post-tool reply are both yielded.
        expect(responses.join(), contains('Let me think.'));
        expect(responses.join(), contains('Imagine fractions as slices of a pizza'));

        // The tool result is recorded as a system message for subsequent turns.
        final systemMsgs = m.messages.where((msg) => msg.role == MessageRole.system);
        expect(systemMsgs, isNotEmpty);
        expect(systemMsgs.last.content, contains('explain_different'));
        expect(systemMsgs.last.content, contains('Imagine'));
      });

      test('falls back to direct chatStream when no AgentLoop is wired', () async {
        expect(manager.usesAgentLoop, isFalse);

        final responses = await manager.sendMessage('Hello').toList();
        expect(responses.join(), contains('Mock tutor response'));

        // With the fallback path, the raw chatStream (not the AgentLoop)
        // handles the turn — confirmed by the FakeLlmService capturing the call.
        expect(llmService.lastFeature, equals('teaching'));
      });
    });

    group('current user message sent to LLM exactly once (#861)', () {
      int occurrencesInRenderedRequest(String text) {
        final inHistory = (llmService.lastStreamHistory ?? const [])
            .where((m) => m['content'] == text)
            .length;
        final asMessage = llmService.lastStreamMessage == text ? 1 : 0;
        return inHistory + asMessage;
      }

      test('direct chatStream path sends the student message once', () async {
        await manager.initialize();

        await manager.sendMessage('unique-duplication-probe-861').toList();

        expect(llmService.lastStreamMessage,
            equals('unique-duplication-probe-861'));
        expect(occurrencesInRenderedRequest('unique-duplication-probe-861'),
            equals(1));
        // The message is still persisted exactly once in visible history.
        expect(
          manager.messages
              .where((m) => m.content == 'unique-duplication-probe-861')
              .length,
          equals(1),
        );
      });

      test('direct chatStream path dedupes a repeated identical message',
          () async {
        await manager.initialize();

        await manager.sendMessage('same text twice').toList();
        await manager.sendMessage('same text twice').toList();

        // Second request: the earlier identical turn stays in history,
        // the current one appears only as `message`.
        expect(occurrencesInRenderedRequest('same text twice'), equals(2));
        expect(llmService.lastStreamMessage, equals('same text twice'));
        expect(
          (llmService.lastStreamHistory ?? const [])
              .where((m) => m['content'] == 'same text twice')
              .length,
          equals(1),
        );
      });

      test('AgentLoop path sends the student message once', () async {
        final llm = _ToolCallFakeLlmService(['Tutor reply.']);
        final loop = AgentLoop(
          llmService: llm,
          modelId: 'test-model',
          toolRegistry: ToolRegistry(),
        );
        final m = ConversationManager(
          llmService: llm,
          modelId: 'test-model',
          sessionId: 'dup-agent-session',
          studentId: 'student-123',
          topicTitle: 'Fractions',
          subjectId: 'math',
          topicId: 't1',
          exerciseEvaluator: exerciseEvaluator,
          localeName: 'en',
          agentLoop: loop,
          intentResolver: intentResolver,
        );
        await m.initialize();

        await m.sendMessage('unique-agent-probe-861').toList();

        expect(llm.messageCalls, equals(['unique-agent-probe-861']));
        expect(llm.historyCalls, hasLength(1));
        expect(
          llm.historyCalls.first
              .where((h) => h['content'] == 'unique-agent-probe-861'),
          isEmpty,
        );
      });
    });

    group('tutor-posed inline exercises (#1007)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('grades the answer to a tutor-posed exercise without a keyword',
          () async {
        llmService.streamResponse = "Let's practice: what is 2 + 2?";

        await manager.sendMessage('Teach me fractions about halves').toList();

        // The pose judgement is folded into the NEXT turn's single intent
        // call (#3471), so the phase flips when the student answers.
        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));
        expect(manager.exerciseCount, equals(0));
        expect(intentResolver.studentCallCount, equals(1));

        llmService.streamResponse = 'Great job, that is right!';
        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('correct').toList();

        // One intent call for the turn, and it judged the previous reply.
        expect(intentResolver.studentCallCount, equals(2));
        expect(intentResolver.previousTutorReplies.last,
            equals("Let's practice: what is 2 + 2?"));
        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(1));
        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.single.questionText,
            equals("Let's practice: what is 2 + 2?"));
        expect(manager.evaluatedExercises.single.studentAnswer,
            equals('correct'));
        expect(manager.evaluatedExercises.single.evaluable, isTrue);
        // Lesson-end mastery write-through is gated on questionsAsked > 0.
        expect(manager.toSession().questionsAsked, equals(1));
        expect(manager.phase, equals(ConversationPhase.feedback));
      });

      test('chains a second tutor-posed exercise after feedback', () async {
        llmService.streamResponse = "Let's practice: what is 2 + 2?";
        await manager.sendMessage('Teach me fractions').toList();

        llmService.streamResponse =
            'Now your turn: solve this exercise, what is 3 + 3?';
        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('correct').toList();

        expect(manager.exerciseCount, equals(1));

        // The feedback reply itself posed the next exercise; the following
        // turn's folded decision captures it before grading.
        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        llmService.streamResponse = 'Great job, that is right!';
        await manager.sendMessage('correct').toList();

        expect(manager.exerciseCount, equals(2));
        expect(manager.correctCount, equals(2));
        expect(manager.evaluatedExercises, hasLength(2));
        expect(manager.evaluatedExercises.last.questionText,
            equals('Now your turn: solve this exercise, what is 3 + 3?'));
      });

      test('teaching prose mentioning practice does not pose an exercise',
          () async {
        llmService.streamResponse =
            'Fractions are parts of a whole. Practice helps you learn them.';

        await manager.sendMessage('Teach me fractions').toList();
        await manager.sendMessage('Interesting').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));
        expect(manager.exerciseCount, equals(0));
        // The prose was still handed to the model for judgement...
        expect(intentResolver.previousTutorReplies.last,
            equals('Fractions are parts of a whole. Practice helps you learn them.'));
        // ...which decided it was not a posed exercise.
        expect(manager.evaluatedExercises, isEmpty);
      });

      test(
          'a rhetorical practice mention with a question mark does not grade '
          'the next message as an exercise answer', () async {
        llmService.streamResponse =
            'Practice makes perfect – does that make sense?';

        await manager.sendMessage('Teach me fractions').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));

        // The LLM decides this is teaching prose, not a posed exercise.
        intentResolver.scriptStudent(ConversationIntentDecision.none);
        llmService.streamResponse = 'Glad it makes sense!';
        await manager.sendMessage('yes').toList();

        expect(manager.exerciseCount, equals(0));
        expect(manager.evaluatedExercises, isEmpty);
        expect(intentResolver.previousTutorReplies.last,
            equals('Practice makes perfect – does that make sense?'));
      });
    });

    group('exercise answers containing a keyword (#862)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('answer containing "practice" does not overwrite the exercise',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();
        expect(manager.capturedExerciseQuestion,
            equals('Solve: what is 2 + 2?'));

        llmService.streamResponse = 'Great job, well done!';
        await manager.sendMessage('correct, I practiced this before').toList();

        expect(manager.exerciseCount, equals(1));
        expect(manager.correctCount, equals(1));
        expect(manager.phase, equals(ConversationPhase.feedback));
        expect(manager.capturedExerciseQuestion,
            equals('Solve: what is 2 + 2?'));
        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.evaluatedExercises.single.questionText,
            equals('Solve: what is 2 + 2?'));
        expect(manager.evaluatedExercises.single.studentAnswer,
            equals('correct, I practiced this before'));
      });

      test('explicit exercise request from teaching still works', () async {
        llmService.streamResponse = 'Solve: what is 5 + 5?';

        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('I need practice problems').toList();

        expect(manager.phase, equals(ConversationPhase.exercise));
        expect(manager.capturedExerciseQuestion,
            equals('Solve: what is 5 + 5?'));
      });
    });

    group('LLM intent gates (no keyword matching, #2792)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('"I\'m not confused" does not raise the confusion signal',
          () async {
        await manager.sendMessage('Hello').toList();

        // The old keyword list matched "confused" inside the negation. The
        // LLM decides there is no confusion intent, so nothing may count.
        await manager.sendMessage("I'm not confused").toList();

        expect(manager.confusionSignalCount, equals(0));
      });

      test('"it isn\'t too fast" does not reduce the pace', () async {
        await manager.sendMessage('Hello').toList();
        final before = manager.adaptivePace;

        await manager.sendMessage("it isn't too fast").toList();

        expect(manager.adaptivePace, equals(before));
      });

      test('"I don\'t want a quiz right now" does not enter the exercise phase',
          () async {
        await manager.sendMessage('Hello').toList();

        await manager.sendMessage("I don't want a quiz right now").toList();

        expect(manager.phase, isNot(equals(ConversationPhase.exercise)));
        expect(manager.capturedExerciseQuestion, equals(''));
      });

      test('an ambiguous decision changes nothing', () async {
        await manager.sendMessage('Hello').toList();

        intentResolver.scriptStudent(
          const ConversationIntentDecision(
            <ConversationIntent>{},
            ambiguous: true,
          ),
        );
        await manager.sendMessage('hmm, maybe?').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.adaptivePace, equals(1.0));
        expect(manager.confusionSignalCount, equals(0));
      });

      test('intent resolution receives the pending exercise question',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        await manager.sendMessage('4').toList();

        expect(intentResolver.lastPendingExerciseQuestion,
            equals('Solve: what is 2 + 2?'));
      });
    });

    group('aborted exercise request (#1446)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('a stopped exercise request restores the pre-request phase',
          () async {
        llmService.streamChunks = ['Solve: what is 2 + 2?', ' More text.'];

        final done = Completer<void>();
        final subscription = manager.sendMessage('give me an exercise').listen(
          (_) => manager.requestStop(),
          onDone: done.complete,
        );
        await done.future.timeout(const Duration(seconds: 2));
        await subscription.cancel();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));
      });

      test('a stopped exercise request is not graded as the next answer',
          () async {
        llmService.streamChunks = ['Solve: what is 2 + 2?'];

        final done = Completer<void>();
        final subscription = manager.sendMessage('give me an exercise').listen(
          (_) => manager.requestStop(),
          onDone: done.complete,
        );
        await done.future.timeout(const Duration(seconds: 2));
        await subscription.cancel();

        await manager.sendMessage('Tell me about fractions').toList();

        expect(manager.exerciseCount, equals(0));
        expect(manager.evaluatedExercises, isEmpty);
        expect(exerciseEvaluator.recordedQuestions, isEmpty);
      });

      test('a failed exercise request restores the pre-request phase',
          () async {
        llmService.shouldThrowStream = true;

        await expectLater(
          manager.sendMessage('give me an exercise').toList(),
          throwsA(isA<Exception>()),
        );

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));

        llmService.shouldThrowStream = false;
        await manager.sendMessage('Tell me about fractions').toList();

        expect(manager.exerciseCount, equals(0));
        expect(manager.evaluatedExercises, isEmpty);
        expect(exerciseEvaluator.recordedQuestions, isEmpty);
      });
    });

    group('tutor-posed exercise detection (#1447)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('praise with an exercise keyword and a question mark does not pose an exercise',
          () async {
        llmService.streamResponse =
            'Nice work on that practice question! Ready for another?';

        await manager.sendMessage('Teach me fractions').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));
        expect(manager.exerciseCount, equals(0));
      });

      test('a sentence posing an exercise is still detected', () async {
        llmService.streamResponse = "Let's practice: what is 2 + 2?";
        await manager.sendMessage('Teach me fractions').toList();

        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('4').toList();

        expect(manager.capturedExerciseQuestion,
            equals("Let's practice: what is 2 + 2?"));
        expect(manager.exerciseCount, equals(1));
      });

      test('a tutor reply the LLM marks as posing an exercise enters the exercise phase', () async {
        llmService.streamResponse =
            'Here is one. Try this practice problem on fractions.';
        await manager.sendMessage('Teach me fractions').toList();

        intentResolver.scriptStudent(
            decided(ConversationIntent.posesExercise));
        await manager.sendMessage('ok').toList();

        expect(manager.phase, equals(ConversationPhase.feedback));
        expect(manager.capturedExerciseQuestion,
            equals('Here is one. Try this practice problem on fractions.'));
      });

      test('a pose marker inside a word does not count', () async {
        llmService.streamResponse = 'I resolved it. Practice helps.';

        await manager.sendMessage('Teach me fractions').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));
      });
    });

    group('failed tutor-reply classification defers one re-classification (#3473)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('grades the next answer when the deferred reply is confirmed as an exercise',
          () async {
        llmService.streamResponse = 'Solve this: what is 3 + 4?';

        await manager.sendMessage('Teach me fractions').toList();

        // The folded judgement fails: a failed resolution is not "no
        // exercise", so nothing is captured yet but the reply is kept.
        intentResolver.throwOnStudentMessage = true;
        await manager.sendMessage('hmm, not sure').toList();
        intentResolver.throwOnStudentMessage = false;

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(manager.capturedExerciseQuestion, equals(''));

        llmService.streamResponse = 'Go ahead and answer when ready.';
        intentResolver
            .scriptTutorReply(decided(ConversationIntent.posesExercise));
        await manager.sendMessage('7').toList();

        // The deferred reply was re-classified once and the answer graded
        // against it instead of silently dropping mastery.
        expect(
          intentResolver.tutorReplies
              .where((r) => r == 'Solve this: what is 3 + 4?'),
          hasLength(1),
        );
        expect(exerciseEvaluator.recordedQuestions,
            equals(['Solve this: what is 3 + 4?']));
        expect(manager.evaluatedExercises, hasLength(1));
      });

      test('drops the deferred reply after a second failure (bounded, never guessed)',
          () async {
        llmService.streamResponse = 'Solve this: what is 3 + 4?';

        await manager.sendMessage('Teach me fractions').toList();
        intentResolver.throwOnStudentMessage = true;
        await manager.sendMessage('hmm, not sure').toList();
        intentResolver.throwOnStudentMessage = false;

        // The one bounded retry also fails: the candidate is cleared and the
        // message is not graded.
        intentResolver.failTutorReplyTimes = 1;
        llmService.streamResponse = 'Take your time.';
        await manager.sendMessage('7').toList();

        expect(exerciseEvaluator.recordedQuestions, isEmpty);
        expect(manager.evaluatedExercises, isEmpty);
        expect(
          intentResolver.tutorReplies
              .where((r) => r == 'Solve this: what is 3 + 4?'),
          hasLength(1),
        );

        // No third attempt on later turns.
        await manager.sendMessage('Hello').toList();
        expect(
          intentResolver.tutorReplies
              .where((r) => r == 'Solve this: what is 3 + 4?'),
          hasLength(1),
        );
      });

      test('does not promote when the re-classification resolves to no exercise',
          () async {
        llmService.streamResponse = 'Solve this: what is 3 + 4?';

        await manager.sendMessage('Teach me fractions').toList();
        intentResolver.throwOnStudentMessage = true;
        await manager.sendMessage('hmm, not sure').toList();
        intentResolver.throwOnStudentMessage = false;

        intentResolver.scriptTutorReply(ConversationIntentDecision.none);
        await manager.sendMessage('7').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
        expect(exerciseEvaluator.recordedQuestions, isEmpty);
        expect(manager.evaluatedExercises, isEmpty);
      });
    });

    group('adaptive review pending exercise (#1451)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('an answer to a pending exercise is evaluated during adaptive review',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();
        exerciseEvaluator.recordedQuestions.clear();

        manager.phase = ConversationPhase.adaptiveReview;
        await manager.sendMessage('correct').toList();

        expect(exerciseEvaluator.recordedQuestions,
            equals(['Solve: what is 2 + 2?']));
        expect(manager.evaluatedExercises, hasLength(1));
        expect(manager.lastEvaluationResult, isNotNull);
      });

      test('a correct answer in adaptive review transitions to teaching',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        manager.phase = ConversationPhase.adaptiveReview;
        await manager.sendMessage('correct').toList();

        expect(manager.phase, equals(ConversationPhase.teaching));
      });

      test('an incorrect answer in adaptive review goes to feedback',
          () async {
        llmService.streamResponse = 'Solve: what is 2 + 2?';
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('give me an exercise').toList();

        manager.phase = ConversationPhase.adaptiveReview;
        await manager.sendMessage('wrong').toList();

        expect(manager.phase, equals(ConversationPhase.feedback));
      });
    });

    group('adaptive review exchange budget (#1452)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('re-entering adaptive review after an exercise override allows three exchanges',
          () async {
        await manager.sendMessage('Hello').toList();

        // Two wrong answers reach adaptive review through the feedback branch.
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        manager.phase = ConversationPhase.exercise;
        await manager.sendMessage('wrong').toList();
        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('ok').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));

        // Leave the review through an explicit exercise request after one exchange.
        intentResolver
            .scriptStudent(decided(ConversationIntent.exerciseRequest));
        await manager.sendMessage('I need practice').toList();
        expect(manager.phase, equals(ConversationPhase.exercise));

        // Build the incorrect streak again and re-enter the review.
        await manager.sendMessage('wrong').toList();
        await manager.sendMessage('wrong').toList();
        intentResolver
            .scriptStudent(decided(ConversationIntent.continueConversation));
        await manager.sendMessage('ok').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));

        // The fresh review block must allow exactly three exchanges.
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.adaptiveReview));
        await manager.sendMessage('tell me more').toList();
        expect(manager.phase, equals(ConversationPhase.teaching));
      });
    });

    group('confusion double-count (#1453)', () {
      setUp(() async {
        await manager.initialize();
      });

      test('a confused exercise answer counts as incorrect, not confused',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.exercise;

        await manager.sendMessage("wrong, I'm confused").toList();

        expect(manager.consecutiveIncorrectCount, equals(1));
        expect(manager.confusionSignalCount, equals(0));
      });

      test('a confusion phrase in a feedback turn still increments the confusion count',
          () async {
        await manager.sendMessage('Hello').toList();
        manager.phase = ConversationPhase.feedback;
        intentResolver.scriptStudent(decided(ConversationIntent.confusion));

        await manager.sendMessage("I'm confused").toList();

        expect(manager.confusionSignalCount, equals(1));
      });
    });
  });
}
