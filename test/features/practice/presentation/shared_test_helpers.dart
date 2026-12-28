import '../../../helpers/model_grader.dart';
import 'package:flutter/material.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart';
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider, sourceRepositoryProvider, questionVariantServiceProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/practice/presentation/screens/practice_session_screen.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/practice/services/mastery_recorder.dart';
import 'package:studyking/features/practice/services/mistake_review_service.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/data/repositories/session_draft_repository.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController, planOrchestratorProvider;
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider, voiceServiceProvider;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/core/errors/result.dart' show Result;
import 'package:studyking/features/settings/data/models/settings_box.dart' show SettingsBox;
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart' show SettingsRepository;
import 'package:studyking/core/utils/clock.dart';

import '../../../helpers/fakes.dart' show FakePlanAdherenceOrchestrator, InMemoryMasteryGraphService;

class FakeQuestionRepository extends QuestionRepository {
  final Result<List<Question>> result;

  /// Questions still present in the box but not in the current selection
  /// (e.g. answered items the spaced-repetition reload no longer serves).
  final List<Question> byIdExtra;

  FakeQuestionRepository(this.result, {this.byIdExtra = const []});

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async => result;

  @override
  Future<Result<List<Question>>> getAll() async => result;

  @override
  Future<Result<Question?>> get(String key) async {
    final list = [...?result.data, ...byIdExtra];
    try {
      return Result.success(list.firstWhere((q) => q.id == key));
    } catch (_) {
      return Result.success(null);
    }
  }
}

class FakeSessionRepository extends SessionRepository {
  final List<Session> sessions = [];

  @override
  Future<Result<void>> save(String key, Session session) async {
    sessions.add(session);
    return Result.success(null);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async => Result.success(sessions.where((s) => s.studentId == studentId).toList());

  @override
  Future<Result<Session?>> get(String key) async {
    for (final session in sessions) {
      if (session.id == key) return Result.success(session);
    }
    return Result.success(null);
  }
}

/// In-memory draft store: same key semantics as the Hive-backed repository
/// (one row per draft id, overwritten on save) without touching disk.
class FakeSessionDraftRepository extends SessionDraftRepository {
  final List<SessionDraft> drafts = [];
  int saveCount = 0;
  bool failSaves = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> save(SessionDraft draft) async {
    if (failSaves) return Result.failure('draft save failed');
    saveCount++;
    drafts.removeWhere((d) => d.id == draft.id);
    drafts.add(draft);
    return Result.success(null);
  }

  @override
  Future<Result<SessionDraft?>> get(String id) async {
    for (final draft in drafts) {
      if (draft.id == id) return Result.success(draft);
    }
    return Result.success(null);
  }

  @override
  Future<Result<List<SessionDraft>>> getForStudent(
    String studentId, {
    SessionDraftKind? kind,
    String? subjectId,
  }) async {
    return Result.success(drafts
        .where((d) =>
            d.studentId == studentId &&
            (kind == null || d.kind == kind) &&
            (subjectId == null || d.subjectId == subjectId))
        .toList());
  }

  @override
  Future<Result<void>> delete(String id) async {
    drafts.removeWhere((d) => d.id == id);
    return Result.success(null);
  }
}

class FakeSpacedRepetitionService extends SpacedRepetitionService {
  FakeSpacedRepetitionService()
      : super(
          questionRepo: FakeQuestionRepository(Result.success([])),
          attemptRepo: FakeAttemptRepository(),
        );
  final updateCalls = <UpdateNextReviewCall>[];

  @override
  Future<Result<void>> updateNextReviewDate(String questionId, double masteryLevel) async {
    updateCalls.add(UpdateNextReviewCall(questionId, masteryLevel));
    return Result.success(null);
  }

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    return Result.success(const []);
  }

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async => Result.success(0);
}

class FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async {
    return Result.success(SettingsBox());
  }

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async {
    return Result.success(null);
  }
}

class FakeSettingsController extends SettingsController {
  FakeSettingsController({super.initialSettings}) : super(FakeSettingsRepository());
}

class FakeTopicRepository extends TopicRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async => Result.success([]);
}

class FakeSourceRepository extends SourceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getAll() async => Result.success([]);

  @override
  Future<Result<List<Source>>> getBySubject(String subjectId) async => Result.success([]);
}

class FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student-id');

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class FakeMasteryRecorder extends MasteryRecorder {
  FakeMasteryRecorder()
      : super(
          masteryGraphService: FakeMasteryGraphService(),
          srEngine: SpacedRepetitionEngine(),
          attemptRepo: FakeAttemptRepository(),
          questionRepo: FakeQuestionRepository(Result.success([])),
        );

  @override
  Future<Result<void>> recordAttempt({
    required String studentId,
    required String questionId,
    required String subjectId,
    required String topicId,
    required bool isCorrect,
    required int timeSpentMs,
    required int confidence,
    required String userAnswer,
    DateTime? timestamp,
    String? attemptId,
  }) async {
    return Result.success(null);
  }
}

class FakeAttemptRepository extends AttemptRepository {
  FakeAttemptRepository() : super();
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async => Result.success([]);
  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(String studentId, String subjectId) async => Result.success([]);
  @override
  Future<Result<StudentAttempt?>> get(String key) async => Result.success(null);
}

class FakeMasteryGraphService extends InMemoryMasteryGraphService {
  @override
  Future<Result<void>> init() async => Result.success(null);
  @override
  Future<Result<void>> recordAttempt({required String studentId, required String topicId, required String questionId, required bool isCorrect, required int confidence, required int timeSpentMs, String? subtopicId, String? subjectId, DateTime? sm2NextReview, DateTime? now}) async => Result.success(null);
}

class FakeReadinessScorer extends ReadinessScorer {
  final List<List<Question>> scoreCalls = [];
  final List<ScoredQuestion>? overrideScoreResult;

  FakeReadinessScorer([this.overrideScoreResult]) : super();

  @override
  Future<Result<List<ScoredQuestion>>> scoreQuestions(
    List<Question> questions,
  ) async {
    scoreCalls.add(List.of(questions));
    if (overrideScoreResult != null) return Result.success(overrideScoreResult!);
    // Return in reverse order with distinct scores so ordering is observable.
    final reversed = List<Question>.of(questions.reversed);
    return Result.success(
      reversed
          .asMap()
          .entries
          .map((e) => ScoredQuestion(
              question: e.value, score: (e.key + 1).toDouble()))
          .toList(),
    );
  }
}

class _DummyLlmService implements LlmService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeQuestionVariantService extends QuestionVariantService {
  FakeQuestionVariantService()
      : super(
          questionRepo: FakeQuestionRepository(Result.success([])),
          llmService: _DummyLlmService(),
          modelId: 'test',
        );

  @override
  Future<Result<Question>> selectVariantForRetry(Question question, {String? excludeVariantId}) async {
    return Result.success(question);
  }
}

class FakeMistakeReviewService extends MistakeReviewService {
  FakeMistakeReviewService() : super(attemptRepo: FakeAttemptRepository(), questionRepo: FakeQuestionRepository(Result.success([])));
  @override
  Future<Result<List<MistakeEntry>>> getMistakesFromSession({required String studentId, required String subjectId, DateTime? after}) async => Result.success([]);
}

class FakeVoiceService extends VoiceService {
  FakeVoiceService() : super(platform: TargetPlatform.linux);
  @override
  bool get isAvailable => false;
  @override
  bool get isListening => false;
  @override
  Stream<String> get transcribedText => const Stream.empty();
}

class UpdateNextReviewCall {
  final String questionId;
  final double masteryLevel;
  UpdateNextReviewCall(this.questionId, this.masteryLevel);
}

Question question({
  required String id,
  required String text,
  required QuestionType type,
  required String markschemeText,
  String subjectId = 'subject-a',
  String topicId = 'topic-a',
  List<String> options = const [],
  List<String> sourceIds = const [],
}) {
  final now = DateTime.utc(2024, 1, 1);
  return Question(
    id: id,
    text: text,
    type: type,
    subjectId: subjectId,
    topicId: topicId,
    markscheme: Markscheme(questionId: id, correctAnswer: markschemeText),
    options: options,
    sourceIds: sourceIds,
    createdAt: now,
    updatedAt: now,
  );
}

Widget sessionApp({
  required Result<List<Question>> result,
  String? topicId,
  String? sourceId,
  int? questionCount,
  NavigatorObserver? observer,
  SessionRepository? sessionRepo,
  SpacedRepetitionService? srService,
  MasteryRecorder? masteryRecorder,
  bool isSpacedRepetition = false,
  List<String>? orderedQuestionIds,
  QuestionRepository? questionRepository,
  QuestionVariantService? variantService,
  ReadinessScorer? readinessScorer,
  RouteFactory? onGenerateRoute,
  MistakeReviewService? mistakeReviewService,
  VoiceService? voiceService,
  PlanAdherenceOrchestrator? planOrchestrator,
  Clock? clock,
  LlmAnswerEvaluator? llmEvaluator,
  SessionDraftRepository? draftRepo,
  SettingsController? settingsController,
  StudyCapGuard? capGuard,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => settingsController ?? FakeSettingsController()),
      questionRepositoryProvider.overrideWithValue(
        questionRepository ?? FakeQuestionRepository(result),
      ),
      sourceRepositoryProvider.overrideWithValue(FakeSourceRepository()),
      topicRepositoryProvider.overrideWithValue(FakeTopicRepository()),
      studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
      masteryRecorderProvider.overrideWithValue(masteryRecorder ?? FakeMasteryRecorder()),
      llmAnswerEvaluatorProvider.overrideWithValue(llmEvaluator ?? WidgetTestGrader()),
      mistakeReviewServiceProvider.overrideWithValue(mistakeReviewService ?? FakeMistakeReviewService()),
      questionVariantServiceProvider.overrideWithValue(
        variantService ?? FakeQuestionVariantService(),
      ),
      voiceServiceProvider.overrideWithValue(voiceService ?? FakeVoiceService()),
      // Default to a fake: the real orchestrator writes to Hive boxes that
      // are not open under test, which would stall completion now that the
      // adherence write is awaited before the results screen (#1354).
      planOrchestratorProvider.overrideWithValue(
        planOrchestrator ?? FakePlanAdherenceOrchestrator(),
      ),
      attemptRepositoryProvider.overrideWithValue(FakeAttemptRepository()),
      sessionRepositoryProvider.overrideWithValue(sessionRepo ?? FakeSessionRepository()),
      if (capGuard != null)
        studyCapGuardProvider.overrideWithValue(capGuard),
      sessionDraftRepositoryProvider
          .overrideWithValue(draftRepo ?? FakeSessionDraftRepository()),
      if (clock != null) practiceClockProvider.overrideWithValue(clock),
      if (srService != null)
        spacedRepetitionServiceProvider.overrideWithValue(srService)
      else
        spacedRepetitionServiceProvider.overrideWithValue(FakeSpacedRepetitionService()),
      if (readinessScorer != null)
        readinessScorerProvider.overrideWithValue(readinessScorer)
      else
        readinessScorerProvider.overrideWithValue(FakeReadinessScorer()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: observer == null ? const [] : [observer],
      onGenerateRoute: onGenerateRoute,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PracticeSessionScreen(
                    args: PracticeSessionArgs(
                      subjectId: 'subject-a',
                      topicId: topicId,
                      sourceId: sourceId,
                      questionCount: questionCount,
                      isSpacedRepetition: isSpacedRepetition,
                      orderedQuestionIds: orderedQuestionIds,
                    ),
                  ),
                ),
              ),
              child: const Text('Open Session'),
            ),
          ),
        ),
      ),
    ),
  );
}
