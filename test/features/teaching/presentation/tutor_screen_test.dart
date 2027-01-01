import 'dart:async';
import 'dart:io' show FileSystemException;
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/prerequisite_check_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/models/lesson_feedback_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_feedback_repository.dart';import 'package:studyking/features/teaching/providers/lesson_feedback_providers.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/widgets/conversation_input.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart' show AppBarAction;
import 'package:studyking/features/teaching/presentation/tutor_screen.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/teaching/services/tutor_service.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdProvider, studentIdValueProvider, studentIdServiceProvider, voiceServiceProvider;
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/teaching/presentation/widgets/lesson_progress_bar.dart';
import 'package:studyking/features/teaching/providers/teaching_providers.dart' show clockProvider;
import 'package:studyking/core/providers/shared_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentProvider;
import 'package:studyking/core/providers/llm_providers.dart' show llmAnswerEvaluatorProvider;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart' show studyCapGuardProvider;
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/navigator_observer_helper.dart';
import '../../../helpers/model_grader.dart';

class _ThrottledLlmService extends _FakeLlmService {
  @override
  bool get wasThrottleActive => true;
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  final List<String> chatFeatures = [];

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
    chatFeatures.add(feature);
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    yield 'Mock tutor response for: $message';
  }
}

class _SlowStreamLlmService extends LlmService {
  _SlowStreamLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
  }) async {
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    yield 'partial tutor reply';
    await Future.delayed(const Duration(seconds: 2));
    yield ' now complete';
  }
}

/// LLM whose chat stream succeeds for the initial greeting (first
/// call) and then fails mid-stream with a provider connection error
/// on the next call — the errors `_sendText`'s catch exists for.
///
/// [beforeFailure], when provided, is awaited after the partial
/// chunk and before the stream throws, so tests can dispose the
/// screen while the stream is still open.
class _MidStreamFailureLlmService extends LlmService {
  _MidStreamFailureLlmService({Future<void>? beforeFailure})
      : _beforeFailure = beforeFailure,
        super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  final Future<void>? _beforeFailure;
  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    _streamCalls++;
    if (_streamCalls == 1) {
      // Initial greeting stream.
      yield 'Welcome to the lesson!';
      return;
    }
    yield 'partial tutor reply';
    if (_beforeFailure != null) {
      await _beforeFailure;
    }
    throw Exception('Connection refused');
  }
}

/// LLM whose stream still surfaces the legacy failover marker (#1140)
/// before the backup's answer, to prove the screen shows the localized
/// banner out of band and the marker never reaches a chat bubble or the
/// persisted history.
class _FailoverMarkerLlmService extends LlmService {
  _FailoverMarkerLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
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
  }) async {
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String? imageDataUrl,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async* {
    yield llmProviderFailoverMarker;
    yield 'Backup tutor reply';
  }
}

/// LLM whose first stream (the initial greeting) succeeds, whose second
/// stream fails mid-turn, and whose later streams recover, so the retry
/// banner and its duplicate-free retry can be exercised (#2251).
class _FailSecondStreamThenRecoverLlmService extends LlmService {
  _FailSecondStreamThenRecoverLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String? imageDataUrl,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async* {
    _streamCalls++;
    if (_streamCalls == 2) {
      yield 'partial reply';
      throw Exception('Connection refused');
    }
    yield _streamCalls == 1 ? 'Welcome to the lesson!' : 'Recovered reply';
  }
}

/// LLM whose first chat stream (the initial greeting) succeeds and
/// whose subsequent streams fail immediately with a provider
/// connection error (nothing streamed). ConversationManager surfaces
/// empty-buffer failures to TutorScreen's catch, whose error-message
/// persist the gated-persist test parks mid-flight.
class _FailSubsequentStreamLlmService extends LlmService {
  _FailSubsequentStreamLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
  }

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String? imageDataUrl,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async* {
    _streamCalls++;
    if (_streamCalls == 1) {
      // Initial greeting stream.
      yield 'Welcome to the lesson!';
      return;
    }
    throw Exception('Connection refused');
  }
}

/// LLM whose initial greeting stream succeeds and whose next stream fails
/// with a typed setup error (#1824), so the screen must show the setup prompt
/// without persisting or speaking anything for the turn.
class _SetupFailureLlmService extends LlmService {
  _SetupFailureLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    _streamCalls++;
    if (_streamCalls == 1) {
      yield 'Welcome to the lesson!';
      return;
    }
    throw const LlmSetupException(LlmSetupReason.apiKeyMissing);
  }
}

class _FakeExerciseEvaluator extends ExerciseEvaluator {
  _FakeExerciseEvaluator()
      : super(
          llmService: _FakeLlmService(),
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
    return Result.success(EvaluationResult(score: 0.8, explanation: 'Good work.'));
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService()
      : super(
          masteryStateRepo: FakeMasteryStateRepository(),
          questionMasteryRepo: FakeQuestionMasteryStateRepository(),
          topicDependencyRepo: FakeTopicDependencyRepository(),
          questionEvaluationRepo: FakeQuestionEvaluationRepository(),
        );

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
      String studentId) async {
    return Result.success({});
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  _FakeSpacedRepetitionService()
      : super(
          questionRepo: FakeQuestionRepository(),
          attemptRepo: FakeAttemptRepository(),
        );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({DateTime? asOf}) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Question>>> getTopicTimeDue(String topicId) async {
    return Result.success([]);
  }
}

DatabaseService _createFakeDatabase() {
  return DatabaseService(
    topicRepository: FakeTopicRepository(),
    questionRepository: FakeQuestionRepository(),
    attemptRepository: FakeAttemptRepository(),
    lessonRepository: _NullLessonRepository(),
    sessionRepository: FakeSessionRepository(),
    subjectRepository: _NullSubjectRepository(),
    conversationRepository: _NullConversationRepository(),
    tutorSessionRepository: FakeTutorSessionRepository(),
  );
}

class _NullConversationRepository extends ConversationRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// Conversation repository that records session-transcript deletions, so
/// the Clear conversation flow can be asserted to delete persisted messages
/// (#2190).
class _RecordingConversationRepository extends ConversationRepository {
  final List<String> deletedSessionIds = [];
  bool failDelete = false;

  @override
  Future<Result<void>> deleteSessionMessages(String sessionId) async {
    if (failDelete) return Result.failure('Simulated delete failure');
    deletedSessionIds.add(sessionId);
    return Result.success(null);
  }
}

class _NullLessonRepository extends LessonRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _NullSubjectRepository extends SubjectRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box = SettingsBox();

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async => Result.success(null);
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student-id');
}

/// Records submitted feedback in memory and answers [getByLesson] from it,
/// so a test can prove the summary dialog links feedback to the ended lesson.
class _RecordingLessonFeedbackRepo extends LessonFeedbackRepository {
  final List<LessonFeedbackModel> stored = [];

  @override
  Future<Result<String>> submitFeedback({
    required String studentId,
    required String targetType,
    String? lessonId,
    String? messageId,
    String sentiment = 'none',
    int starRating = 0,
    String? comment,
    bool reportedIncorrect = false,
  }) async {
    final model = LessonFeedbackModel(
      id: 'fb-${stored.length}',
      studentId: studentId,
      targetType: targetType,
      lessonId: lessonId,
      messageId: messageId,
      sentiment: sentiment,
      starRating: starRating,
      comment: comment,
      reportedIncorrect: reportedIncorrect,
    );
    stored.add(model);
    return Result.success(model.id);
  }

  @override
  Future<Result<List<LessonFeedbackModel>>> getByLesson(String lessonId) async =>
      Result.success(stored.where((f) => f.lessonId == lessonId).toList());
}

class _FakeVoiceService extends VoiceService {
  final List<String> spoken = [];
  @override
  bool get isAvailable => true;
  @override
  bool get isListening => false;
  @override
  Stream<String> get transcribedText => const Stream.empty();
  @override
  Future<Result<void>> startListening({String? localeName}) async => Result.success(null);
  @override
  Future<void> stopListening() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> speak(String text, {String? localeName}) async {
    spoken.add(text);
  }
}

class _FakeTutorService extends TutorService {
  final bool shouldFail;
  final Duration? startDelay;
  final LlmService llm;
  final VoiceService? voiceService;
  final List<LessonBlock>? lessonBlocks;
  final ConversationRepository? persistenceRepo;
  ConversationManager? lastManager;
  final List<ConversationManager> managers = [];
  String? lastOpenedLessonId;
  int cancelCalls = 0;
  final List<String?> cancelledSessionIds = [];
  int endLessonCalls = 0;

  /// The manager's message snapshot at the moment each `endLesson` ran, so
  /// tests can assert an in-flight reply was awaited before the save (#1448).
  final List<List<ConversationMessage>> managerMessagesAtEnd = [];

  /// When set, `endLesson` waits for it, so tests can observe the screen while
  /// an end-of-lesson save is still in flight (#643).
  Completer<void>? endLessonGate;

  /// Active lesson id exposed through [currentLessonId]; cleared by
  /// [endLesson] like the real service's end-of-lesson reset (#2446).
  String? activeLessonId;

  /// Number of initial `cancelActiveSession` calls that return a failure,
  /// so the discard-retry path can be exercised (#1583, #2398).
  int cancelFailures;
  /// Number of initial `endLesson` calls that return a failure (#1008).
  final int endLessonFailures;

  _FakeTutorService({
    this.shouldFail = false,
    this.startDelay,
    LlmService? llmService,
    this.voiceService,
    this.lessonBlocks,
    this.endLessonFailures = 0,
    this.cancelFailures = 0,
    this.persistenceRepo,
  })  : llm = llmService ?? _FakeLlmService(),
        super(
          database: _createFakeDatabase(),
          llmService: llmService ?? _FakeLlmService(),
          masteryService: _FakeMasteryGraphService(),
          spacedRepetitionService: _FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: _FakeExerciseEvaluator(),
          conversationRepository: _NullConversationRepository(),
        );

  @override
  List<LessonBlock>? get currentLessonBlocks => lessonBlocks;

  @override
  String? get currentLessonId => activeLessonId;

  @override
  Future<Result<ConversationManager>> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 45,
    String? scheduledSessionId,
    String? openedLessonId,
    String localeName = 'en',
  }) async {
    lastOpenedLessonId = openedLessonId;
    if (startDelay != null) await Future<void>.delayed(startDelay!);
    if (shouldFail) return Result.failure('LLM connection failed');
    final manager = ConversationManager(
      llmService: llm,
      modelId: 'test-model',
      sessionId: 'test-session',
      studentId: studentId,
      topicTitle: topicTitle,
      subjectId: subjectId,
      topicId: topicId,
      exerciseEvaluator: _FakeExerciseEvaluator(),
      persistenceRepo: persistenceRepo,
      localeName: localeName,
      voiceService: voiceService,
      intentResolver: FakeConversationIntentResolver(),
    );
    await manager.initialize();
    lastManager = manager;
    managers.add(manager);
    return Result.success(manager);
  }

  @override
  @override
  Future<Result<void>> cancelActiveSession({String? sessionId}) async {
    cancelCalls++;
    cancelledSessionIds.add(sessionId);
    if (cancelFailures > 0) {
      cancelFailures--;
      return Result.failure('Simulated cancel persistence failure');
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> endLesson() async {
    endLessonCalls++;
    managerMessagesAtEnd.add(
      lastManager == null ? <ConversationMessage>[] : List.of(lastManager!.messages),
    );
    final gate = endLessonGate;
    if (gate != null) await gate.future;
    if (endLessonCalls <= endLessonFailures) {
      return Result.failure('Simulated persistence failure');
    }
    activeLessonId = null;
    return Result.success(null);
  }
}

/// LLM whose first chat stream (the initial greeting) fails and whose
/// subsequent streams succeed, so TutorScreen's init-error Retry path
/// after a greeting failure can be observed (#1011).
class _FailFirstStreamLlmService extends LlmService {
  _FailFirstStreamLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    _streamCalls++;
    if (_streamCalls == 1) {
      throw Exception('Connection refused');
    }
    yield 'Welcome back!';
  }
}

/// TutorService whose `startLesson` fails on the first call (the
/// initial init) and succeeds afterwards, so the Retry button's
/// second `_initializeTutor()` run can be observed recovering.
class _FailOnceTutorService extends _FakeTutorService {
  _FailOnceTutorService() : super(llmService: _FakeLlmService());

  int _startLessonCalls = 0;

  @override
  Future<Result<ConversationManager>> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 45,
    String? scheduledSessionId,
    String? openedLessonId,
    String localeName = 'en',
  }) async {
    _startLessonCalls++;
    if (_startLessonCalls == 1) return Result.failure('LLM connection failed');
    return super.startLesson(
      studentId: studentId,
      subjectId: subjectId,
      topicId: topicId,
      topicTitle: topicTitle,
      durationMinutes: durationMinutes,
      scheduledSessionId: scheduledSessionId,
      openedLessonId: openedLessonId,
      localeName: localeName,
    );
  }
}

Topic _prerequisiteTopic() => Topic(
      id: 'prereq-1',
      subjectId: 'math',
      title: 'Fractions',
      description: '',
      syllabusText: '',
    );

/// Prerequisite checker that always reports one unmet prerequisite, so the
/// tutor's prerequisite dialog is shown without real Hive-backed repos.
class _FakePrerequisiteCheckService extends PrerequisiteCheckService {
  _FakePrerequisiteCheckService({required this.unmetTopics});

  final List<Topic> unmetTopics;
  int checkCalls = 0;

  @override
  Future<Result<PrerequisiteCheckResult>> checkPrerequisites({
    required String topicId,
    required String studentId,
    double masteryThreshold = 0.8,
  }) async {
    checkCalls++;
    return Result.success(PrerequisiteCheckResult(
      isReady: false,
      unmetPrerequisiteTopics: unmetTopics,
    ));
  }
}

/// ConversationManager whose `addAssistantMessage` — the error-path
/// persist `TutorScreen._sendText` awaits — parks on a gate until the
/// test releases it, so the screen can be disposed while the persist
/// is in flight.
class _GatedPersistConversationManager extends ConversationManager {
  _GatedPersistConversationManager({
    required super.llmService,
    required Completer<void> persistGate,
    required Completer<void> persistStarted,
  })  : _persistGate = persistGate,
        _persistStarted = persistStarted,
        super(
          modelId: 'test-model',
          sessionId: 'test-session',
          studentId: 'test-student-id',
          topicTitle: 'Algebra',
          subjectId: 'math',
          topicId: '',
          exerciseEvaluator: _FakeExerciseEvaluator(),
          localeName: 'en',
          intentResolver: FakeConversationIntentResolver(),
        );

  final Completer<void> _persistGate;
  final Completer<void> _persistStarted;

  @override
  Future<void> addAssistantMessage(String content) async {
    _persistStarted.complete();
    await _persistGate.future;
    await super.addAssistantMessage(content);
  }
}

/// TutorService that builds a [_GatedPersistConversationManager] so
/// the error-path persist can be parked mid-flight.
class _GatedPersistTutorService extends _FakeTutorService {
  _GatedPersistTutorService({
    required super.llmService,
    required Completer<void> persistGate,
    required Completer<void> persistStarted,
  })  : _persistGate = persistGate,
        _persistStarted = persistStarted;

  final Completer<void> _persistGate;
  final Completer<void> _persistStarted;

  @override
  Future<Result<ConversationManager>> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 45,
    String? scheduledSessionId,
    String? openedLessonId,
    String localeName = 'en',
  }) async {
    final manager = _GatedPersistConversationManager(
      llmService: llm,
      persistGate: _persistGate,
      persistStarted: _persistStarted,
    );
    await manager.initialize();
    lastManager = manager;
    return Result.success(manager);
  }
}

/// LLM whose greeting stream completes immediately and whose next stream
/// emits one chunk, waits for [gate], then emits a late chunk - so a test can
/// discard the lesson mid-stream and release the late chunk while the pop
/// transition (State still mounted) is running (#1357).
class _GatedStreamLlmService extends LlmService {
  _GatedStreamLlmService(this.gate)
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  final Completer<void> gate;
  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    _streamCalls++;
    if (_streamCalls == 1) {
      yield 'Welcome to the lesson!';
      return;
    }
    yield 'partial tutor reply';
    await gate.future;
    yield ' late chunk';
  }
}

/// LLM with distinct reply chunks: the greeting completes immediately, then
/// the next reply streams one chunk, pauses, and streams a final chunk - so
/// the ending path can be observed mid-reply (#1448).
class _SlowDistinctStreamLlmService extends LlmService {
  _SlowDistinctStreamLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  int _streamCalls = 0;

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
    return Result.success('{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}');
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
    _streamCalls++;
    if (_streamCalls == 1) {
      yield 'Greeting complete.';
      return;
    }
    yield 'first reply chunk';
    await Future.delayed(const Duration(seconds: 2));
    yield ' second reply chunk';
  }
}

/// ConversationManager that records [requestStop] calls so the discard
/// mid-stream path can assert the turn was actually stopped (#1357).
class _StopTrackingConversationManager extends ConversationManager {
  _StopTrackingConversationManager({required super.llmService})
      : super(
          modelId: 'test-model',
          sessionId: 'test-session',
          studentId: 'test-student-id',
          topicTitle: 'Algebra',
          subjectId: 'math',
          topicId: '',
          exerciseEvaluator: _FakeExerciseEvaluator(),
          localeName: 'en',
          intentResolver: FakeConversationIntentResolver(),
        );

  int stopCalls = 0;

  @override
  void requestStop() {
    stopCalls++;
    super.requestStop();
  }
}

/// TutorService that builds a [_StopTrackingConversationManager] so the
/// discard branch's stop request can be asserted.
class _StopTrackingTutorService extends _FakeTutorService {
  _StopTrackingTutorService({required super.llmService});

  _StopTrackingConversationManager? trackingManager;

  @override
  Future<Result<ConversationManager>> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 45,
    String? scheduledSessionId,
    String? openedLessonId,
    String localeName = 'en',
  }) async {
    final manager = _StopTrackingConversationManager(llmService: llm);
    await manager.initialize();
    trackingManager = manager;
    lastManager = manager;
    return Result.success(manager);
  }
}

/// XFile whose `readAsBytes` — the file read `TutorScreen._pickImage`
/// awaits after the pick — parks on a gate until the test releases it,
/// so the screen can be disposed while the read is in flight.
class _GatedReadXFile extends XFile {
  _GatedReadXFile({
    required Completer<void> readGate,
    required Completer<void> readStarted,
  })  : _readGate = readGate,
        _readStarted = readStarted,
        super('gated-image.jpg');

  final Completer<void> _readGate;
  final Completer<void> _readStarted;

  @override
  Future<Uint8List> readAsBytes() async {
    _readStarted.complete();
    await _readGate.future;
    return Uint8List(4);
  }
}

/// XFile whose `readAsBytes` fails, mirroring a picked temp file that was
/// already cleaned up or is unreadable (#1454).
class _ThrowingReadXFile extends XFile {
  _ThrowingReadXFile() : super('missing-image.jpg');

  @override
  Future<Uint8List> readAsBytes() async {
    throw const FileSystemException('Picked image is gone');
  }
}

/// ImagePickerPlatform whose pick returns a [_GatedReadXFile] so the
/// post-pick byte read can be parked mid-flight.
class _GatedReadImagePickerPlatform extends ImagePickerPlatform {
  _GatedReadImagePickerPlatform({required XFile? pickedFile})
      : _pickedFile = pickedFile;

  final XFile? _pickedFile;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async =>
      _pickedFile;
}

/// Hand-written fake feedback repository that counts submit calls so
/// thumbs-feedback idempotency (#1749) can be asserted at the screen level.
class _CountingFeedbackRepository extends LessonFeedbackRepository {
  int submitCalls = 0;
  final List<String?> submittedMessageIds = [];

  @override
  Future<Result<String>> submitFeedback({
    required String studentId,
    required String targetType,
    String? lessonId,
    String? messageId,
    String sentiment = 'none',
    int starRating = 0,
    String? comment,
    bool reportedIncorrect = false,
  }) async {
    submitCalls++;
    submittedMessageIds.add(messageId);
    return Result.success('feedback-$submitCalls');
  }
}

/// The repository is never touched: every cap method is overridden.
class _StubTimerService extends StudyTimerService {
  _StubTimerService() : super(repository: SessionRepository());
}

class _FakeCapGuard extends StudyCapGuard {
  _FakeCapGuard({Result<StudyCapStartDecision>? start})
      : startResult = start ?? Result.success(StudyCapStartDecision.disabled),
        super(timerService: _StubTimerService());

  final Result<StudyCapStartDecision> startResult;
  int startChecks = 0;

  @override
  Future<Result<StudyCapStartDecision>> checkBeforeStart({
    int additionalMinutes = 0,
  }) async {
    startChecks++;
    return startResult;
  }
}

/// Hand-written mutable [Clock]: tests advance it explicitly so active and
/// suspended lesson time can be simulated deterministically (#2464).
class _MutableClock implements Clock {
  DateTime nowTime;

  _MutableClock(this.nowTime);

  @override
  DateTime now() => nowTime;

  void advance(Duration duration) => nowTime = nowTime.add(duration);
}

Widget _wrapApp(
  Widget child, {
  TestNavigatorObserver? navigatorObserver,
  Locale? locale,
  double textScale = 1,
  List<Override> extraOverrides = const [],
  VoiceService? voiceService,
  StudyCapGuard? capGuard,
  LessonFeedbackRepository? feedbackRepo,
  Clock? clock,
}) {
  return ProviderScope(
    overrides: [
      studentIdValueProvider.overrideWith((ref) => 'test-student-id'),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
      settingsProvider.overrideWith((ref) => SettingsController(_FakeSettingsRepository())),
      voiceServiceProvider.overrideWithValue(voiceService ?? _FakeVoiceService()),
      llmAgentProvider.overrideWith((ref, studentId) => null),
      if (feedbackRepo != null)
        lessonFeedbackRepositoryProvider.overrideWithValue(feedbackRepo),
      studyCapGuardProvider.overrideWithValue(capGuard ?? _FakeCapGuard()),
      ...extraOverrides,
      if (clock != null) clockProvider.overrideWithValue(clock),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: child,
    ),
  );
}

void main() {
  group('TutorScreen', () {
    for (final language in ['en', 'es']) {
      for (final (width, scale) in [
        (375.0, 1.0),
        (1200.0, 2.0),
      ]) {
        testWidgets(
          'announces tutor controls once at $width, $scale× in $language',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = Size(width, 900);
            addTearDown(tester.view.reset);
            final locale = Locale(language);
            final l10n = lookupAppLocalizations(locale);

            await tester.pumpWidget(_wrapApp(
              TutorScreen(
                topicId: '',
                topicTitle: 'Algebra',
                subjectId: 'math',
                tutorService: _FakeTutorService(),
              ),
              locale: locale,
              textScale: scale,
            ));
            await tester.pumpAndSettle();
            await tester.enterText(find.byType(TextField), 'Hello');
            await tester.pumpAndSettle();

            for (final label in [l10n.send, l10n.voiceInput]) {
              expect(
                tester.getSemantics(find.byTooltip(label)),
                isSemantics(
                  label: '',
                  tooltip: label,
                  isButton: true,
                  hasTapAction: true,
                ),
              );
              expect(find.semantics.byLabel(label), findsNothing);
            }
            expect(find.semantics.byLabel(l10n.phaseTeaching), findsOne);
            expect(
              tester.getSemantics(find.text(l10n.phaseTeaching)),
              isSemantics(label: l10n.phaseTeaching, isHeader: true),
            );
          },
        );
      }
    }

    testWidgets('an exhausted daily cap warns before the lesson starts', (tester) async {
      final guard = _FakeCapGuard(
        start: Result.success(
          const StudyCapStartDecision(remainingMinutes: 0, capReached: true),
        ),
      );
      final l10n = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
        capGuard: guard,
      ));
      // The cap dialog leaves the tutor's loading indicator animating, so
      // settle only for bounded frames instead of pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text(l10n.dailyCapWarningTitle), findsOneWidget);
      expect(guard.startChecks, 1);
      expect(find.textContaining('Mock tutor response'), findsNothing,
          reason: 'the lesson must not start while the cap dialog is up');
    });

    testWidgets('declining the cap warning leaves the tutor screen', (tester) async {
      final observer = TestNavigatorObserver();
      final guard = _FakeCapGuard(
        start: Result.success(
          const StudyCapStartDecision(remainingMinutes: 0, capReached: true),
        ),
      );
      final l10n = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
        navigatorObserver: observer,
        capGuard: guard,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(l10n.cancel),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(observer.poppedRoutes, isNotEmpty,
          reason: 'declining the cap must not keep the lesson open');
      expect(find.byType(TutorScreen), findsNothing);
    });

    testWidgets('empty conversation leaves the composer as the one start (#4270)',
        (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(_wrapApp(Scaffold(
        body: Column(
          children: [
            Expanded(child: TutorEmptyConversation(onAsk: focus.requestFocus)),
            TextField(focusNode: focus),
          ],
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.text('Ask a question'), findsNothing);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('shows loading indicator before initialization', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('displays topic title in app bar', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra Basics',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Algebra Basics'), findsAtLeast(1));
    });

    testWidgets('forwards opened lesson id to TutorService.startLesson (#1853)',
        (tester) async {
      final service = _FakeTutorService();
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          lessonId: 'opened-lesson-42',
          tutorService: service,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(service.lastOpenedLessonId, 'opened-lesson-42');
    });

    testWidgets('shows LessonProgressBar after initialization', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          durationMinutes: 45,
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    for (final duration in [0, -5]) {
      testWidgets(
        'non-positive duration ($duration) uses the default and never ends the lesson (#2563)',
        (tester) async {
          final l10n = lookupAppLocalizations(const Locale('en'));
          await tester.pumpWidget(_wrapApp(
            TutorScreen(
              topicId: '',
              topicTitle: 'Algebra',
              subjectId: 'math',
              durationMinutes: duration,
              tutorService: _FakeTutorService(),
            ),
          ));
          await tester.pump();
          await tester.pump(const Duration(seconds: 2));
          await tester.pump(const Duration(seconds: 2));

          expect(tester.takeException(), isNull);
          final progressBar = tester.widget<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          );
          expect(progressBar.value, 0.0);
          expect(find.text(l10n.remainingMinLabel(45)), findsOneWidget);
          expect(find.text(l10n.lessonTimeEnded), findsNothing);

          // One minute tick must not flip the lesson into its ending state.
          await tester.pump(const Duration(minutes: 1));
          await tester.pump();
          expect(find.text(l10n.lessonTimeEnded), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('suspended time does not consume the lesson hour (#2464)',
        (tester) async {
      final clock = _MutableClock(DateTime(2026, 1, 1, 9));
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          durationMinutes: 45,
          tutorService: _FakeTutorService(),
        ),
        clock: clock,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      LessonProgressBar progress() => tester.widget<LessonProgressBar>(
            find.byType(LessonProgressBar),
          );
      expect(progress().elapsedMinutes, equals(0));

      // The app is suspended for 20 wall-clock minutes.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      var suspended = true;
      addTearDown(() {
        if (!suspended) return;
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding
            .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      });
      clock.advance(const Duration(minutes: 20));
      await tester.pump(const Duration(minutes: 1));
      expect(
        progress().elapsedMinutes,
        equals(0),
        reason: 'suspended time must not count toward the class hour',
      );

      // Back in the foreground: the next active minute counts.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      suspended = false;
      clock.advance(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(progress().elapsedMinutes, equals(1));
    });

    testWidgets('closing transition fires at the requested active duration',
        (tester) async {
      final clock = _MutableClock(DateTime(2026, 1, 1, 9));
      final service = _FakeTutorService();
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          durationMinutes: 2,
          tutorService: service,
        ),
        clock: clock,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      clock.advance(const Duration(minutes: 2));
      await tester.pump(const Duration(minutes: 2));

      expect(service.lastManager, isNotNull);
      expect(service.lastManager!.phase, equals(ConversationPhase.closing));

      // Let the closing grace period finish so no timer stays pending.
      await tester.pump(const Duration(minutes: 3));
      await tester.pumpAndSettle();
      expect(service.endLessonCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('renders chat messages from manager', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(ListView), findsOneWidget);
    });

    testWidgets('opening the slide deck marks the lesson as visually taught',
        (tester) async {
      final tutorService = _FakeTutorService(
        lessonBlocks: [
          LessonBlock(
            id: 'block-1',
            subjectId: 'math',
            lessonId: 'lesson-1',
            type: LessonBlockType.text,
            content: 'Quadratic equations',
          ),
        ],
      );
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: tutorService,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(tutorService.lastManager!.slidesUsed, isFalse);

      await tester.tap(find.byTooltip('Slides'));
      await tester.pump();

      // The tutor UI path is what feeds the lesson-end learning-method record
      // (agent_must_read.md §7).
      expect(tutorService.lastManager!.slidesUsed, isTrue);
    });

    testWidgets('answering a quiz in the slide deck records the attempt',
        (tester) async {
      final tutorService = _FakeTutorService(
        lessonBlocks: [
          LessonBlock(
            id: 'block-quiz',
            subjectId: 'math',
            lessonId: 'lesson-1',
            type: LessonBlockType.quiz,
            content: 'Capital of France?',
            answerKey: 'Paris',
            options: const ['Paris', 'Rome'],
          ),
        ],
      );
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: tutorService,
        ),
        extraOverrides: [
          llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
        ],
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byTooltip('Slides'));
      await tester.pump();

      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      // The slides deck used to show a verdict and drop the answer (#3775):
      // the manager must now carry it into the lesson-end mastery write.
      final manager = tutorService.lastManager!;
      expect(manager.exerciseCount, equals(1));
      expect(manager.evaluatedExercises, hasLength(1));
      expect(manager.evaluatedExercises.single.studentAnswer, equals('Paris'));
      expect(manager.evaluatedExercises.single.questionText,
          equals('Capital of France?'));
      expect(manager.evaluatedExercises.single.isCorrect, isTrue);
    });

    testWidgets('shows end lesson button after initialization', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    testWidgets('displays ConversationInput widget', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('mic button is present for voice input', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byIcon(Icons.mic_none), findsOneWidget);
    });

    testWidgets('image picker button shows SnackBar', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byIcon(Icons.image_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Capture Image'), findsOneWidget);
      expect(find.text('Camera'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);
    });

    testWidgets('throttling exposes one live region without spinner labels',
        (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(llmService: _ThrottledLlmService()),
        ),
      ));
      final wait = find.bySemanticsLabel('Please wait…');
      for (var i = 0; i < 20 && wait.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(wait, findsOneWidget);
      final node = tester.getSemantics(wait);
      expect(node, isSemantics(isLiveRegion: true));
      expect(node.hasChildren, isFalse);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(wait, findsNothing);
    });

    testWidgets('sending a message adds user and tutor messages to chat', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.enterText(find.byType(TextField), 'Hello tutor');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Hello tutor'), findsOneWidget);
    });

    testWidgets(
        'provider failover shows localized banner and keeps marker out of '
        'chat and history (#1140)', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));
      final tutorService = _FakeTutorService(
        llmService: _FailoverMarkerLlmService(),
      );
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: tutorService,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // Localized out-of-band banner is visible...
      expect(find.text(l10n.providerFailoverNotice), findsOneWidget);
      // ...the backup answer renders as the tutor reply...
      expect(find.text('Backup tutor reply'), findsOneWidget);
      // ...and the English control marker appears in no Text widget.
      final markerInUi = find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').contains('Primary provider failed'),
      );
      expect(markerInUi, findsNothing);
      // Persisted history is clean too.
      final persisted = tutorService.lastManager!.messages
          .map((m) => m.content)
          .join();
      expect(persisted, isNot(contains('Primary provider failed')));
      expect(persisted, contains('Backup tutor reply'));
    });

    testWidgets('displays tutor reply progressively while streaming', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(llmService: _SlowStreamLlmService()),
        ),
      ));
      await tester.pump();
      // Let the lesson start and the greeting stream finish (2s inter-chunk delay).
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // Greeting finished: no bubble is still streaming.
      expect(
        find.byWidgetPredicate((w) => w is ChatBubble && w.message.isStreaming),
        findsNothing,
      );

      await tester.enterText(find.byType(TextField), 'Hello tutor');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Mid-stream: a tutor bubble is visible with partial content while the
      // stream is still open (previously nothing rendered until stream end).
      expect(
        find.byWidgetPredicate((w) => w is ChatBubble && w.message.isStreaming),
        findsOneWidget,
      );
      expect(find.text('partial tutor reply'), findsOneWidget);

      // Let the delayed final chunk arrive; the reply completes.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(
        find.byWidgetPredicate((w) => w is ChatBubble && w.message.isStreaming),
        findsNothing,
      );
      expect(find.text('partial tutor reply now complete'), findsAtLeast(1));
    });

    testWidgets('student can stop a streaming reply and keep the partial text',
        (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(llmService: _SlowStreamLlmService()),
        ),
      ));
      await tester.pump();
      // Let the greeting stream finish.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.enterText(find.byType(TextField), 'Explain this');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('partial tutor reply'), findsOneWidget);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

      await tester.tap(find.byIcon(Icons.stop_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Turn closed: stop control gone, composer usable again, partial reply
      // still in the transcript (agent_must_read.md §25-30).
      expect(find.byIcon(Icons.stop_rounded), findsNothing);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      expect(find.text('partial tutor reply'), findsOneWidget);

      // The fake's second chunk sits behind a Future.delayed that cannot be
      // interrupted by subscription cancellation; let it fire so the turn's
      // generator can finish and no timer outlives the test. The interrupted
      // reply must NOT grow — only the (already complete) greeting contains
      // the full text.
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('partial tutor reply'), findsOneWidget);
      expect(find.textContaining('now complete'), findsOneWidget);
    });

    testWidgets('ending the lesson stops a reply still streaming (#3474)',
        (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(llmService: _SlowStreamLlmService()),
        ),
      ));
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 2));
      }

      await tester.enterText(find.byType(TextField), 'Explain this');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byIcon(Icons.stop_circle_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
      await tester.pump();
      // Past the point where the stream would have sent its second chunk.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 2));
      }

      expect(find.byIcon(Icons.stop_rounded), findsNothing);
      // Only the greeting was ever completed.
      expect(
        find.textContaining('now complete', skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('end lesson button shows confirmation then summary dialog', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.stop_circle_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('End your lesson? Your progress will be saved.'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Lesson Complete'), findsOneWidget);
    });

    testWidgets('lesson summary feedback stores the ended lesson id (#2446)',
        (tester) async {
      final feedbackRepo = _RecordingLessonFeedbackRepo();
      final tutorService = _FakeTutorService()
        ..activeLessonId = 'lesson-42';
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: tutorService,
        ),
        feedbackRepo: feedbackRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.stop_circle_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Lesson Complete'), findsOneWidget);
      // The ended lesson's id was captured before endLesson cleared it.
      expect(tutorService.activeLessonId, isNull);

      final l10n = lookupAppLocalizations(const Locale('en'));
      // A valueless feedback row is never stored (#2468), so give the widget
      // some input before submitting - the lesson id is what this test pins.
      final star = find.byIcon(Icons.star_outline_rounded).first;
      await tester.ensureVisible(star);
      await tester.pumpAndSettle();
      await tester.tap(star);
      await tester.pumpAndSettle();
      final submit = find.text(l10n.feedbackSubmit);
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(feedbackRepo.stored, hasLength(1));
      expect(feedbackRepo.stored.single.lessonId, 'lesson-42');
      final rows = await feedbackRepo.getByLesson('lesson-42');
      expect(rows.data, hasLength(1));
    });

    testWidgets('end lesson does not generate a discarded summary', (tester) async {
      final llm = _FakeLlmService();
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(llmService: llm),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.stop_circle_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Lesson Complete'), findsOneWidget);
      // TutorService.endLesson generates/stores the session summary; the
      // screen must not pay for a second summary nobody displays.
      expect(llm.chatFeatures, isNot(contains('teaching_summary')));
    });

    testWidgets(
      'failed endLesson surfaces an error with retry and does not claim '
      'the lesson was saved (#1008)',
      (tester) async {
        final tutorService = _FakeTutorService(endLessonFailures: 1);
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Failure is surfaced; the saved/summary claim is withheld.
        expect(tutorService.endLessonCalls, 1);
        expect(
          find.text('Failed to save session: Simulated persistence failure'),
          findsOneWidget,
        );
        expect(find.text('Lesson Complete'), findsNothing);
        expect(
          find.text('Your lesson has been saved successfully.'),
          findsNothing,
        );

        // Retry re-attempts the save; success now shows the summary.
        await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        expect(tutorService.endLessonCalls, 2);
        expect(find.text('Lesson Complete'), findsOneWidget);
        expect(
          find.text('Your lesson has been saved successfully.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'failed discard keeps the tutor screen and can be retried '
      '(#1583, #2398)',
      (tester) async {
        final tutorService = _FakeTutorService(cancelFailures: 1);
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Back → confirm exit → Discard.
        await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Discard and Exit'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The failed cancel is surfaced and the screen stays, so the
        // in-progress session is neither orphaned nor silently dropped.
        expect(tutorService.cancelCalls, 1);
        expect(
          find.text('Failed to save session: Simulated cancel persistence failure'),
          findsOneWidget,
        );
        expect(find.byType(TutorScreen), findsOneWidget);

        // Retry: the second cancel succeeds and the screen exits.
        await tester.tap(find.widgetWithText(SnackBarAction, 'Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 1));

        expect(tutorService.cancelCalls, 2);
        expect(find.byType(TutorScreen), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'clearing the conversation deletes the persisted transcript (#2190)',
      (tester) async {
        final repo = _RecordingConversationRepository();
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(persistenceRepo: repo),
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        await tester.tap(find.widgetWithText(FilledButton, 'Clear conversation'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(repo.deletedSessionIds, equals(['test-session']));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'failed clear keeps the transcript and surfaces the error (#2190)',
      (tester) async {
        final repo = _RecordingConversationRepository()..failDelete = true;
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(persistenceRepo: repo),
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        await tester.tap(find.widgetWithText(FilledButton, 'Clear conversation'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(repo.deletedSessionIds, isEmpty);
        expect(
          find.text('Failed to delete session: Simulated delete failure'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'retrying a failed turn does not duplicate the student message (#2251)',
      (tester) async {
        final tutorService = _FakeTutorService(
          llmService: _FailSecondStreamThenRecoverLlmService(),
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.enterText(find.byType(TextField), 'Hello tutor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        // Announce the failure without merging the Retry and Cancel actions.
        final l10n = AppLocalizations.of(tester.element(find.byType(TutorScreen)))!;
        final failure = tester.getSemantics(find.text(l10n.messageFailedRetry));
        expect(failure.flagsCollection.isLiveRegion, isTrue);
        expect(failure.label, l10n.messageFailedRetry);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        final manager = tutorService.lastManager!;
        expect(
          manager.messages.where((m) =>
              m.role == MessageRole.student && m.content == 'Hello tutor'),
          hasLength(1),
        );
        // Rendered once, not twice: the retry reused the persisted message.
        expect(find.text('Hello tutor'), findsOneWidget);
        expect(find.text('Retry'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'an in-flight end disables End Lesson and runs once (#643)',
      (tester) async {
        final tutorService = _FakeTutorService();
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Start the end from the AppBar dialog and hold the save open.
        tutorService.endLessonGate = Completer<void>();
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        await tester.pump(const Duration(seconds: 2));
        await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
        await tester.pump();
        expect(tutorService.endLessonCalls, 1);

        // While it is in flight the action is disabled: no second
        // confirmation dialog and no second service call.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        await tester.pump(const Duration(seconds: 2));
        expect(find.widgetWithText(FilledButton, 'End Lesson'), findsNothing);
        expect(tutorService.endLessonCalls, 1);
        // Dismiss the still-open overflow menu.
        await tester.tapAt(const Offset(10, 10));
        await tester.pump(const Duration(seconds: 2));

        tutorService.endLessonGate!.complete();
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Lesson Complete'), findsOneWidget);
        expect(tutorService.endLessonCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows lesson time ended text when duration expires', (tester) async {
      final clock = _MutableClock(DateTime(2026, 1, 1, 9));
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          durationMinutes: 45,
          tutorService: _FakeTutorService(),
        ),
        clock: clock,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // 46 active minutes: one tick per minute, each driven by the clock.
      for (var i = 0; i < 46; i++) {
        clock.advance(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
      }

      expect(
        find.text("Lesson time has ended. Click 'End Lesson' to finish."),
        findsOneWidget,
      );
      // The clock put it there, so a screen reader has to be told (#4130).
      final banner = tester.getSemantics(
        find.text("Lesson time has ended. Click 'End Lesson' to finish."),
      );
      expect(banner.flagsCollection.isLiveRegion, isTrue);
      expect(
        banner.label,
        "Lesson time has ended. Click 'End Lesson' to finish.",
      );
    });

    testWidgets(
      'auto-ends the lesson exactly 3 minutes after the duration elapses '
      '(#2794)',
      (tester) async {
        final tutorService = _FakeTutorService();
        final clock = _MutableClock(DateTime(2026, 1, 1, 9));
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            durationMinutes: 1,
            tutorService: tutorService,
          ),
          clock: clock,
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Duration elapses: entering the closing phase arms the grace timer.
        clock.advance(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
        expect(tutorService.endLessonCalls, 0);

        // Two minutes into the grace period the lesson is still open; the
        // periodic per-minute ticks must not re-arm (reset) the grace timer.
        await tester.pump(const Duration(minutes: 2));
        expect(tutorService.endLessonCalls, 0);

        // Exactly 3 minutes after the duration elapsed, the grace timer
        // fires and auto-ends the lesson.
        await tester.pump(const Duration(minutes: 1));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        expect(tutorService.endLessonCalls, 1);
        expect(find.text('Lesson Complete'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'does not re-arm the closing phase after the grace timer fired '
      '(#2174)',
      (tester) async {
        // First save fails, so `_manager` stays alive; if the per-minute
        // periodic timer kept running it would re-arm the grace timer and
        // auto-retry `endLesson` a second time.
        final tutorService = _FakeTutorService(endLessonFailures: 1);
        // Elapsed minutes derive from the injected clock (#2464), so the
        // fake clock advances with the fake timer.
        final clock = _MutableClock(DateTime(2026, 1, 1, 9));
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            durationMinutes: 1,
            tutorService: tutorService,
          ),
          clock: clock,
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        clock.advance(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1)); // closing begins
        await tester.pump(const Duration(minutes: 3)); // grace fires
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(tutorService.endLessonCalls, 1);
        expect(
          find.text('Failed to save session: Simulated persistence failure'),
          findsOneWidget,
        );

        // The periodic timer was cancelled on entering closing: no further
        // ticks, no second grace timer, no second endLesson.
        await tester.pump(const Duration(minutes: 5));
        await tester.pump();
        expect(tutorService.endLessonCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows stats in lesson progress bar after initialization', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          durationMinutes: 45,
          tutorService: _FakeTutorService(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('45 min remaining'), findsOneWidget);
    });

    testWidgets('navigator observes no pops initially', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
        navigatorObserver: observer,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(observer.poppedRoutes, isEmpty);
    });

    testWidgets('navigator pops via system back', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
        navigatorObserver: observer,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(observer.poppedRoutes, isEmpty);
    });

    testWidgets('shows error state when tutor service fails to initialize', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(shouldFail: true),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Could not start the tutor.'), findsOneWidget);
    });

    testWidgets('shows retry and settings buttons in error state', (tester) async {
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(shouldFail: true),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Go to Settings'), findsOneWidget);
    });

    testWidgets(
      'a failed student-id read never builds the tutor agent or starts a lesson (#2465)',
      (tester) async {
        final agentStudentIds = <String>[];
        final tutorService = _FakeTutorService();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              studentIdValueProvider.overrideWith((ref) => ''),
              studentIdProvider.overrideWith((ref) async => ''),
              studentIdServiceProvider
                  .overrideWithValue(_FakeStudentIdService()),
              settingsProvider.overrideWith(
                (ref) => SettingsController(_FakeSettingsRepository()),
              ),
              voiceServiceProvider.overrideWithValue(_FakeVoiceService()),
              llmAgentProvider.overrideWith((ref, studentId) {
                agentStudentIds.add(studentId);
                return null;
              }),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: TutorScreen(
                topicId: '',
                topicTitle: 'Algebra',
                subjectId: 'math',
                tutorService: tutorService,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        // The empty id is never used as the agent's identity, and no lesson
        // is started with it: the screen surfaces the retryable error.
        expect(agentStudentIds, isEmpty);
        expect(tutorService.lastManager, isNull);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'retry after init failure re-initializes without LateInitializationError',
      (tester) async {
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FailOnceTutorService(),
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // First init failed: the error card with the Retry button.
        expect(find.text('Retry'), findsOneWidget);

        // Retry re-runs `_initializeTutor()`. Pre-fix, the second
        // assignment to the late-final `_tutorService` threw
        // `LateInitializationError` synchronously inside the
        // gesture handler, so the retry could never succeed.
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // The retry recovered: the second init succeeded and the
        // error card is gone (lesson UI renders instead).
        expect(find.text('Retry'), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'retry after greeting failure cancels the first session instead of '
      'orphaning it (#1011)',
      (tester) async {
        final tutorService = _FakeTutorService(
          llmService: _FailFirstStreamLlmService(),
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // The greeting stream failed: error card, and a first manager /
        // tutor session exists behind it.
        expect(find.text('Retry'), findsOneWidget);
        expect(tutorService.managers, hasLength(1));
        expect(tutorService.cancelCalls, 0);

        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // The first session was cancelled before the second start, so no
        // inProgress tutor session is orphaned; the retry recovered.
        expect(tutorService.cancelCalls, 1);
        expect(tutorService.managers, hasLength(2));
        expect(
          tutorService.managers.first,
          isNot(same(tutorService.managers.last)),
        );
        expect(find.text('Retry'), findsNothing);
        expect(find.byIcon(Icons.error_outline), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'greeting failure skips the pre-roll prompt, and retry starts clean '
      'with no leftover retry banner (#1748)',
      (tester) async {
        final llm = _FailFirstStreamLlmService();
        final tutorService = _FakeTutorService(llmService: llm);
        final l10n = lookupAppLocalizations(const Locale('en'));
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
            initialPrompt: 'Explain quadratic equations',
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Greeting failed: error card shows, and the pre-roll prompt was
        // NOT sent into the failed session (no second LLM call).
        expect(find.text('Retry'), findsOneWidget);
        expect(llm._streamCalls, 1);
        expect(find.text(l10n.messageFailedRetry), findsNothing);

        // Retry from the error card starts a clean lesson: the new
        // greeting succeeds and the pre-roll is delivered only now,
        // with no leftover retry banner from the failed attempt.
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        expect(tutorService.cancelCalls, 1);
        expect(tutorService.managers, hasLength(2));
        expect(llm._streamCalls, 3);
        expect(find.text('Retry'), findsNothing);
        expect(find.text(l10n.messageFailedRetry), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'thumbs feedback stores exactly one submission per message (#1749)',
      (tester) async {
        final repo = _CountingFeedbackRepository();
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(),
          ),
          extraOverrides: [
            lessonFeedbackRepositoryProvider.overrideWithValue(repo),
          ],
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // The greeting tutor message renders its thumbs controls.
        expect(find.byIcon(Icons.thumb_up_outlined), findsOneWidget);
        expect(find.byIcon(Icons.thumb_down_outlined), findsOneWidget);

        await tester.tap(find.byIcon(Icons.thumb_up_outlined));
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));

        // Exactly one repository submission for the message...
        expect(repo.submitCalls, 1);
        expect(repo.submittedMessageIds, hasLength(1));
        expect(repo.submittedMessageIds.single, isNotNull);

        // ...and the thumbs callbacks null out, so a second tap (or a
        // thumb-down after thumb-up) cannot store another row.
        expect(find.byIcon(Icons.thumb_up_outlined), findsNothing);
        expect(find.byIcon(Icons.thumb_down_outlined), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'setup failure shows the setup prompt and persists or speaks nothing '
      '(#1824)',
      (tester) async {
        final voice = _FakeVoiceService();
        final tutorService = _FakeTutorService(
          llmService: _SetupFailureLlmService(),
          voiceService: voice,
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
          voiceService: voice,
        ));
        await tester.pump();
        // Lesson start + greeting stream (first stream call succeeds).
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Enable voice output so a spoken setup prompt would be recorded.
        await tester.tap(find.byIcon(Icons.volume_off));
        await tester.pump();

        await tester.enterText(find.byType(TextField), 'Hello tutor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final l10n = lookupAppLocalizations(const Locale('en'));
        // The setup prompt is shown as UI feedback...
        expect(find.text(l10n.errorApiKeyMissing), findsOneWidget);
        // ...never persisted as an assistant answer...
        final manager = tutorService.lastManager!;
        expect(
          manager.messages.where(
            (m) => m.content.toLowerCase().contains('api key'),
          ),
          isEmpty,
        );
        // ...and never spoken.
        expect(voice.spoken, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('leaving during startup does not start a lesson timer', (tester) async {
      final service = _FakeTutorService(startDelay: const Duration(seconds: 1));
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: service,
        ),
      ));
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      expect(service.lastManager, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'cancelling during startup cancels the late-started session instead of '
      'orphaning it (#1449)',
      (tester) async {
        final service = _FakeTutorService(startDelay: const Duration(seconds: 1));
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: service,
          ),
        ));
        await tester.pump();

        // The start is still in flight: Cancel leaves the route.
        await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
        await tester.pump();
        expect(service.cancelCalls, 0);

        // The delayed start resolves afterwards: its session is cancelled
        // (scoped to the started session id) instead of being left
        // `inProgress`.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(service.cancelCalls, 1);
        expect(service.cancelledSessionIds, ['test-session']);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'system back during startup cancels the late-started session (#1449)',
      (tester) async {
        final service = _FakeTutorService(startDelay: const Duration(seconds: 1));
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: service,
          ),
        ));
        await tester.pump();

        // PopScope vetoes the raw pop and routes back through the screen.
        await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
        await tester.pump();
        expect(service.cancelCalls, 0);

        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(service.cancelCalls, 1);
        expect(service.cancelledSessionIds, ['test-session']);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a failed image byte read clears the sending state and keeps the '
      'composer usable (#1454)',
      (tester) async {
        final previousPlatform = ImagePickerPlatform.instance;
        ImagePickerPlatform.instance = _GatedReadImagePickerPlatform(
          pickedFile: _ThrowingReadXFile(),
        );
        addTearDown(() {
          ImagePickerPlatform.instance = previousPlatform;
        });

        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(),
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Open the image source dialog and pick from the gallery.
        await tester.tap(find.byIcon(Icons.image_outlined));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Gallery'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The read failed: no uncaught error, no sending control left behind
        // and the composer accepts input again.
        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.stop_rounded), findsNothing);
        expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      },
    );

    testWidgets(
      'barrier tap does not dismiss the summary and the ended lesson stays '
      'inert (#1455)',
      (tester) async {
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(),
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        expect(find.text('Lesson Complete'), findsOneWidget);

        // Barrier tap must not close the summary.
        await tester.tapAt(const Offset(5, 5));
        await tester.pump();
        expect(find.text('Lesson Complete'), findsOneWidget);

        // The ended lesson is inert: no further message, voice, image or
        // drawing action can be started.
        expect(
          tester
              .widget<TextField>(
                find.descendant(
                  of: find.byType(ConversationInput),
                  matching: find.byType(TextField),
                ),
              )
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.image_outlined),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.draw_outlined),
              )
              .onPressed,
          isNull,
        );
      },
    );

    testWidgets('streaming loops stop consuming after the route is popped mid-stream', (tester) async {
      final tutorService = _FakeTutorService(llmService: _SlowStreamLlmService());
      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: tutorService,
        ),
      ));
      await tester.pump();
      // Let the lesson start and the greeting stream finish (2s inter-chunk delay).
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      final manager = tutorService.lastManager!;

      // Send a message; the reply streams one chunk, then pauses 2s mid-stream.
      await tester.enterText(find.byType(TextField), 'Hello tutor');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('partial tutor reply'), findsOneWidget);

      // Pop mid-stream through the back-navigation confirm dialog
      // ("Save and Exit" keeps the conversation manager alive).
      // PopScope vetoes the raw pop while a lesson is active and
      // routes it through _handleBackNavigation instead.
      await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Save and Exit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The delayed final chunk arrives after the route was popped and the
      // State disposed: the streaming loop must not consume it.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // Pre-fix, the unguarded setState after dispose threw inside the loop,
      // the catch block appended this fallback message to the conversation,
      // and the unguarded setState in the catch surfaced an uncaught error.
      expect(
        manager.messages.where((m) => m.content.contains('Response interrupted')),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'stream failure completes gracefully without setState after dispose',
      (tester) async {
        // After Result migration, ConversationManager no longer rethrows
        // stream failures: it logs and ends the turn gracefully, so
        // TutorScreen never enters its error-persist path. Disposing
        // mid-stream must still produce no exceptions.
        final tutorService = _FakeTutorService(
          llmService: _MidStreamFailureLlmService(),
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        // Lesson start + greeting stream (first stream call succeeds).
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Send a message; the reply streams one chunk, then the
        // provider stream fails (connection refused). With no rethrow,
        // the turn ends gracefully with the partial content preserved.
        await tester.enterText(find.byType(TextField), 'Hello tutor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('partial tutor reply'), findsOneWidget);

        // Dispose mid-stream; the failing stream completes in the
        // background without touching the disposed State.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'error path does not setState after dispose when the error persist completes after the route is popped',
      (tester) async {
        final persistGate = Completer<void>();
        final persistStarted = Completer<void>();
        final tutorService = _GatedPersistTutorService(
          llmService: _FailSubsequentStreamLlmService(),
          persistGate: persistGate,
          persistStarted: persistStarted,
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        // Lesson start + greeting stream (first stream call succeeds).
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Send a message; the provider stream fails immediately
        // (connection refused, nothing streamed), so
        // ConversationManager surfaces the failure to _sendText's
        // catch block.
        await tester.enterText(find.byType(TextField), 'Hello tutor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The catch block is now parked inside the error-message
        // persist (addAssistantMessage).
        await persistStarted.future;

        // The screen is disposed (session exit) while the persist
        // is still in flight.
        await tester.pumpWidget(const SizedBox());

        // The persist completes after the dispose.
        persistGate.complete();
        await tester.pump();

        // Pre-fix, the catch block ran setState on the disposed
        // State ("setState() called after dispose()").
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'error path skips the context lookup when the route is popped before the stream fails',
      (tester) async {
        final failureGate = Completer<void>();
        final tutorService = _FakeTutorService(
          llmService: _MidStreamFailureLlmService(
            beforeFailure: failureGate.future,
          ),
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        // Lesson start + greeting stream (first stream call succeeds).
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.enterText(find.byType(TextField), 'Hello tutor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        // The stream is open and paused before failing.
        expect(find.text('partial tutor reply'), findsOneWidget);

        // The screen is disposed while the stream is still open.
        await tester.pumpWidget(const SizedBox());

        // Now the provider stream fails.
        failureGate.complete();
        await tester.pump();

        // Pre-fix, the catch block looked up AppLocalizations on the
        // deactivated context and called setState after dispose.
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'image pick does not setState after dispose when the byte read completes after the route is popped',
      (tester) async {
        final readGate = Completer<void>();
        final readStarted = Completer<void>();
        final previousPlatform = ImagePickerPlatform.instance;
        ImagePickerPlatform.instance = _GatedReadImagePickerPlatform(
          pickedFile: _GatedReadXFile(
            readGate: readGate,
            readStarted: readStarted,
          ),
        );
        addTearDown(() {
          ImagePickerPlatform.instance = previousPlatform;
        });

        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(),
          ),
        ));
        await tester.pump();
        // Lesson start + greeting stream.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Open the image source dialog and pick from the gallery.
        await tester.tap(find.byIcon(Icons.image_outlined));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('Gallery'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // The picker returned the gated file; the byte read is in flight.
        await readStarted.future;

        // The screen is disposed (session exit) while the read is open.
        await tester.pumpWidget(const SizedBox());

        // The byte read completes after the dispose.
        readGate.complete();
        await tester.pump();

        // Pre-fix, the post-await path ran _beginStreamingExchange and
        // setState on the disposed State ("setState() called after
        // dispose()").
        expect(tester.takeException(), isNull);
      },
    );

    // #2513: the prerequisite dialog outcome was inverted.
    group('prerequisite dialog', () {
      Future<void> pumpTutor(
        WidgetTester tester, {
        required TutorService tutorService,
        required PrerequisiteCheckService prerequisiteService,
        TestNavigatorObserver? navigatorObserver,
      }) async {
        await tester.pumpWidget(_wrapApp(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TutorScreen(
                        topicId: 'topic-1',
                        topicTitle: 'Algebra',
                        subjectId: 'math',
                        tutorService: tutorService,
                        prerequisiteCheckService: prerequisiteService,
                      ),
                    ),
                  ),
                  child: const Text('Open tutor'),
                ),
              ),
            ),
          ),
          navigatorObserver: navigatorObserver,
        ));
        await tester.tap(find.text('Open tutor'));
        await tester.pump();
        // The loading spinner animates forever, so pump fixed durations
        // instead of pumpAndSettle while the tutor is initializing.
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
      }

      testWidgets('Continue Anyway keeps the tutor and starts the lesson',
          (tester) async {
        final tutorService = _FakeTutorService();
        final observer = TestNavigatorObserver();
        final prereq = _FakePrerequisiteCheckService(
          unmetTopics: [_prerequisiteTopic()],
        );

        await pumpTutor(
          tester,
          tutorService: tutorService,
          prerequisiteService: prereq,
          navigatorObserver: observer,
        );

        expect(prereq.checkCalls, 1);
        expect(find.text('Continue Anyway'), findsOneWidget);

        await tester.tap(find.text('Continue Anyway'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        expect(tutorService.managers, hasLength(1));
        expect(find.byType(TutorScreen), findsOneWidget);
        // Only the dialog route closed; the tutor route stayed.
        expect(observer.poppedRoutes.whereType<MaterialPageRoute>(), isEmpty);
      });

      testWidgets('Practice Prerequisites leaves the tutor without starting the lesson',
          (tester) async {
        final tutorService = _FakeTutorService();
        final observer = TestNavigatorObserver();
        final prereq = _FakePrerequisiteCheckService(
          unmetTopics: [_prerequisiteTopic()],
        );

        await pumpTutor(
          tester,
          tutorService: tutorService,
          prerequisiteService: prereq,
          navigatorObserver: observer,
        );

        await tester.tap(find.text('Practice Prerequisites'));
        await tester.pumpAndSettle();

        expect(tutorService.managers, isEmpty);
        expect(find.byType(TutorScreen), findsNothing);
        // The dialog route and then the tutor page route were popped.
        expect(
          observer.poppedRoutes.whereType<MaterialPageRoute>(),
          hasLength(1),
        );
      });
    });
  });

  group('stream lifecycle (#1204, #1357, #1448)', () {
    testWidgets(
      'clear conversation is disabled while a reply is streaming (#1204)',
      (tester) async {
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: _FakeTutorService(llmService: _SlowStreamLlmService()),
          ),
        ));
        await tester.pump();
        // Let the greeting stream finish.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.enterText(find.byType(TextField), 'Explain this');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('partial tutor reply'), findsOneWidget);

        // While streaming, the overflow entry for clearing has no action.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final clearItem = tester.widget<PopupMenuItem<AppBarAction>>(
          find.ancestor(
            of: find.byIcon(Icons.refresh),
            matching: find.byType(PopupMenuItem<AppBarAction>),
          ),
        );
        expect(clearItem.enabled, isFalse);
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pump();
        expect(find.byType(AlertDialog), findsNothing);

        // Dismiss the menu and let the stream complete.
        await tester.tapAt(const Offset(10, 10));
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        // Once the turn is over the action is available again.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.refresh));
        await tester.pump();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'discarding mid-stream stops the turn without an uncaught error (#1357)',
      (tester) async {
        final gate = Completer<void>();
        final tutorService = _StopTrackingTutorService(
          llmService: _GatedStreamLlmService(gate),
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        // Greeting stream (first call) completes immediately.
        await tester.pump(const Duration(seconds: 2));

        await tester.enterText(find.byType(TextField), 'Hello tutor');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        expect(find.text('partial tutor reply'), findsOneWidget);

        // Back → Discard and Exit while the reply is streaming.
        await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(
          find.widgetWithText(OutlinedButton, 'Discard and Exit'),
        );
        await tester.pump();
        await tester.pump();

        // The discard branch stopped the in-flight turn.
        expect(tutorService.trackingManager!.stopCalls, 1);

        // Release the late chunk while the pop transition is still running:
        // the stream handler must not dereference the nulled manager.
        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ending mid-stream stops and awaits the turn before saving (#1448)',
      (tester) async {
        final tutorService = _FakeTutorService(
          llmService: _SlowDistinctStreamLlmService(),
        );
        await tester.pumpWidget(_wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Algebra',
            subjectId: 'math',
            tutorService: tutorService,
          ),
        ));
        await tester.pump();
        // Let the greeting stream finish.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));

        await tester.enterText(find.byType(TextField), 'Explain this');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pump();
        expect(find.text('first reply chunk'), findsOneWidget);

        // End the lesson while the reply is still streaming.
        await tester.tap(find.byIcon(Icons.more_vert));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.widgetWithText(FilledButton, 'End Lesson'));
        await tester.pump();
        await tester.pump();
        expect(tutorService.endLessonCalls, 1);
        // The save ran only after the in-flight reply had been persisted:
        // its snapshot already contains the partial assistant message.
        expect(
          tutorService.managerMessagesAtEnd.single.any(
            (m) => m.role == MessageRole.tutor && m.content == 'first reply chunk',
          ),
          isTrue,
          reason: 'the streaming turn must complete before the session '
              'snapshot is taken',
        );
        expect(find.text('Lesson Complete'), findsOneWidget);

        // The delayed final chunk must not arrive after the summary.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(find.textContaining('second reply chunk'), findsNothing);
        expect(tutorService.endLessonCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });

  // #3342: the lesson summary's stat chips were a plain Row, so at the
  // supported 2.0x text scale (and in es) their intrinsic widths painted a
  // RenderFlex overflow. They are a Wrap now.
  group('text scale (#3342)', () {
    testWidgets('lesson summary dialog fits at 2.0x in es', (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final l10n = await AppLocalizations.delegate.load(const Locale('es'));

      await tester.pumpWidget(_wrapApp(
        TutorScreen(
          topicId: '',
          topicTitle: 'Algebra',
          subjectId: 'math',
          tutorService: _FakeTutorService(),
        ),
        locale: const Locale('es'),
        textScale: 2.0,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.stop_circle_outlined));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // Confirmation dialog: its only FilledButton ends the lesson.
      final confirmation = find.byType(AlertDialog);
      expect(confirmation, findsOneWidget);
      await tester.tap(
        find.descendant(of: confirmation, matching: find.byType(FilledButton)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // The summary dialog rendered (its title is localised)...
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text(l10n.lessonComplete), findsOneWidget);
      // ...without any RenderFlex overflow at 2.0x in es.
      expect(tester.takeException(), isNull);
    });
  });
}
