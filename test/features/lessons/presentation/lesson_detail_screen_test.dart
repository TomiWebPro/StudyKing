import '../../../helpers/model_grader.dart';
import 'package:studyking/core/providers/llm_providers.dart' show llmAnswerEvaluatorProvider;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider;
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/lessons/services/lesson_study_recorder.dart';
import 'package:studyking/features/lessons/presentation/lesson_detail_screen.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_block_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';
import 'package:studyking/features/teaching/services/lesson_recap_service.dart';
import 'package:studyking/features/teaching/providers/teaching_providers.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _StubLlmService extends LlmService {
  _StubLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: '',
          ),
          httpClient: MockClient((request) async => http.Response('{}', 200)),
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
      Result.success('{}');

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
  }) async* {}
}

class _FakeLessonRecapRepository extends LessonRecapRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeLessonRecapService extends LessonRecapService {
  LessonRecapModel? recap;
  String? error;
  bool throwOnGet = false;
  int calls = 0;

  _FakeLessonRecapService(this.recap, {this.error})
      : super(
          llmService: _StubLlmService(),
          modelId: 'model-1',
          repository: _FakeLessonRecapRepository(),
          localeName: 'en',
        );

  @override
  Future<Result<LessonRecapModel?>> getRecapForLesson(String lessonId) async {
    calls++;
    if (throwOnGet) throw Exception('recap read crashed');
    final failure = error;
    if (failure != null) return Result.failure(failure);
    return Result.success(recap);
  }
}

class _FakeLessonRepository extends LessonRepository {
  final List<Lesson> _lessons;
  bool shouldThrow = false;
  bool failGet = false;
  String getFailureMessage = 'Simulated read failure';
  bool failLoad = false;

  _FakeLessonRepository({List<Lesson>? lessons}) : _lessons = lessons ?? [];

  @override
  Future<Result<Lesson?>> get(String id) async {
    if (shouldThrow) throw Exception('Simulated DB error');
    if (failGet) return Result.failure(getFailureMessage);
    if (failLoad) return Result.failure('Unavailable');
    return Result.success(_lessons.where((l) => l.id == id).firstOrNull);
  }

  @override
  Future<Result<List<Lesson>>> getAll() async => Result.success(_lessons);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Lesson lesson) async => Result.success(null);

  @override
  Future<Result<void>> setValidationStatus(
    String lessonId,
    ValidationStatus status,
  ) async {
    final index = _lessons.indexWhere((l) => l.id == lessonId);
    if (index < 0) return Result.failure('Lesson_not_found');
    _lessons[index] = _lessons[index].copyWith(validationStatus: status);
    return Result.success(null);
  }
}

class _FakeSessionRepository extends SessionRepository {
  /// The box a restarted app reopens: rows are keyed by session id, exactly
  /// like the Hive box the repository persists to.
  final Map<String, Session> saved = {};

  @override
  Future<Result<void>> save(String key, Session item) async {
    saved[key] = item;
    return Result.success(null);
  }
}

/// Runs the real checkpoint path over a fake session box, so a terminated
/// visit's row can be read back exactly as a restarted app would; only the
/// final record is stubbed (it owns mastery/plan side effects).
class _CheckpointingLessonStudyRecorder extends LessonStudyRecorder {
  _CheckpointingLessonStudyRecorder(this.sessionRepo)
      : super(
          sessionRepository: sessionRepo,
          masteryService: MasteryGraphService(),
          planOrchestrator: PlanAdherenceOrchestrator(),
        );

  final _FakeSessionRepository sessionRepo;
  final List<Map<String, dynamic>> recorded = [];

  @override
  Future<Result<void>> recordStudy({
    required String studentId,
    required Lesson lesson,
    required String? subjectId,
    required Duration elapsed,
    required List<LessonStudyOutcome> outcomes,
    String? checkpointSessionId,
  }) async {
    recorded.add({'checkpointSessionId': checkpointSessionId});
    return Result.success(null);
  }
}

class _FakeLessonStudyRecorder extends LessonStudyRecorder {
  _FakeLessonStudyRecorder()
      : super(
          sessionRepository: SessionRepository(),
          masteryService: MasteryGraphService(),
          planOrchestrator: PlanAdherenceOrchestrator(),
        );

  final List<Map<String, dynamic>> recorded = [];
  final List<Map<String, dynamic>> checkpoints = [];

  @override
  Future<Result<void>> checkpointStudy({
    required String sessionId,
    required String studentId,
    required Lesson lesson,
    required String? subjectId,
    required Duration elapsed,
    required List<LessonStudyOutcome> outcomes,
  }) async {
    checkpoints.add({
      'sessionId': sessionId,
      'studentId': studentId,
      'lesson': lesson,
      'subjectId': subjectId,
      'elapsed': elapsed,
      'outcomes': outcomes,
    });
    return Result.success(null);
  }

  @override
  Future<Result<void>> recordStudy({
    required String studentId,
    required Lesson lesson,
    required String? subjectId,
    required Duration elapsed,
    required List<LessonStudyOutcome> outcomes,
    String? checkpointSessionId,
  }) async {
    recorded.add({
      'studentId': studentId,
      'lesson': lesson,
      'subjectId': subjectId,
      'elapsed': elapsed,
      'outcomes': outcomes,
      'checkpointSessionId': checkpointSessionId,
    });
    return Result.success(null);
  }
}

Widget _buildTestApp({
  required LessonDetailArgs args,
  List<Lesson>? lessons,
  bool shouldThrow = false,
  LessonRecapModel? recap,
  String? recapError,
  _FakeLessonRecapService? recapService,
  TestNavigatorObserver? navigatorObserver,
  _FakeLessonRepository? repo,
  LessonStudyRecorder? studyRecorder,
  double textScale = 1.0,
  void Function(PracticeSessionArgs)? onPracticeArgs,
}) {
  final lessonRepo = repo ?? _FakeLessonRepository(lessons: lessons);
  lessonRepo.shouldThrow = shouldThrow;
  return ProviderScope(
    overrides: [
      llmAnswerEvaluatorProvider.overrideWithValue(WidgetTestGrader()),
      lessonRepositoryProvider.overrideWithValue(lessonRepo),
      lessonRecapServiceProvider.overrideWithValue(
        recapService ?? _FakeLessonRecapService(recap, error: recapError),
      ),
      studentIdValueProvider.overrideWithValue('test-student'),
      lessonStudyRecorderProvider
          .overrideWithValue(studyRecorder ?? _FakeLessonStudyRecorder()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: LessonDetailScreen(args: args),
        ),
      ),
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.tutor) {
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Tutor')),
          );
        }
        if (settings.name == AppRoutes.practiceSession) {
          final practiceArgs = settings.arguments;
          if (practiceArgs is PracticeSessionArgs) {
            onPracticeArgs?.call(practiceArgs);
          }
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Practice')),
          );
        }
        return null;
      },
    ),
  );
}

Lesson _createLesson({
  String id = 'l1',
  String subjectId = 's1',
  String title = 'Algebra',
  List<LessonBlock>? blocks,
  GeneratedBy generatedBy = GeneratedBy.manual,
  ValidationStatus validationStatus = ValidationStatus.pending,
}) {
  return Lesson(
    id: id,
    subjectId: subjectId,
    title: title,
    topicId: 't1',
    blocks: blocks ?? [
      LessonBlock(id: 'b1', subjectId: subjectId, lessonId: id,
          type: LessonBlockType.text, content: 'Content', order: 0),
    ],
    generatedBy: generatedBy,
    validationStatus: validationStatus,
    createdAt: DateTime.now(),
  );
}

LessonRecapModel _recap() => LessonRecapModel(
      id: 'r1',
      sessionId: 's1',
      lessonId: 'l1',
      studentId: 'st',
      subjectId: 's1',
      topicId: 't1',
      topicTitle: 'Algebra',
      topicsCovered: const ['linear equations'],
      struggles: const ['fractions'],
      homework: const ['practice set 3'],
      summary: 'We covered the basics of algebra step by step.',
      accuracy: 0.8,
      questionCount: 5,
      correctCount: 4,
      confidenceRating: 4,
      participationMessages: 12,
      generatedAt: DateTime(2026, 1, 1),
    );

/// Delivers a lifecycle change the same way the engine does, so the
/// screen's [WidgetsBindingObserver] sees a real app pause.
Future<void> _sendLifecycle(WidgetTester tester, AppLifecycleState state) async {
  final data = const StringCodec().encodeMessage(state.toString());
  await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage('flutter/lifecycle', data, (_) {});
  await tester.pump();
}

void main() {
  group('LessonDetailScreen', () {
    testWidgets('shows loading indicator when lesson is null', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [],
      ));

      expect(find.byType(CardListSkeleton), findsOneWidget);
    });

    testWidgets('displays lesson title in AppBar', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(title: 'Introduction to Algebra'),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('Introduction to Algebra'), findsOneWidget);
    });

    testWidgets('displays all blocks with correct icons and localized titles', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(blocks: [
            LessonBlock(id: 'b1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.text, content: 'Text explanation', order: 0),
            LessonBlock(id: 'b2', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.example, content: 'Example content', order: 1),
            LessonBlock(id: 'b3', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.exercise, content: 'Exercise content', order: 2),
            LessonBlock(id: 'b4', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.slide, content: 'Slide content', order: 3),
            LessonBlock(id: 'b5', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.quiz, content: 'Quiz content', order: 4),
            LessonBlock(id: 'b6', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.summary, content: 'Summary content', order: 5),
          ]),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('Text explanation'), findsOneWidget);
      expect(find.text('Example content'), findsOneWidget);
      expect(find.text('Exercise content'), findsOneWidget);

      expect(find.byIcon(Icons.description), findsOneWidget);
      expect(find.byIcon(Icons.lightbulb), findsOneWidget);
      expect(find.byIcon(Icons.edit_note), findsOneWidget);

      expect(find.text('Explanation'), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
      expect(find.text('Exercise'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -800));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Quiz content'), findsOneWidget);
      expect(find.text('Summary content'), findsOneWidget);
      expect(find.byIcon(Icons.quiz_outlined), findsOneWidget);
      expect(find.byIcon(Icons.checklist), findsOneWidget);
      expect(find.text('Slide'), findsOneWidget);
    });

    testWidgets('displays timer starting at 00:00', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('00:00'), findsOneWidget);
    });

    testWidgets('timer updates after one second', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('00:01'), findsOneWidget);
    });

    testWidgets('timer continues incrementing', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));

      expect(find.text('00:05'), findsOneWidget);
    });

    testWidgets('dispose cancels the timer', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('00:03'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));

      expect(find.text('00:03'), findsNothing);
    });

    // #2475: lesson study must reach the shared recorder (session minutes,
    // answer counts, mastery) instead of being discarded on dispose.
    testWidgets('records studied lesson minutes on leave', (tester) async {
      final recorder = _FakeLessonStudyRecorder();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
          subjectId: 's1',
        ),
        lessons: [_createLesson()],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(recorder.recorded, hasLength(1));
      final record = recorder.recorded.single;
      expect(record['studentId'], 'test-student');
      expect((record['lesson'] as Lesson).id, 'l1');
      expect(record['subjectId'], 's1');
      expect(record['elapsed'], const Duration(seconds: 3));
      expect(record['outcomes'], isEmpty);
    });

    testWidgets('quiz answer is recorded as a graded outcome', (tester) async {
      final recorder = _FakeLessonStudyRecorder();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(blocks: [
            LessonBlock(id: 'q1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.quiz,
                content: 'Capital of France?\n- Paris\n- Rome',
                answerKey: 'Paris', order: 0),
          ]),
        ],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(recorder.recorded, hasLength(1));
      final outcomes =
          recorder.recorded.single['outcomes'] as List<LessonStudyOutcome>;
      expect(outcomes, hasLength(1));
      expect(outcomes.single.blockId, 'q1');
      expect(outcomes.single.isCorrect, isTrue);
    });

    testWidgets('exercise answer with an answer key is recorded as graded',
        (tester) async {
      final recorder = _FakeLessonStudyRecorder();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(blocks: [
            LessonBlock(id: 'e1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.exercise,
                content: 'What is 6 x 7?', answerKey: '42', order: 0),
          ]),
        ],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '42');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(recorder.recorded, hasLength(1));
      final outcomes =
          recorder.recorded.single['outcomes'] as List<LessonStudyOutcome>;
      expect(outcomes, hasLength(1));
      expect(outcomes.single.blockId, 'e1');
      expect(outcomes.single.isCorrect, isTrue);
    });

    // #3569: a paused app can be killed without dispose(), so the running
    // visit is checkpointed first and the final record replaces that row.
    testWidgets('checkpoints the running visit on app pause', (tester) async {
      final recorder = _FakeLessonStudyRecorder();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
          subjectId: 's1',
        ),
        lessons: [_createLesson()],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));

      await _sendLifecycle(tester, AppLifecycleState.paused);

      expect(recorder.checkpoints, hasLength(1));
      final checkpoint = recorder.checkpoints.single;
      expect(checkpoint['studentId'], 'test-student');
      expect((checkpoint['lesson'] as Lesson).id, 'l1');
      expect(checkpoint['subjectId'], 's1');
      expect(checkpoint['elapsed'], const Duration(seconds: 3));
      expect(checkpoint['outcomes'], isEmpty);

      await _sendLifecycle(tester, AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    // #3569: `hidden` is the desktop minimize state and is synthesized before
    // `paused` on mobile, so one handler covers both platforms.
    testWidgets('checkpoints on hidden (desktop minimize, mobile pre-pause)',
        (tester) async {
      final recorder = _FakeLessonStudyRecorder();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      await _sendLifecycle(tester, AppLifecycleState.hidden);

      expect(recorder.checkpoints, hasLength(1));
      expect(recorder.checkpoints.single['elapsed'], const Duration(seconds: 2));

      await _sendLifecycle(tester, AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    // #3569 acceptance: two answered blocks, process termination without
    // dispose(), and the row a restarted app reads back from the box.
    testWidgets('two answered blocks survive termination without dispose',
        (tester) async {
      final sessionRepo = _FakeSessionRepository();
      final recorder = _CheckpointingLessonStudyRecorder(sessionRepo);
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
          subjectId: 's1',
        ),
        lessons: [
          _createLesson(blocks: [
            LessonBlock(id: 'q1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.quiz,
                content: 'Capital of France?\n- Paris\n- Rome',
                answerKey: 'Paris', order: 0),
            LessonBlock(id: 'q2', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.quiz,
                content: 'Largest planet?\n- Jupiter\n- Mars',
                answerKey: 'Jupiter', order: 1),
          ]),
        ],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer').first);
      await tester.pump();
      await tester.ensureVisible(find.text('Jupiter'));
      await tester.tap(find.text('Jupiter'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer').last);
      await tester.pump();

      // The process is killed: no unmount, no dispose().
      await _sendLifecycle(tester, AppLifecycleState.detached);

      // A restarted app reopens the same box: one running row keeps both
      // answered blocks and the studied time.
      expect(sessionRepo.saved, hasLength(1));
      final session = sessionRepo.saved.values.single;
      expect(session.status, SessionStatus.inProgress);
      expect(session.completed, isFalse);
      expect(session.endTime, isNull);
      expect(session.questionsAnswered, 2);
      expect(session.correctAnswers, 2);
      expect(session.lessonIds, ['l1']);
      expect(session.sourceId, 'l1');
      // No final record ran: the visit was terminated, not left.
      expect(recorder.recorded, isEmpty);
    });

    testWidgets('checkpoints after an answered block and finalizes the same '
        'session row', (tester) async {
      final recorder = _FakeLessonStudyRecorder();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(blocks: [
            LessonBlock(id: 'q1', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.quiz,
                content: 'Capital of France?\n- Paris\n- Rome',
                answerKey: 'Paris', order: 0),
          ]),
        ],
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));

      await tester.tap(find.text('Paris'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Submit Answer'));
      await tester.pump();

      expect(recorder.checkpoints, isNotEmpty);
      final checkpoint = recorder.checkpoints.last;
      final outcomes = checkpoint['outcomes'] as List<LessonStudyOutcome>;
      expect(outcomes.single.blockId, 'q1');
      expect(outcomes.single.isCorrect, isTrue);
      final checkpointSessionId = checkpoint['sessionId'];

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(recorder.recorded, hasLength(1));
      expect(
        recorder.recorded.single['checkpointSessionId'],
        checkpointSessionId,
      );
    });

    testWidgets('shows empty blocks state with generating message and refresh button', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(blocks: []),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.hourglass_top), findsOneWidget);
      expect(find.text('Generating...'), findsOneWidget);
      expect(find.text('In Progress'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('empty blocks retry refreshes the lesson', (tester) async {
      final repo = _FakeLessonRepository(lessons: [
        _createLesson(id: 'l1', title: 'Initial', blocks: []),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonRepositoryProvider.overrideWithValue(repo),
            lessonRecapServiceProvider.overrideWithValue(_FakeLessonRecapService(null)),
            studentIdValueProvider.overrideWithValue('test-student'),
            lessonStudyRecorderProvider.overrideWithValue(_FakeLessonStudyRecorder()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const Scaffold(
              body: LessonDetailScreen(
                args: LessonDetailArgs(
                  lessonId: 'l1', topicId: 't1', topicTitle: 'Algebra',
                ),
              ),
            ),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.tutor) {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('Tutor')),
                );
              }
              return null;
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Generating...'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Initial'), findsOneWidget);
      // Dispose to cancel periodic timer and avoid pending timer error
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('renders lesson recap card when a recap exists', (tester) async {
      final recap = LessonRecapModel(
        id: 'r1',
        sessionId: 's1',
        lessonId: 'l1',
        studentId: 'st',
        subjectId: 's1',
        topicId: 't1',
        topicTitle: 'Algebra',
        topicsCovered: ['linear equations'],
        struggles: ['fractions'],
        homework: ['practice set 3'],
        summary: 'We covered the basics of algebra step by step.',
        accuracy: 0.8,
        questionCount: 5,
        correctCount: 4,
        confidenceRating: 4,
        participationMessages: 12,
        generatedAt: DateTime(2026, 1, 1),
      );
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recap: recap,
      ));
      await tester.pumpAndSettle();

      expect(find.text('How the class went'), findsOneWidget);
      expect(find.text('Topics covered'), findsOneWidget);
      expect(find.text('linear equations'), findsOneWidget);
      expect(find.text('Struggles & misconceptions'), findsOneWidget);
      expect(find.text('fractions'), findsOneWidget);
      expect(find.text('Homework & practice'), findsOneWidget);
      expect(find.text('practice set 3'), findsOneWidget);
      expect(find.text('Accuracy'), findsOneWidget);
      expect(find.text('80.0%'), findsOneWidget);
    });

    testWidgets('formats the recap participation count with grouping digits', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          args: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
          lessons: [_createLesson()],
          recap: _recap().copyWith(participationMessages: 1234),
        ),
      );
      await tester.pumpAndSettle();

      // 1234 must render as the locale-grouped "1,234", not the raw "1234".
      expect(find.text('1,234'), findsOneWidget);
      expect(find.text('1234'), findsNothing);
    });

    testWidgets('does not render recap card when none exists', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recap: null,
      ));
      await tester.pumpAndSettle();

      expect(find.text('How the class went'), findsNothing);
    });

    testWidgets('recap card offers a practice action for assigned homework',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recap: _recap(),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Practise this topic'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('recap practice action starts topic-scoped spaced repetition practice',
        (tester) async {
      PracticeSessionArgs? captured;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
          subjectId: '',
        ),
        lessons: [_createLesson(subjectId: 'lesson-subject')],
        recap: _recap(),
        onPracticeArgs: (args) => captured = args,
      ));
      await tester.pumpAndSettle();

      final cta = find.text('Practise this topic');
      await tester.ensureVisible(cta);
      await tester.pumpAndSettle();
      await tester.tap(cta);
      await tester.pumpAndSettle();

      expect(find.text('Practice'), findsOneWidget);
      expect(captured, isNotNull);
      expect(captured!.subjectId, 'lesson-subject');
      expect(captured!.topicId, 't1');
      expect(captured!.isSpacedRepetition, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    // #3669: the practice route records its own session, so the lesson timer
    // must not keep counting the same minutes while it is on top.
    testWidgets('lesson timer pauses while recap practice route is open',
        (tester) async {
      final recorder = _FakeLessonStudyRecorder();

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recap: _recap(),
        studyRecorder: recorder,
      ));
      await tester.pumpAndSettle();

      // 3 seconds of foreground lesson time.
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('00:03'), findsOneWidget);

      // Open practice and stay there for 10 seconds.
      final cta = find.text('Practise this topic');
      await tester.ensureVisible(cta);
      await tester.pumpAndSettle();
      await tester.tap(cta);
      await tester.pumpAndSettle();
      expect(find.text('Practice'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));

      // Back in the lesson the timer resumes from 3 seconds, not 13.
      Navigator.of(tester.element(find.text('Practice'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('00:03'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('00:05'), findsOneWidget);

      // The recorded lesson session excludes the practice interval.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(recorder.recorded, hasLength(1));
      expect(recorder.recorded.single['elapsed'], const Duration(seconds: 5));
    });

    testWidgets('shows teaching mode icon button in app bar', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.smart_toy_outlined), findsOneWidget);
    });

    testWidgets('shows timer and teaching mode button in bottom bar', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.byType(BottomAppBar), findsOneWidget);
      expect(find.byIcon(Icons.smart_toy), findsOneWidget);
    });

    testWidgets('the tutor button in the bottom bar keeps its full height', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final size in const [Size(375, 800), Size(800, 900), Size(1440, 900)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(_buildTestApp(
          args: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
          lessons: [_createLesson()],
        ));
        await tester.pumpAndSettle();
        final button = find.descendant(
          of: find.byType(BottomAppBar),
          matching: find.byType(FilledButton),
        );
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48), reason: '$size');
      }
    });

    testWidgets('shows error snackbar with retry when load fails', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        shouldThrow: true,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Retry'), findsAtLeastNWidgets(1));
    });

    testWidgets('shows error screen with error icon and buttons when load fails', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        shouldThrow: true,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Failed to load lesson. Please check your connection and try again.'), findsOneWidget);
      expect(find.text('Go Back'), findsOneWidget);
      expect(find.text('Retry'), findsAtLeastNWidgets(1));
      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('Go Back on error screen navigates back', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        shouldThrow: true,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Go Back'));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsNothing);
    });

    // #376: a failed Result must not be masked as an endless skeleton, and
    // it must not start the lesson timer.
    testWidgets('failing lesson read shows error with retry instead of an endless skeleton',
        (tester) async {
      final repo = _FakeLessonRepository(lessons: [_createLesson()])
        ..failLoad = true;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CardListSkeleton), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        find.text(
            'Failed to load lesson. Please check your connection and try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('retry after a failed lesson read loads the lesson',
        (tester) async {
      final repo = _FakeLessonRepository(
        lessons: [_createLesson(title: 'Recovered Lesson')],
      )..failLoad = true;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      repo.failLoad = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Recovered Lesson'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('timer does not start when the lesson read fails',
        (tester) async {
      final repo = _FakeLessonRepository(lessons: [_createLesson()])
        ..failLoad = true;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Two seconds pass while the read is failing: a timer started on the
      // failure would accumulate them and show 00 02 after the retry.
      await tester.pump(const Duration(seconds: 2));

      repo.failLoad = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('00:00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('Retry on error screen reloads lesson', (tester) async {
      final repo = _FakeLessonRepository(lessons: [
        _createLesson(title: 'Retried Lesson'),
      ]);
      repo.shouldThrow = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonRepositoryProvider.overrideWithValue(repo),
            lessonRecapServiceProvider.overrideWithValue(_FakeLessonRecapService(null)),
            studentIdValueProvider.overrideWithValue('test-student'),
            lessonStudyRecorderProvider.overrideWithValue(_FakeLessonStudyRecorder()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) => const Scaffold(
                body: LessonDetailScreen(
                  args: LessonDetailArgs(
                    lessonId: 'l1',
                    topicId: 't1',
                    topicTitle: 'Algebra',
                  ),
                ),
              ),
            ),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.tutor) {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('Tutor')),
                );
              }
              return null;
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      repo.shouldThrow = false;
      await tester.tap(find.text('Retry').first);
      await tester.pumpAndSettle();

      expect(find.text('Retried Lesson'), findsOneWidget);
    });

    testWidgets('navigates to tutor screen from app bar teaching mode button', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Tutor'), findsOneWidget);
    });

    testWidgets('navigates to tutor screen from bottom bar teaching mode button', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.smart_toy));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Tutor'), findsOneWidget);
    });

    testWidgets('navigator pushes tutor route on teaching mode tap', (tester) async {
      final observer = TestNavigatorObserver();

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.any((r) => r.settings.name == '/tutor'),
        isTrue,
      );
    });

    testWidgets('navigator pops tutor on system back', (tester) async {
      final observer = TestNavigatorObserver();

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(),
        ],
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, hasLength(1));
    });

    // #1853: the tutor stores its recap under the opened lesson id, so the
    // detail screen must re-read it when the tutor route pops instead of
    // requiring the student to leave and re-enter the screen.
    testWidgets('returning from the tutor reloads the lesson and shows its recap',
        (tester) async {
      final recapService = _FakeLessonRecapService(null);

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recapService: recapService,
      ));
      await tester.pumpAndSettle();

      expect(find.text('How the class went'), findsNothing);

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Tutor'), findsOneWidget);

      // The tutor session stored a recap under this lesson while it ran.
      recapService.recap = _recap();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Tutor'), findsNothing);
      expect(find.text('How the class went'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('shows PopScope confirmation dialog when timer is running on back', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(lessonId: 'l1', topicId: 't1', topicTitle: 'Algebra'),
        lessons: [_createLesson()],
      ));
      await tester.pumpAndSettle();
      expect(find.text('00:00'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('00:01'), findsOneWidget);
      // Directly invoke PopScope's onPop to avoid Navigator.push harness hang
      final popScopes = tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).cast<PopScope>().toList();
      expect(popScopes, isNotEmpty);
      final target = popScopes.firstWhere((p) => p.canPop == false, orElse: () => popScopes.first);
      target.onPopInvokedWithResult?.call(false, null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('You have an active lesson timer. Leave anyway?'), findsOneWidget);
      expect(find.text('Leave anyway'), findsWidgets);
      expect(find.text('Cancel'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('PopScope dialog Leave anyway pops the route', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(lessonId: 'l1', topicId: 't1', topicTitle: 'Algebra'),
        lessons: [_createLesson()],
      ));
      await tester.pumpAndSettle();
      expect(find.text('00:00'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('00:01'), findsOneWidget);
      final popScopes = tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).cast<PopScope>().toList();
      expect(popScopes, isNotEmpty);
      final target = popScopes.firstWhere((p) => p.canPop == false, orElse: () => popScopes.first);
      target.onPopInvokedWithResult?.call(false, null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('You have an active lesson timer. Leave anyway?'), findsOneWidget);
      await tester.tap(find.text('Leave anyway').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('You have an active lesson timer. Leave anyway?'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('PopScope dialog Cancel dismisses the dialog', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(lessonId: 'l1', topicId: 't1', topicTitle: 'Algebra'),
        lessons: [_createLesson()],
      ));
      await tester.pumpAndSettle();
      expect(find.text('00:00'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('00:01'), findsOneWidget);
      final popScopes = tester.widgetList(find.byWidgetPredicate((w) => w is PopScope)).cast<PopScope>().toList();
      expect(popScopes, isNotEmpty);
      final target = popScopes.firstWhere((p) => p.canPop == false, orElse: () => popScopes.first);
      target.onPopInvokedWithResult?.call(false, null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('You have an active lesson timer. Leave anyway?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('uses lesson subjectId when args.subjectId is empty', (tester) async {
      TutorArgs? capturedArgs;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lessonRepositoryProvider.overrideWithValue(_FakeLessonRepository(lessons: [
              _createLesson(subjectId: 'lesson-subject'),
            ])),
            lessonRecapServiceProvider.overrideWithValue(_FakeLessonRecapService(null)),
            studentIdValueProvider.overrideWithValue('test-student'),
            lessonStudyRecorderProvider.overrideWithValue(_FakeLessonStudyRecorder()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Builder(
              builder: (context) => const Scaffold(
                body: LessonDetailScreen(
                  args: LessonDetailArgs(
                    lessonId: 'l1',
                    topicId: 't1',
                    topicTitle: 'Algebra',
                    subjectId: '',
                  ),
                ),
              ),
            ),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.tutor && settings.arguments is TutorArgs) {
                capturedArgs = settings.arguments as TutorArgs;
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => const Scaffold(body: Text('Tutor')),
                );
              }
              return null;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.smart_toy_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(capturedArgs, isNotNull);
      expect(capturedArgs!.subjectId, 'lesson-subject');
      // #1853: the opened lesson id rides along so the tutor reuses it.
      expect(capturedArgs!.lessonId, 'l1');
      expect(capturedArgs!.byCall, isFalse);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Tutor'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Lesson by call'));
      await tester.pumpAndSettle();
      expect(capturedArgs!.byCall, isTrue);
      expect(capturedArgs!.lessonId, 'l1');
    });
    testWidgets('shows unreviewed marker and approve action for AI-generated lesson', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(generatedBy: GeneratedBy.ai),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('AI-generated · not yet reviewed'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('approved AI-generated lesson shows no unreviewed marker', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(
            generatedBy: GeneratedBy.ai,
            validationStatus: ValidationStatus.approved,
          ),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('AI-generated · not yet reviewed'), findsNothing);
      expect(find.text('Approve'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('approving a lesson hides the marker and persists approved status', (tester) async {
      final repo = _FakeLessonRepository(lessons: [
        _createLesson(generatedBy: GeneratedBy.ai),
      ]);

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();

      expect(find.text('AI-generated · not yet reviewed'), findsNothing);
      expect(find.text('Lesson approved'), findsOneWidget);
      final stored = await repo.get('l1');
      expect(stored.data!.validationStatus, ValidationStatus.approved);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  // #950: opening a slide from lesson detail must reach the multi-slide
  // viewer (page indicators + next/prev) with the tapped slide first.
  group('slide viewer from lesson detail (#950)', () {
    LessonBlock slide(String id, String content, int order) => LessonBlock(
          id: id,
          subjectId: 's1',
          lessonId: 'l1',
          type: LessonBlockType.slide,
          content: content,
          order: order,
        );

    testWidgets('tapping second slide opens viewer at 2 / 3 and next '
        'swipes to third', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [
          _createLesson(blocks: [
            LessonBlock(id: 'b0', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.text, content: 'Intro text', order: 0),
            slide('b1', 'Slide one', 1),
            slide('b2', 'Slide two', 2),
            slide('b3', 'Slide three', 3),
            LessonBlock(id: 'b4', subjectId: 's1', lessonId: 'l1',
                type: LessonBlockType.summary, content: 'Wrap up', order: 4),
          ]),
        ],
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      final secondSlide = find.text('Slide two');
      await tester.ensureVisible(secondSlide);
      await tester.pumpAndSettle();
      final pushedBefore = observer.pushedRoutes.length;
      await tester.tap(secondSlide);
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes.length, greaterThan(pushedBefore));
      expect(find.byType(PageView), findsOneWidget);
      expect(find.text('2 / 3'), findsWidgets);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Slide three'), findsAtLeastNWidgets(1));
      expect(find.text('3 / 3'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  group('Keyboard accessibility', () {
    testWidgets('renders FocusTraversalGroup in body and bottom bar', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(lessonId: 'l1', topicId: 't1', topicTitle: 'Algebra'),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(2));
    });

    testWidgets('interactive elements are present for keyboard focus', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(lessonId: 'l1', topicId: 't1', topicTitle: 'Algebra'),
        lessons: [
          _createLesson(),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.smart_toy_outlined), findsOneWidget);
      expect(find.byType(FilledButton), findsAtLeastNWidgets(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  // #2030: a failed repository read must not be rendered as "not found".
  // #2349: the timer must not start without a displayed lesson, and elapsed
  // time must reset on every load.
  group('LessonDetailScreen - load failure truthfulness (#2030, #2349)', () {
    testWidgets('failed repository read shows the error state with retry', (tester) async {
      final repo = _FakeLessonRepository(lessons: [_createLesson()])
        ..failGet = true;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Retry'), findsAtLeastNWidgets(1));
      expect(find.byType(CardListSkeleton), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('successful read with a null lesson still shows the not-found state',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'missing',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CardListSkeleton), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsNothing);
    });

    testWidgets('no elapsed time accrues on the error screen', (tester) async {
      final repo = _FakeLessonRepository(lessons: [_createLesson()])
        ..failGet = true;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));

      repo.failGet = false;
      await tester.tap(find.text('Retry').first);
      await tester.pump();
      await tester.pump();

      expect(find.text('00:00'), findsOneWidget);
      final popScope = tester
          .widgetList<PopScope>(find.byWidgetPredicate((w) => w is PopScope))
          .first;
      expect(popScope.canPop, isTrue,
          reason: 'the leave-confirmation must not fire right after a retry');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('timer does not run while the generating (no blocks) state is shown',
        (tester) async {
      final repo = _FakeLessonRepository(lessons: [
        _createLesson(blocks: []),
      ]);

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        repo: repo,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Generating...'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3));

      repo._lessons[0] = _createLesson();
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();

      expect(find.text('00:00'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  // #2244: a failed recap read must be distinguishable from "no recap".
  group('LessonDetailScreen - recap failure (#2244)', () {
    testWidgets('failing recap read shows the unavailable state and logs the error',
        (tester) async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };

      try {
        final recapService =
            _FakeLessonRecapService(null, error: 'recap read failed');

        await tester.pumpWidget(_buildTestApp(
          args: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
          lessons: [_createLesson()],
          recapService: recapService,
        ));
        await tester.pumpAndSettle();

        expect(find.text("The recap couldn't be loaded."), findsOneWidget);
        expect(
          logs.any((line) =>
              line.contains('Failed to load lesson recap') &&
              line.contains('recap read failed')),
          isTrue,
          reason: 'the failed recap read must be logged, not swallowed',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        debugPrint = originalDebugPrint;
      }
    });

    testWidgets('recap retry loads the recap after a failure', (tester) async {
      final recapService =
          _FakeLessonRecapService(null, error: 'transient failure');

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recapService: recapService,
      ));
      await tester.pumpAndSettle();
      expect(find.text("The recap couldn't be loaded."), findsOneWidget);

      recapService.error = null;
      recapService.recap = _recap();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(recapService.calls, 2);
      expect(find.text('How the class went'), findsOneWidget);
      expect(find.text("The recap couldn't be loaded."), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('thrown recap read error also shows the unavailable state',
        (tester) async {
      final recapService = _FakeLessonRecapService(null)..throwOnGet = true;

      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
        recapService: recapService,
      ));
      await tester.pumpAndSettle();

      expect(find.text("The recap couldn't be loaded."), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  // #2596: the block wrapper used to announce the raw content, including a
  // quiz's hidden declared answer, to screen readers before submission.
  group('LessonDetailScreen - quiz semantics (#2596)', () {
    testWidgets('declared answer is not announced before submission but is after',
        (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(_buildTestApp(
          args: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
          lessons: [
            _createLesson(blocks: [
              LessonBlock(
                id: 'q1',
                subjectId: 's1',
                lessonId: 'l1',
                type: LessonBlockType.quiz,
                content: 'What is 2+2?\n- 3\n- 4',
                answerKey: '4',
                order: 0,
              ),
            ]),
          ],
        ));
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel(RegExp(r'What is 2\+2\?')), findsWidgets);
        expect(find.bySemanticsLabel(RegExp(r'answer\s*:\s*4')), findsNothing,
            reason: 'the declared answer must stay hidden from semantics');
        expect(find.bySemanticsLabel(RegExp(r'- 3')), findsNothing,
            reason: 'raw option lines must not be announced');

        await tester.tap(find.text('4'));
        await tester.pump();
        await tester.tap(find.text('Submit Answer'));
        await tester.pumpAndSettle();

        expect(
          find.bySemanticsLabel(RegExp(r'The correct answer is: 4')),
          findsWidgets,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        handle.dispose();
      }
    });
  });

  group('desktop reading column (#3671)', () {
    Future<void> pumpAt(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_buildTestApp(
        args: const LessonDetailArgs(
          lessonId: 'l1',
          topicId: 't1',
          topicTitle: 'Algebra',
        ),
        lessons: [_createLesson()],
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('caps the block column at flowMaxWidth and centers it at 1200',
        (tester) async {
      await pumpAt(tester, const Size(1200, 800));

      final card = find.byType(LessonBlockCard);
      expect(card, findsOneWidget);
      expect(tester.getSize(card).width, 1024);
      expect(tester.getTopLeft(card).dx, 88);
      expect(tester.getTopRight(card).dx, 1200 - 88);
    });

    testWidgets('keeps the phone layout unchanged at 375', (tester) async {
      await pumpAt(tester, const Size(375, 800));

      final card = find.byType(LessonBlockCard);
      expect(card, findsOneWidget);
      expect(tester.getSize(card).width, 375 - 24);
      expect(tester.getTopLeft(card).dx, 12);
    });

    testWidgets('adds no cap below the flow width + gutters at 1023',
        (tester) async {
      await pumpAt(tester, const Size(1023, 800));

      final card = find.byType(LessonBlockCard);
      expect(card, findsOneWidget);
      expect(tester.getSize(card).width, 1023 - 48);
      expect(tester.getTopLeft(card).dx, 24);
    });
  });
  group('bottom bar fits the AI Tutor label (#3436)', () {
    for (final scale in <double>[1.0, 2.0]) {
      testWidgets('keeps the full label and 48dp target at ${scale}x on a 375dp phone',
          (tester) async {
        tester.view.physicalSize = const Size(375, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(_buildTestApp(
          args: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
          lessons: [
            _createLesson(blocks: [
              LessonBlock(
                id: 'b1',
                subjectId: 's1',
                lessonId: 'l1',
                type: LessonBlockType.summary,
                content: 'Content',
                order: 0,
              ),
            ]),
          ],
          textScale: scale,
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull,
            reason: 'no RenderFlex overflow at ${scale}x');

        final barFinder = find.byType(BottomAppBar);
        final labelFinder = find.descendant(
          of: barFinder,
          matching: find.text('AI Tutor'),
        );
        expect(labelFinder, findsOneWidget);

        final paragraph = tester.renderObject<RenderParagraph>(labelFinder);
        expect(
          paragraph.size.height,
          greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicHeight(double.infinity)),
          reason: 'AI Tutor label is vertically clipped at ${scale}x',
        );
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicWidth(double.infinity)),
          reason: 'AI Tutor label is horizontally clipped at ${scale}x',
        );

        final button = tester.getRect(find.descendant(
          of: barFinder,
          matching: find.byType(FilledButton),
        ));
        final bar = tester.getRect(barFinder);
        expect(button.height, greaterThanOrEqualTo(48.0),
            reason: 'touch target must stay >= 48dp at ${scale}x');
        expect(button.top, greaterThanOrEqualTo(bar.top));
        expect(button.bottom, lessThanOrEqualTo(bar.bottom),
            reason: 'button must fit inside the bar at ${scale}x');
      });
    }
  });
}
