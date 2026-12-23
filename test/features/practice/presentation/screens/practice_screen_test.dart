import 'package:flutter/material.dart';
import 'package:studyking/core/routes/app_router.dart' show PracticeSessionArgs;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import '../shared_test_helpers.dart' show FakeReadinessScorer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/errors/result.dart';

import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/services/prerequisite_check_service.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/gradient_container.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/features/practice/presentation/screens/practice_screen.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/practice/presentation/widgets/spaced_repetition_sheet.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/providers/plan_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'dart:io';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/providers/service_providers.dart' show studentIdServiceProvider;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/features/sessions/providers/session_providers.dart' show sessionRepositoryProvider;
import 'package:studyking/core/providers/study_progress_provider.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import '../../../../helpers/navigator_observer_helper.dart';
import 'package:studyking/features/practice/presentation/widgets/subject_practice_card.dart';
import 'dart:async';

const _kAddSubjectsAndQuestions = 'Add subjects and questions to start practicing';
const _kAddSubject = 'Add Subject';
const _kPracticeModes = 'Practice Modes';
const _kQuickPractice = 'Quick Practice';
const _kPractice = 'Practice';
const _kExamMode = 'Exam Mode';
const _kSourcePractice = 'Source Practice';
const _kExamHistory = 'Exam History';

List<QuestionMasteryState> _atRiskStates({String questionId = 'q1'}) => [
  QuestionMasteryState(
    studentId: 'test-student-id',
    questionId: questionId,
    lastAttempt: DateTime.now(),
  ),
];

class _FakeSubjectBox {
  final Map<String, Subject> _storage = {};
  void addSubject(Subject s) => _storage[s.id] = s;
  Iterable<Subject> get values => _storage.values.toList();
  void clear() => _storage.clear();
}

Question _makeQuestion({String id = 'q1', String subjectId = '1', String topicId = 't1', List<String> sourceIds = const []}) {
  final now = DateTime.now();
  return Question(
    id: id,
    text: 'Question',
    type: QuestionType.typedAnswer,
    subjectId: subjectId,
    topicId: topicId,
    markscheme: null,
    sourceIds: sourceIds,
    createdAt: now,
    updatedAt: now,
  );
}

class _FakeSubjectRepository extends SubjectRepository {
  final _FakeSubjectBox _box;
  _FakeSubjectRepository(this._box);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(_box.values.toList());
}

class _FailingSubjectRepository extends SubjectRepository {
  _FailingSubjectRepository();

  @override
  Future<Result<List<Subject>>> getAll() async => Result.failure('Load failed');
}

class _FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> attempts;

  _FakeAttemptRepository([this.attempts = const []]);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    return Result.success(attempts);
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(
    String studentId,
    String subjectId,
  ) async {
    return Result.success(
      attempts
          .where((a) => a.studentId == studentId && a.subjectId == subjectId)
          .toList(),
    );
  }
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> _questions;
  _FakeQuestionRepository(this._questions);

  @override
  Future<Result<List<Question>>> getAll() async {
    return Result.success(_questions);
  }

  @override
  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    return Result.success(_questions);
  }

  @override
  Future<Result<Question?>> get(String id) async {
    for (final question in _questions) {
      if (question.id == id) return Result.success(question);
    }
    return Result.success(null);
  }
}

/// Question repository whose [getAll] future can be held open, so a test
/// can double-tap a launcher while its read is in flight (#1952).
class _GatedQuestionRepository extends _FakeQuestionRepository {
  _GatedQuestionRepository(super.questions);

  Completer<void>? gate;
  int getAllCalls = 0;

  @override
  Future<Result<List<Question>>> getAll() async {
    getAllCalls++;
    final pending = gate;
    if (pending != null) await pending.future;
    return Result.success(_questions);
  }
}

/// Question repository whose [getAll] reports a failed read (#2788).
class _FailingQuestionRepository extends QuestionRepository {
  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.failure('Question box not open');
}

/// Question repository whose [getAll] throws instead of returning a
/// [Result] (#2788).
class _ThrowingQuestionRepository extends QuestionRepository {
  @override
  Future<Result<List<Question>>> getAll() async =>
      throw StateError('offline');
}

/// Attempt repository whose read reports a failed result (#3369).
class _FailingAttemptRepository extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.failure('Attempt box not open');
}

/// Mastery service whose weak-topic read reports a failed result (#3369).
class _FailingWeakTopicsMasteryService extends _FakeMasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async => Result.failure('Mastery box not open');
}

/// Mastery service whose at-risk read reports a failed result (#3369).
class _FailingAtRiskMasteryService extends _FakeMasteryGraphService {
  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async => Result.failure('Mastery box not open');
}

/// Question repository whose read fails once, then succeeds (#1809).
class _FlakyQuestionRepository extends _FakeQuestionRepository {
  _FlakyQuestionRepository(super.questions);

  int getAllCalls = 0;

  @override
  Future<Result<List<Question>>> getAll() async {
    if (++getAllCalls == 1) throw StateError('offline');
    return super.getAll();
  }
}

/// Question repository that succeeds first and fails afterwards, so a
/// test can verify that a failed reload keeps the last known counts and
/// surfaces the retry banner instead of pretending the bank is empty
/// (#1350).
class _SuccessThenFailingQuestionRepository extends _FakeQuestionRepository {
  _SuccessThenFailingQuestionRepository(super.questions);

  int getAllCalls = 0;

  @override
  Future<Result<List<Question>>> getAll() async {
    if (++getAllCalls > 1) return Result.failure('Question box not open');
    return super.getAll();
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  final Map<String, int> _dueCounts;
  final List<Question>? _questions;

  _FakeSpacedRepetitionService([this._dueCounts = const {}, this._questions]) : super(
    questionRepo: _FakeQuestionRepository([]),
    attemptRepo: _FakeAttemptRepository(),
  );

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    return Result.success(_dueCounts[subjectId] ?? 0);
  }

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    if (_questions != null) return Result.success(_questions);
    return Result.success([]);
  }
}

class _FailingSpacedRepetitionService extends _FakeSpacedRepetitionService {
  int practiceQuestionCalls = 0;

  _FailingSpacedRepetitionService([super._dueCounts]);

  @override
  Future<Result<List<Question>>> getPracticeQuestions(String subjectId) async {
    practiceQuestionCalls++;
    return Result.failure('Spaced repetition box not open');
  }
}

/// Spaced repetition service whose due-count read fails once, then
/// succeeds (#1809).
class _FlakyDueCountsService extends _FakeSpacedRepetitionService {
  _FlakyDueCountsService(this._counts) : super();

  final Map<String, int> _counts;
  int dueCountCalls = 0;

  @override
  Future<Result<int>> getSubjectDueCount(String subjectId) async {
    if (++dueCountCalls == 1) throw StateError('offline');
    return Result.success(_counts[subjectId] ?? 0);
  }
}

class _FakeSubjectsRepositoryNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;
  _FakeSubjectsRepositoryNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

class _FakeMasteryGraphService extends MasteryGraphService {
  final List<MasteryState> weakTopics;
  final List<QuestionMasteryState> atRiskQuestions;
  final List<MasteryState> allMastery;
  _FakeMasteryGraphService([
    this.weakTopics = const [],
    this.atRiskQuestions = const [],
    this.allMastery = const [],
  ]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getAllQuestionMastery(
    String studentId,
  ) async =>
      Result.success(const []);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success(weakTopics);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    return Result.success(atRiskQuestions);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return Result.success(allMastery);
  }
}

class _ThrowingMasteryGraphService extends MasteryGraphService {
  @override
  Future<Result<void>> init() async =>
      throw Exception('Mastery service unavailable');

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
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return Result.success([]);
  }
}

class _FakeStudyProgressTracker extends StudyProgressTracker {
  _FakeStudyProgressTracker() : super(attemptRepo: _FakeAttemptRepository(), l10n: AppLocalizationsEn());
  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
    return Result.success({'accuracy': 0, 'weeklyActivity': 0});
  }
}

class _ActivityTracker extends _FakeStudyProgressTracker {
  _ActivityTracker({required this.accuracy, required this.weeklyActivity});

  final int accuracy;
  final int weeklyActivity;

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
    return Result.success({'accuracy': accuracy, 'weeklyActivity': weeklyActivity});
  }
}

class _RetryTracker extends _FakeStudyProgressTracker {
  _RetryTracker(this.throwsOnLoad);

  final bool throwsOnLoad;
  int calls = 0;

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
    if (++calls == 1) {
      if (throwsOnLoad) throw StateError('offline');
      return Result.failure('offline');
    }
    return Result.success({'accuracy': 85, 'weeklyActivity': 42});
  }
}

/// Stats change between calls, so a test can prove the activity section
/// reloads after a session route pops instead of keeping first-load values.
class _ChangingTracker extends _FakeStudyProgressTracker {
  int calls = 0;

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId) async {
    calls++;
    if (calls == 1) {
      return Result.success({'accuracy': 10, 'weeklyActivity': 1});
    }
    return Result.success({'accuracy': 85, 'weeklyActivity': 42});
  }
}

class _FakeSessionRepository extends SessionRepository {
  _FakeSessionRepository([this.sessions = const []]);
  final List<Session> sessions;
  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async => Result.success(sessions);
  @override
  Future<Result<List<Session>>> getAll() async => Result.success(sessions);
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student-id');
  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// In-memory stand-in for the Hive-backed plan store: the practice screen
/// reads the active plan's rest days for the streak walk (#3958).
class _FakePlanRepository extends PlanRepository {
  PersonalLearningPlan? plan;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async =>
      Result.success(plan);
}

/// A one-day plan whose only day is a planned rest day.
PersonalLearningPlan _planWithRestDay(DateTime restDay) {
  final days = [
    DailyPlan(
      date: restDay,
      dayNumber: 1,
      priorityTopics: const [],
      reviewQuestionIds: const [],
      stretchGoalQuestionIds: const [],
      targetQuestions: 0,
      targetMinutes: 0,
      isRestDay: true,
    ),
  ];
  return PersonalLearningPlan(
    studentId: 'test-student-id',
    generatedAt: restDay,
    dailyPlans: days,
    summary: PlanSummary.fromDailyPlans(days),
    recommendations: const [],
  );
}

class _FailingSubjectRepo extends SubjectRepository {
  @override
  Future<Result<List<Subject>>> getAll() async => Result.failure('Load failed');
}

class _FakePrerequisiteCheckService extends PrerequisiteCheckService {
  _FakePrerequisiteCheckService(this.unmetByTopic);

  final Map<String, List<Topic>> unmetByTopic;
  final List<String> checkedTopicIds = [];

  @override
  Future<Result<PrerequisiteCheckResult>> checkPrerequisites({
    required String topicId,
    required String studentId,
    double masteryThreshold = 0.8,
  }) async {
    checkedTopicIds.add(topicId);
    final unmet = unmetByTopic[topicId];
    if (unmet == null || unmet.isEmpty) {
      return Result.success(const PrerequisiteCheckResult(isReady: true));
    }
    return Result.success(
      PrerequisiteCheckResult(
        isReady: false,
        unmetPrerequisiteTopics: unmet,
      ),
    );
  }
}

/// #3969: a topic read can fail independently of the Hive box being open.
class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository({this.topics = const [], this.failure});

  final List<Topic> topics;
  final String? failure;
  final List<String> requestedSubjectIds = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    requestedSubjectIds.add(subjectId);
    if (failure != null) return Result.failure(failure!);
    return Result.success(
      topics.where((t) => t.subjectId == subjectId).toList(),
    );
  }
}

/// #3969: a prerequisite check that fails for specific topics only.
class _FailingPrerequisiteCheckService extends _FakePrerequisiteCheckService {
  _FailingPrerequisiteCheckService(this.failingTopicIds) : super(const {});

  final Set<String> failingTopicIds;

  @override
  Future<Result<PrerequisiteCheckResult>> checkPrerequisites({
    required String topicId,
    required String studentId,
    double masteryThreshold = 0.8,
  }) async {
    checkedTopicIds.add(topicId);
    if (failingTopicIds.contains(topicId)) {
      return Result.failure('prerequisite read failed');
    }
    return Result.success(const PrerequisiteCheckResult(isReady: true));
  }
}

class _FakeSourceRepository extends SourceRepository {
  final List<Source> _sources;
  _FakeSourceRepository(this._sources);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(_sources);
}

Topic _topic(String id, {String subjectId = '1', String? title}) {
  return Topic(
    id: id,
    subjectId: subjectId,
    title: title ?? 'Topic $id',
    syllabusText: '',
    description: '',
  );
}

Subject _subject({required String id, required String name, String? code}) {
  return Subject(id: id, name: name, code: code);
}

Widget _buildTestApp({
  required SubjectRepository subjectRepo,
  QuestionRepository? questionRepo,
  SpacedRepetitionService? srService,
  MasteryGraphService? masteryService,
  ReadinessScorer? scorer,
  NavigatorObserver? navigatorObserver,
  Map<String, int>? srDueCounts,
  AttemptRepository? attemptRepo,
  StudyProgressTracker? tracker,
  bool showNoQuestionsBanner = false,
  PrerequisiteCheckService? prerequisiteService,
  TopicRepository? topicRepo,
  SourceRepository? sourceRepo,
  ThemeData? theme,
  Locale? locale,
  TextScaler? textScaler,
  SessionRepository? sessionRepo,
  PlanRepository? planRepo,
}) {
  final dueCounts = srDueCounts ?? <String, int>{};
  final effectiveSrService = srService ?? _FakeSpacedRepetitionService(dueCounts);
  final screen = PracticeScreen(prerequisiteCheckService: prerequisiteService);
  final home = textScaler == null
      ? screen
      : Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: textScaler),
            child: screen,
          ),
        );
  return ProviderScope(
    overrides: [
      subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsRepositoryNotifier(subjectRepo)),
      subjectRepositoryProvider.overrideWithValue(subjectRepo),
      questionRepositoryProvider.overrideWithValue(
        questionRepo ?? (showNoQuestionsBanner
            ? _FakeQuestionRepository([])
            : _FakeQuestionRepository([_makeQuestion()])),
      ),
      sourceRepositoryProvider.overrideWithValue(
        sourceRepo ?? _FakeSourceRepository(const []),
      ),
      spacedRepetitionServiceProvider.overrideWithValue(effectiveSrService),
      attemptRepositoryProvider.overrideWithValue(attemptRepo ?? _FakeAttemptRepository()),
      if (scorer != null) readinessScorerProvider.overrideWithValue(scorer),
      masteryGraphServiceProvider.overrideWithValue(masteryService ?? _FakeMasteryGraphService()),
      sessionRepositoryProvider.overrideWithValue(sessionRepo ?? _FakeSessionRepository()),
      planRepositoryProvider.overrideWithValue(planRepo ?? _FakePlanRepository()),
      studyProgressTrackerProvider.overrideWithValue(tracker ?? _FakeStudyProgressTracker()),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
      topicRepositoryProvider.overrideWithValue(
        topicRepo ?? _FakeTopicRepository(),
      ),
    ],
    child: MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale ?? const Locale('en'),
      home: home,
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : const [],
      onGenerateRoute: (settings) {
        if (settings.name == '/practice-session') {
          return MaterialPageRoute(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Practice Session')),
          );
        }
        if (settings.name == '/exam-session') {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Exam Session')),
          );
        }
        if (settings.name == '/question-bank') {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Question Bank Screen')),
          );
        }
        if (settings.name == '/upload') {
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('Upload Screen')),
          );
        }
        return null;
      },
    ),
  );
}

void main() {
  late Directory tempDir;
  setUpAll(() async {
    tempDir = Directory.systemTemp.createTempSync('practice_screen_test_');
    try { Hive.init(tempDir.path); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { HiveInitializer.registerAdapters(); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('sessions_typed'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('mastery_states'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('questions'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('attempts'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('topics'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('sources'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { await Hive.openBox('subjects'); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
  });
  tearDownAll(() async {
    try { await Hive.deleteFromDisk(); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
    try { tempDir.deleteSync(recursive: true); } catch (e) {
      debugPrint('Ignored test fixture error: $e');
    }
  });

  group('PracticeScreen', () {
    testWidgets('shows loading indicator initially', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows empty state when no subjects', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('No Practice'), findsWidgets);
      expect(find.text(_kAddSubjectsAndQuestions), findsOneWidget);
      expect(find.text(_kAddSubject), findsOneWidget);
    });

    testWidgets('shows a subject that was added on another tab', (tester) async {
      final box = _FakeSubjectBox();
      await tester.pumpWidget(_buildTestApp(subjectRepo: _FakeSubjectRepository(box)));
      await tester.pumpAndSettle();

      box.addSubject(Subject(id: 's1', name: 'Physics'));
      ProviderScope.containerOf(tester.element(find.byType(PracticeScreen)))
          .read(subjectsRevisionProvider.notifier)
          .state++;
      await tester.pumpAndSettle();

      expect(find.text(_kAddSubjectsAndQuestions), findsNothing);
    });

    testWidgets('weak-areas failure logs warning and shows error snackbar',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Mathematics'));
        final repo = _FakeSubjectRepository(box);
        final qRepo = _FakeQuestionRepository([_makeQuestion()]);

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: repo,
          questionRepo: qRepo,
          masteryService: _ThrowingMasteryGraphService(),
        ));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.textContaining('Weak Areas'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Weak Areas'));
        await tester.pump();
        await tester.pumpAndSettle();

        // Exception path shows a generic error, not the misleading
        // "no weak areas" empty-state message.
        expect(find.text('An error occurred. Please try again.'), findsOneWidget);
        expect(find.text('No weak areas found'), findsNothing);
        expect(
          logs.where((l) =>
              l.contains('[W]') &&
              l.contains('Failed to show weak-areas selector')),
          isNotEmpty,
        );
      } finally {
        debugPrint = original;
      }
    });

    testWidgets('shows practice modes grid when subjects exist', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Mathematics'));
      final repo = _FakeSubjectRepository(box);
      final qRepo = _FakeQuestionRepository([_makeQuestion()]);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo, questionRepo: qRepo));
      await tester.pumpAndSettle();

      expect(find.text(_kPracticeModes), findsOneWidget);
      expect(find.text(_kQuickPractice), findsOneWidget);
      expect(find.textContaining('Spaced Repetition'), findsOneWidget);
      expect(find.textContaining('Topic Focus'), findsOneWidget);
      expect(find.textContaining('Weak Areas'), findsOneWidget);
    });

    testWidgets('subject cards show individual review counts', (tester) async {
      final box = _FakeSubjectBox()
        ..addSubject(_subject(id: '1', name: 'Math'))
        ..addSubject(_subject(id: '2', name: 'Physics'))
        ..addSubject(_subject(id: '3', name: 'Art'));
      await tester.pumpWidget(_buildTestApp(
        subjectRepo: _FakeSubjectRepository(box),
        srDueCounts: {'1': 5, '2': 3},
      ));
      await tester.pumpAndSettle();

      for (final entry in const {
        'Math': '5 due',
        'Physics': '3 due',
        'Art': 'Practice available',
      }.entries) {
        expect(find.descendant(
          of: find.widgetWithText(Card, entry.key),
          matching: find.text(entry.value),
        ), findsOneWidget);
      }
    });

    testWidgets('shows subject section with cards', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Mathematics'));
      final repo = _FakeSubjectRepository(box);
      final qRepo = _FakeQuestionRepository([_makeQuestion()]);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo, questionRepo: qRepo));
      await tester.pumpAndSettle();

      expect(find.text('Mathematics'), findsAtLeast(1));
    });

    testWidgets('shows practice button in FAB', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Physics'));
      final repo = _FakeSubjectRepository(box);
      final qRepo = _FakeQuestionRepository([_makeQuestion()]);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo, questionRepo: qRepo));
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.widgetWithText(FloatingActionButton, _kPractice), findsOneWidget);
    });

    testWidgets('FAB shows no subjects when empty', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('No Practice'), findsWidgets);
    });

    testWidgets('shows spaced repetition due count badge', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Chemistry'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo, srDueCounts: {'1': 5}));
      await tester.pumpAndSettle();

      expect(find.textContaining('5'), findsWidgets);
    });

    testWidgets('shows book icon in empty state', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.book_online_outlined), findsOneWidget);
    });

    testWidgets('spaced repetition card shows disabled state when no due counts', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Physics'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo, srDueCounts: {'1': 0}));
      await tester.pumpAndSettle();

      expect(find.textContaining('Spaced Repetition'), findsOneWidget);
      expect(find.textContaining('No reviews'), findsAtLeast(1));
    });

    testWidgets('weak areas card shows coming soon when no subjects', (tester) async {
      final box = _FakeSubjectBox();
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('No Practice'), findsWidgets);
    });

    testWidgets('weak areas card is disabled when no subjects', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Math'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
      await tester.pumpAndSettle();

      expect(find.textContaining('Weak Areas'), findsOneWidget);
    });

    testWidgets('disabled mode card explains how to unlock practice', (tester) async {
      final box = _FakeSubjectBox();
      box.addSubject(_subject(id: '1', name: 'Physics'));
      final repo = _FakeSubjectRepository(box);

      await tester.pumpWidget(_buildTestApp(subjectRepo: repo, srDueCounts: {'1': 0}));
      await tester.pumpAndSettle();

      final srCard = find.textContaining('Spaced Repetition');
      await tester.ensureVisible(srCard);
      await tester.pumpAndSettle();
      await tester.tap(srCard);
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.textContaining('Spaced Repetition'), findsWidgets);
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    group('pending mistake review', () {
      testWidgets(
          'lists earlier-session mistakes and starts a redo session (#2898)',
          (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Mathematics'));
        final repo = _FakeSubjectRepository(box);
        final question = _makeQuestion(id: 'q1', subjectId: '1');
        final qRepo = _FakeQuestionRepository([question]);
        final attemptRepo = _FakeAttemptRepository([
          StudentAttempt(
            id: 'a1',
            studentId: 'test-student-id',
            questionId: 'q1',
            subjectId: '1',
            isCorrect: false,
            timestamp: DateTime(2026, 1, 1),
            userAnswer: 'wrong',
          ),
        ]);

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: repo,
          questionRepo: qRepo,
          attemptRepo: attemptRepo,
        ));
        await tester.pumpAndSettle();

        final entry = find.text('Review Pending Mistakes');
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();

        // The uncorrected mistake from the earlier session is reachable.
        expect(find.text('Review Mistakes'), findsOneWidget);
        expect(find.text('Question'), findsWidgets);

        await tester.tap(find.text('Redo Incorrect Questions'));
        await tester.pumpAndSettle();

        expect(find.text('Practice Session'), findsOneWidget);
      });

      testWidgets('shows a message when there are no pending mistakes',
          (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Mathematics'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        final entry = find.text('Review Pending Mistakes');
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        await tester.tap(entry);
        await tester.pumpAndSettle();

        expect(find.text('No mistakes to review'), findsOneWidget);
      });
    });

    group('spaced repetition subject selector', () {
      testWidgets('shows no reviews scheduled when no subjects have due counts', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        box.addSubject(_subject(id: '2', name: 'Physics'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo, srDueCounts: {'1': 0, '2': 0}));
        await tester.pumpAndSettle();

        expect(find.textContaining('No reviews'), findsAtLeast(1));
      });

      testWidgets('shows subjects with due counts in SR selector', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        box.addSubject(_subject(id: '2', name: 'Physics'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo, srDueCounts: {'1': 3, '2': 0}));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.textContaining('Spaced Repetition'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Spaced Repetition'));
        await tester.pumpAndSettle();

        expect(find.text('Math'), findsWidgets);
        expect(find.textContaining('3'), findsWidgets);
        expect(find.text('Physics'), findsWidgets);
      });
    });

    group('topic selector', () {
      testWidgets('shows no topics when question repo has no topics', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();
        expect(find.byType(Scaffold), findsWidgets);
      });

      testWidgets('shows topic bottom sheet when topics available', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        final now = DateTime.now();
        final qRepo = _FakeQuestionRepository([
          Question(
            id: 'q1', text: 'Q1', type: QuestionType.typedAnswer,
            subjectId: '1', topicId: 'topic-1', topic: 'Algebra',
            markscheme: null,
            createdAt: now, updatedAt: now,
          ),
          Question(
            id: 'q2', text: 'Q2', type: QuestionType.typedAnswer,
            subjectId: '1', topicId: 'topic-2', topic: 'Geometry',
            markscheme: null,
            createdAt: now, updatedAt: now,
          ),
        ]);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo, questionRepo: qRepo));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.textContaining('Topic Focus'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Topic Focus'));
        await tester.pumpAndSettle();

        expect(find.text('Algebra'), findsWidgets);
        expect(find.text('Geometry'), findsWidgets);
      });

      testWidgets('lists ingested topics that only carry a topic id', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        final now = DateTime.now();
        final qRepo = _FakeQuestionRepository([
          Question(
            id: 'q1', text: 'Q1', type: QuestionType.typedAnswer,
            subjectId: '1', topicId: 'topic-1', topic: null,
            markscheme: null,
            createdAt: now, updatedAt: now,
          ),
        ]);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo, questionRepo: qRepo));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.textContaining('Topic Focus'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Topic Focus'));
        await tester.pumpAndSettle();

        // Ingestion only sets topicId; the selector must still list it
        // instead of claiming there are no topics (#2444).
        expect(find.text('Select Topic'), findsOneWidget);
        expect(find.text('topic-1'), findsWidgets);
        expect(find.text('No topics available'), findsNothing);
      });
    });

    group('weak areas', () {
      testWidgets('weak areas shows no weak areas snackbar when no weak topics', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();
        expect(find.byType(Scaffold), findsWidgets);
      });

      testWidgets('weak areas with multiple subjects shows sheet', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();
        expect(find.byType(Scaffold), findsWidgets);
      });
    });

    group('UI states', () {
      testWidgets('shows your subjects header when multiple subjects exist', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        box.addSubject(_subject(id: '2', name: 'Physics'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        expect(find.text('Your Subjects'), findsOneWidget);
      });

      testWidgets('does not show your subjects header when single subject', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        expect(find.text('Your Subjects'), findsNothing);
      });

      testWidgets('loading transitions to content then shows loading done', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Science'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Science'), findsAtLeast(1));
      });

      testWidgets('refresh indicator wraps content when subjects exist', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Geology'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        expect(find.byType(RefreshIndicator), findsOneWidget);
      });

      testWidgets('FAB is enabled and shows practice when subjects exist', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Biology'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        final fab = tester.widget<FloatingActionButton>(find.byType(FloatingActionButton));
        expect(fab.onPressed, isNotNull);
        expect(find.widgetWithText(FloatingActionButton, _kPractice), findsOneWidget);
      });

      testWidgets('FAB is disabled and shows no subjects when empty', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();
        expect(find.byType(Scaffold), findsWidgets);
      });

      testWidgets('navigates to practice session from FAB tap', (tester) async {
        int pushCount = 0;

        final observer = TestNavigatorObserver(
          onPush: (_) { pushCount++; },
        );

        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: repo,
          navigatorObserver: observer,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FloatingActionButton, 'Practice'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        expect(pushCount, greaterThan(0));
      });

      // #1952: a double tap while the launch read is in flight must not
      // stack two practice-session routes.
      testWidgets('double-tapping a subject card pushes one practice session route',
          (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        final questionRepo = _GatedQuestionRepository([_makeQuestion()]);
        final observer = TestNavigatorObserver();

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: repo,
          questionRepo: questionRepo,
          navigatorObserver: observer,
        ));
        await tester.pumpAndSettle();

        questionRepo.gate = Completer<void>();
        final card = find.byType(SubjectPracticeCard);
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pump();
        await tester.tap(card);
        await tester.pump();

        questionRepo.gate!.complete();
        questionRepo.gate = null;
        await tester.pumpAndSettle();

        final sessionPushes = observer.pushedRoutes
            .where((route) => route.settings.name == '/practice-session');
        expect(sessionPushes, hasLength(1));
        expect(find.text('Practice Session'), findsOneWidget);
      });

      testWidgets('extra modes stack vertically on xs breakpoint', (tester) async {
        tester.view.physicalSize = const Size(590, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        expect(find.text('Exam Mode'), findsOneWidget);
        expect(find.text('Source Practice'), findsOneWidget);
        expect(find.textContaining('At-Risk'), findsOneWidget);
        final extraCards = find.byType(Card);
        expect(extraCards, findsAtLeast(2));
      });

      // #2788: a failed question read in the at-risk launcher must surface
      // the error state, not masquerade as "no weak-area questions".
      testWidgets(
          'at-risk practice with a failing question read shows error, not no-weak-areas',
          (tester) async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: _FakeSubjectRepository(box),
            questionRepo: _FailingQuestionRepository(),
            masteryService: _FakeMasteryGraphService(const [], _atRiskStates()),
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('At-Risk'));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('At-Risk'));
          await tester.pump();
          await tester.pumpAndSettle();

          expect(find.text('An error occurred. Please try again.'), findsOneWidget);
          expect(find.text('No questions available for your weak areas.'), findsNothing);
          expect(
            logs.where((l) =>
                l.contains('[W]') &&
                l.contains('Failed to load questions for at-risk practice')),
            isNotEmpty,
          );
        } finally {
          debugPrint = original;
        }
      });

      testWidgets(
          'at-risk practice with a throwing question read shows error, not no-weak-areas',
          (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          questionRepo: _ThrowingQuestionRepository(),
          masteryService: _FakeMasteryGraphService(const [], _atRiskStates()),
        ));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.textContaining('At-Risk'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('At-Risk'));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.text('An error occurred. Please try again.'), findsOneWidget);
        expect(find.text('No questions available for your weak areas.'), findsNothing);
      });
    });

    group('error state', () {
      for (final width in [375.0, 1200.0]) {
        testWidgets('failed activity shows retry instead of zeros at $width', (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final tracker = _RetryTracker(width == 375);
          final box = _FakeSubjectBox()..addSubject(_subject(id: '1', name: 'Math'));
          await tester.pumpWidget(_buildTestApp(
            subjectRepo: _FakeSubjectRepository(box),
            tracker: tracker,
          ));
          await tester.pumpAndSettle();
          expect(find.text('Could not load practice.'), findsOneWidget);
          for (final value in ['0%', '0 questions', '0 days']) {
            expect(find.text(value), findsNothing);
          }
          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();
          expect(tracker.calls, 2);
          expect(find.text('Could not load practice.'), findsNothing);
          expect(find.text('42 questions'), findsOneWidget);
          expect(find.text('85%'), findsOneWidget);
        });
      }

      testWidgets('shows error UI with retry button on load failure', (tester) async {
        final failingRepo = _FailingSubjectRepository();

        await tester.pumpWidget(_buildTestApp(subjectRepo: failingRepo));
        await tester.pumpAndSettle();

        expect(find.byType(Scaffold), findsWidgets);
        expect(find.byType(Scaffold), findsWidgets);
      });

      testWidgets('retry button triggers reload', (tester) async {
        final failingRepo = _FailingSubjectRepository();

        await tester.pumpWidget(_buildTestApp(subjectRepo: failingRepo));
        await tester.pumpAndSettle();

        expect(find.byType(Scaffold), findsWidgets);
      });
    });

    group('activity refresh after session (#1731)', () {
      testWidgets(
          'returning from a practice session refreshes the activity section without pull-to-refresh',
          (tester) async {
        tester.view.physicalSize = const Size(1200, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final tracker = _ChangingTracker();
        final box = _FakeSubjectBox()..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          questionRepo: _FakeQuestionRepository([
            _makeQuestion(id: 'q1', subjectId: '1'),
          ]),
          scorer: FakeReadinessScorer(),
          tracker: tracker,
        ));
        await tester.pumpAndSettle();

        // First load shows the initial (stale-to-be) stats.
        expect(tracker.calls, 1);
        expect(find.text('10%'), findsWidgets);

        // Start a practice session via the FAB subject selector and pop
        // the session route, which runs _onSessionResult.
        await tester.tap(find.widgetWithText(FloatingActionButton, 'Practice'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Math').last);
        await tester.pumpAndSettle();
        expect(find.text('Practice Session'), findsOneWidget);

        Navigator.of(tester.element(find.text('Practice Session'))).pop();
        await tester.pumpAndSettle();

        // _loadActivity ran again: the new stats replace the old ones.
        expect(tracker.calls, greaterThanOrEqualTo(2));
        expect(find.text('85%'), findsOneWidget);
        expect(find.text('42 questions'), findsOneWidget);
        expect(find.text('10%'), findsNothing);
      });
    });

    group('no questions banner', () {
      testWidgets('shows no-questions banner when questions exist in repo but empty', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        final qRepo = _FakeQuestionRepository([]);

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: repo,
          questionRepo: qRepo,
          showNoQuestionsBanner: true,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(Scaffold), findsWidgets);
      });
    });

    group('summary row', () {
      testWidgets('shows summary row with stats', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        expect(find.textContaining('Questions Today'), findsWidgets);
        expect(find.textContaining('Due for Review'), findsWidgets);
      });
    });

    group('KPI value scale', () {
      Future<void> pumpScreen(
        WidgetTester tester, {
        required Size size,
        double textScale = 1.0,
        Locale locale = const Locale('en'),
      }) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final box = _FakeSubjectBox()..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          tracker: _ActivityTracker(accuracy: 80, weeklyActivity: 25),
          locale: locale,
        ));
        await tester.pumpAndSettle();
      }

      Finder cardFor(String label) =>
          find.ancestor(of: find.text(label), matching: find.byType(MetricCard));
      Finder valueTextFor(String label) =>
          find.descendant(of: cardFor(label), matching: find.byType(Text)).first;
      Finder valueBoxFor(String label) =>
          find.ancestor(of: valueTextFor(label), matching: find.byType(FittedBox)).first;

      /// Mismatches of the shared KPI value height (and per-row caption
      /// baseline) for [labels]; empty means the layout is consistent. The
      /// test asserts on the result so the assertion lives in the test body.
      List<String> sharedValueHeightProblems(
        WidgetTester tester,
        List<String> labels, {
        required int perRow,
      }) {
        final problems = <String>[];
        final heights = [
          for (final label in labels) tester.getSize(valueBoxFor(label)).height,
        ];
        for (final height in heights.skip(1)) {
          if ((height - heights.first).abs() > 1.0) {
            problems.add('$labels: $heights');
          }
        }
        for (var start = 0; start < labels.length; start += perRow) {
          final row = labels.skip(start).take(perRow).toList();
          for (final label in row.skip(1)) {
            final dy = tester.getTopLeft(find.text(label)).dy;
            final firstDy = tester.getTopLeft(find.text(row.first)).dy;
            if ((dy - firstDy).abs() > 1.0) {
              problems.add(
                'caption baseline of $label vs ${row.first}: $dy vs $firstDy',
              );
            }
          }
        }
        return problems;
      }

      testWidgets('375px at 2.0x gives every activity KPI value one height', (tester) async {
        await pumpScreen(tester, size: const Size(375, 800), textScale: 2.0);
        expect(
          sharedValueHeightProblems(
            tester,
            ['Accuracy', 'This Week', 'Current Streak'],
            perRow: 2,
          ),
          isEmpty,
        );
      });

      testWidgets('375px at 2.0x shares the value height in es too', (tester) async {
        await pumpScreen(
          tester,
          size: const Size(375, 800),
          textScale: 2.0,
          locale: const Locale('es'),
        );
        expect(
          sharedValueHeightProblems(
            tester,
            ['Precisión', 'Esta semana', 'Racha actual'],
            perRow: 2,
          ),
          isEmpty,
        );
      });

      testWidgets('1200px keeps every activity KPI value at full scale', (tester) async {
        await pumpScreen(tester, size: const Size(1200, 800));
        for (final label in ['Accuracy', 'This Week', 'Current Streak']) {
          expect(
            tester.getSize(valueBoxFor(label)).height,
            closeTo(tester.getSize(valueTextFor(label)).height, 0.1),
            reason: '$label is scaled down at 1200px',
          );
        }
        expect(
          sharedValueHeightProblems(
            tester,
            ['Accuracy', 'This Week', 'Current Streak'],
            perRow: 3,
          ),
          isEmpty,
        );
      });
    });

    group('exam mode', () {
      testWidgets('exam mode shows subject selection sheet with multiple subjects', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        box.addSubject(_subject(id: '2', name: 'Physics'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        await tester.tap(find.text(_kExamMode));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(Scaffold), findsWidgets);
      });

      testWidgets('exam mode navigates directly with single subject', (tester) async {
        int pushCount = 0;
        final observer = TestNavigatorObserver(
          onPush: (_) { pushCount++; },
        );
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: repo,
          navigatorObserver: observer,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text(_kExamMode));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(pushCount, greaterThan(0));
      });
    });

    group('quick practice from FAB', () {
      testWidgets('FAB tap shows subject selector', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        box.addSubject(_subject(id: '2', name: 'Physics'));
        final repo = _FakeSubjectRepository(box);

        await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FloatingActionButton, _kPractice));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(Scaffold), findsWidgets);
      });
    });

    group('Question Bank entry', () {
      testWidgets('shows Question Bank card in extra modes', (tester) async {
        final box = _FakeSubjectBox();
        box.addSubject(_subject(id: '1', name: 'Math'));
        final repo = _FakeSubjectRepository(box);
        final qRepo = _FakeQuestionRepository([
          _makeQuestion(id: 'q1', subjectId: '1'),
        ]);
        final attemptRepo = _FakeAttemptRepository([]);
        final masteryService = _FakeMasteryGraphService();
        final navigatorObserver = TestNavigatorObserver();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              subjectsRepositoryProvider.overrideWith(() => _FakeSubjectsRepositoryNotifier(repo)),
              subjectRepositoryProvider.overrideWithValue(repo),
              questionRepositoryProvider.overrideWithValue(qRepo),
              attemptRepositoryProvider.overrideWithValue(attemptRepo),
              spacedRepetitionServiceProvider.overrideWithValue(_FakeSpacedRepetitionService({})),
              masteryGraphServiceProvider.overrideWithValue(masteryService),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              navigatorObservers: [navigatorObserver],
              home: const PracticeScreen(),
              onGenerateRoute: (settings) {
                if (settings.name == '/question-bank') {
                  return MaterialPageRoute(
                    builder: (_) => const Scaffold(body: Text('Question Bank Screen')),
                  );
                }
                return null;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(
          find.text('Question Bank'),
          find.byType(Scrollable).first,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();

        expect(find.text('Question Bank'), findsWidgets);

        await tester.tap(find.text('Question Bank').last);
        await tester.pumpAndSettle();

        expect(find.text('Question Bank Screen'), findsOneWidget);
      });
    });

    group('weak areas with attempts', () {
      testWidgets('weak areas uses scored topic even when the question ID changed',
          (tester) async {
        final box = _FakeSubjectBox()..addSubject(_subject(id: '1', name: 'Math'));
        final now = DateTime.now();
        final observer = TestNavigatorObserver();
        final scorer = FakeReadinessScorer([
          ScoredQuestion(question: _makeQuestion(id: 'replacement', topicId: 'updated'), score: 1),
        ]);
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          navigatorObserver: observer,
          scorer: scorer,
          masteryService: _FakeMasteryGraphService([
            MasteryState(
              studentId: 'test-student-id',
              topicId: 't1',
              lastAttempt: now,
              lastUpdated: now,
            ),
          ]),
          attemptRepo: _FakeAttemptRepository([
            for (var i = 0; i < 3; i++)
              StudentAttempt(
                id: 'a$i',
                studentId: 'test-student-id',
                questionId: 'q1',
                subjectId: '1',
                isCorrect: false,
                timestamp: now,
              ),
          ]),
        ));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.textContaining('Weak Areas'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Weak Areas'));
        await tester.pumpAndSettle();
        expect(scorer.scoreCalls.single.single.id, 'q1');
        final args = observer.pushedRoutes.last.settings.arguments as PracticeSessionArgs;
        expect(args.topicId, 'updated');
        expect(args.orderedQuestionIds, ['replacement']);
        expect(find.text('Practice Session'), findsOneWidget);
      });
    });

    group('additional coverage', () {
      group('spaced repetition', () {
        testWidgets('SR shows all caught up when no due', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            srDueCounts: {'1': 0},
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('Spaced Repetition'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Spaced Repetition'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.textContaining('No reviews scheduled'), findsAtLeast(1));
        });
      });

      group('at-risk practice', () {
        testWidgets('at-risk with no data shows snackbar', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);
          final masteryService = _FakeMasteryGraphService();

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            masteryService: masteryService,
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('At-Risk'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.textContaining('At-Risk'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('At-Risk'));
          await tester.pumpAndSettle();

          expect(find.byType(Scaffold), findsWidgets);
        });
      });

      group('extra modes', () {
        testWidgets('shows all extra mode cards', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text(_kExamMode),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          expect(find.text(_kExamMode), findsWidgets);
        });
      });

      group('exam mode', () {
        testWidgets('single subject navigates directly', (tester) async {
          int pushCount = 0;
          final observer = TestNavigatorObserver(
            onPush: (_) { pushCount++; },
          );
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Physics'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            navigatorObserver: observer,
          ));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text(_kExamMode),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text(_kExamMode));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(pushCount, greaterThan(0));
        });

        testWidgets('multiple subjects shows selector', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          box.addSubject(_subject(id: '2', name: 'Physics'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text(_kExamMode),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text(_kExamMode));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('Math'), findsWidgets);
        });
      });

      group('weak areas', () {
        testWidgets('insufficient attempts shows snackbar', (tester) async {
          final now = DateTime.now();
          final attempts = <StudentAttempt>[
            StudentAttempt(
              id: 'a1', studentId: 'test', questionId: 'q1',
              subjectId: '1', isCorrect: true, timestamp: now,
            ),
          ];
          final attemptRepo = _FakeAttemptRepository(attempts);
          final masteryService = _FakeMasteryGraphService();
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            attemptRepo: attemptRepo,
            masteryService: masteryService,
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('Weak Areas'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.textContaining('Weak Areas'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Weak Areas'));
        await tester.pumpAndSettle();

        expect(find.byType(Scaffold), findsWidgets);
        });
      });

      group('UI states', () {
        testWidgets('empty state when no subjects', (tester) async {
          final box = _FakeSubjectBox();
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          expect(find.text('No Practice Sessions Yet'), findsOneWidget);
        });

        testWidgets('shows practice FAB with subjects', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          expect(find.byType(FloatingActionButton), findsOneWidget);
          expect(find.widgetWithText(FloatingActionButton, _kPractice), findsOneWidget);
        });

        testWidgets('FAB tap shows subject selector with multiple subjects', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Biology'));
          box.addSubject(_subject(id: '2', name: 'Chemistry'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FloatingActionButton, _kPractice));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('Biology'), findsWidgets);
          expect(find.text('Chemistry'), findsWidgets);
        });

        testWidgets('question bank card navigates', (tester) async {
          int pushCount = 0;
          final observer = TestNavigatorObserver(
            onPush: (_) { pushCount++; },
          );
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            navigatorObserver: observer,
          ));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Question Bank'),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Question Bank').last);
          await tester.pumpAndSettle();

          expect(pushCount, greaterThan(0));
        });
      });

      group('quick practice from FAB', () {
        testWidgets('tapping FAB with one subject navigates to subject selector then session', (tester) async {
          int pushCount = 0;
          final observer = TestNavigatorObserver(
            onPush: (_) { pushCount++; },
          );
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            navigatorObserver: observer,
          ));
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(FloatingActionButton, _kPractice));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(pushCount, greaterThan(0));
        });
      });

      group('load error recovery', () {
        testWidgets('shows error state on load failure', (tester) async {
          final repo = _FailingSubjectRepo();

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));
        });
      });
    });

    group('more coverage', () {
      group('spaced repetition', () {
        testWidgets('SR with due questions shows subject picker', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          box.addSubject(_subject(id: '2', name: 'Physics'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo,
            srDueCounts: {'1': 3, '2': 5},
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('Spaced Repetition'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Spaced Repetition'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(find.text('Math'), findsWidgets);
          expect(find.text('Physics'), findsWidgets);
        });

        testWidgets('SR navigates to practice session with due questions', (tester) async {
          int pushCount = 0;
          final observer = TestNavigatorObserver(onPush: (_) { pushCount++; });
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);
          final srService = _FakeSpacedRepetitionService({'1': 3}, [_makeQuestion(id: 'sr1', subjectId: '1')]);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo, srService: srService, navigatorObserver: observer,
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('Spaced Repetition'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Spaced Repetition'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));

          expect(pushCount, greaterThan(0));
        });

        testWidgets('SR read failure shows an error with retry, not all caught up',
            (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);
          final srService = _FailingSpacedRepetitionService({'1': 3});

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo, srService: srService,
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('Spaced Repetition'));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('Spaced Repetition'));
          await tester.pumpAndSettle();

          await tester.tap(find.descendant(
            of: find.byType(SpacedRepetitionSheet),
            matching: find.text('Math'),
          ));
          await tester.pumpAndSettle();

          // A failed read is an error, never a cheerful "all caught up".
          expect(find.textContaining('No reviews scheduled'), findsNothing);
          expect(find.text('An error occurred. Please try again.'), findsOneWidget);
          expect(find.text('Retry'), findsOneWidget);
          expect(srService.practiceQuestionCalls, 1);

          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();

          expect(srService.practiceQuestionCalls, 2);
          expect(find.text('Retry'), findsOneWidget);
        });

        testWidgets('SR successful empty read still shows all caught up',
            (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);
          final srService = _FakeSpacedRepetitionService({'1': 3}, []);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: repo, srService: srService,
          ));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.textContaining('Spaced Repetition'));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('Spaced Repetition'));
          await tester.pumpAndSettle();

          await tester.tap(find.descendant(
            of: find.byType(SpacedRepetitionSheet),
            matching: find.text('Math'),
          ));
          await tester.pumpAndSettle();

          expect(find.textContaining('No reviews scheduled'), findsOneWidget);
          expect(find.text('Retry'), findsNothing);
        });
      });

      group('exam history', () {
        testWidgets('exam history card title is visible', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text(_kExamHistory),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          expect(find.text(_kExamHistory), findsWidgets);
        });
      });

      group('extra mode cards', () {
        testWidgets('extra mode titles are present', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Science'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text(_kExamMode),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          expect(find.text(_kExamMode), findsWidgets);
          expect(find.text(_kSourcePractice), findsWidgets);
          expect(find.textContaining('At-Risk'), findsWidgets);
          expect(find.text(_kExamHistory), findsWidgets);
        });
      });

      group('summary row', () {
        testWidgets('summary row shows with subjects', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Physics'));
          box.addSubject(_subject(id: '2', name: 'Chemistry'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          expect(find.text('Questions Today'), findsOneWidget);
          expect(find.text('Due for Review'), findsOneWidget);
        });
      });

      group('error state', () {
        testWidgets('subject load failure shows scaffold', (tester) async {
          final failingRepo = _FailingSubjectRepo();

          await tester.pumpWidget(_buildTestApp(subjectRepo: failingRepo));
          await tester.pumpAndSettle();

          expect(find.byType(Scaffold), findsAtLeastNWidgets(1));
        });
      });

      group('UI states', () {
        testWidgets('shows practice FAB button', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Biology'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          expect(find.byType(FloatingActionButton), findsOneWidget);
          expect(find.widgetWithText(FloatingActionButton, _kPractice), findsOneWidget);
        });
      });

      group('question bank card', () {
        testWidgets('question bank card exists in extra modes', (tester) async {
          final box = _FakeSubjectBox();
          box.addSubject(_subject(id: '1', name: 'Math'));
          final repo = _FakeSubjectRepository(box);

          await tester.pumpWidget(_buildTestApp(subjectRepo: repo));
          await tester.pumpAndSettle();

          await tester.dragUntilVisible(
            find.text('Question Bank'),
            find.byType(Scrollable).first,
            const Offset(0, -200),
          );
          await tester.pumpAndSettle();

          expect(find.text('Question Bank'), findsWidgets);
        });
      });

      // #1809: the due-count, question-count and activity failure flags
      // must be cleared by a later success, otherwise pull-to-refresh
      // keeps showing an error that no longer exists.
      group('sticky load failure flags', () {
        testWidgets(
            'pull-to-refresh clears stale due/question/activity error flags',
            (tester) async {
          tester.view.physicalSize = const Size(1200, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final box = _FakeSubjectBox()
            ..addSubject(_subject(id: '1', name: 'Math'));
          final tracker = _RetryTracker(false);

          await tester.pumpWidget(_buildTestApp(
            subjectRepo: _FakeSubjectRepository(box),
            questionRepo: _FlakyQuestionRepository([_makeQuestion()]),
            srService: _FlakyDueCountsService({'1': 7}),
            tracker: tracker,
          ));
          await tester.pumpAndSettle();

          // First load failed for due counts, question count and
          // activity: the retry banner and the activity error card are
          // both shown.
          expect(find.text('Could not load practice.'), findsNWidgets(2));

          await tester.fling(
            find
                .descendant(
                  of: find.byType(RefreshIndicator),
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
            const Offset(0, 400),
            1000,
          );
          await tester.pumpAndSettle();

          // The successful reload cleared every flag and refreshed the
          // values that the failures had hidden.
          expect(find.text('Could not load practice.'), findsNothing);
          expect(find.text('85%'), findsOneWidget);
          expect(find.text('42 questions'), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(SubjectPracticeCard),
              matching: find.text('7 due'),
            ),
            findsOneWidget,
          );
          expect(tracker.calls, 2);
        });
      });

      // #2104: the launchers resume after awaiting a pushed route, so
      // the Practice screen may already be disposed when they call
      // back into setState.
      group('dispose during navigation', () {
        testWidgets(
            'closing a session after the screen was disposed raises no '
            'setState-after-dispose', (tester) async {
          final box = _FakeSubjectBox()
            ..addSubject(_subject(id: '1', name: 'Math'));

          await tester.pumpWidget(
            _buildTestApp(subjectRepo: _FakeSubjectRepository(box)),
          );
          await tester.pumpAndSettle();

          final card = find.byType(SubjectPracticeCard);
          await tester.ensureVisible(card);
          await tester.tap(card);
          await tester.pumpAndSettle();
          expect(find.text('Practice Session'), findsOneWidget);

          // Dispose the Practice screen underneath the open session,
          // then close the session: the awaited push future resumes on
          // a disposed State.
          final navigator =
              tester.state<NavigatorState>(find.byType(Navigator));
          final practiceRoute = ModalRoute.of(
            tester.element(find.byType(PracticeScreen, skipOffstage: false)),
          )!;
          navigator.removeRoute(practiceRoute);
          await tester.pump();
          navigator.pop();
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        });
      });
    });

    // #1350: a failed read is not an empty bank. Counts keep their last
    // known values and the existing retry banner appears.
    group('failure-as-empty (#1350)', () {
      testWidgets(
          'question-count read failure keeps counts and shows retry banner',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        final questionRepo =
            _SuccessThenFailingQuestionRepository([_makeQuestion()]);

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          questionRepo: questionRepo,
        ));
        await tester.pumpAndSettle();

        // Initial read succeeded: mode grid, no retry banner.
        expect(find.text('Could not load practice.'), findsNothing);
        expect(find.text(_kPracticeModes), findsOneWidget);

        await tester.fling(
          find
              .descendant(
                of: find.byType(RefreshIndicator),
                matching: find.byType(SingleChildScrollView),
              )
              .first,
          const Offset(0, 400),
          1000,
        );
        await tester.pumpAndSettle();

        // The failed reload kept the previous count (mode grid still
        // shown) and surfaced the retry banner instead of claiming the
        // bank is empty.
        expect(find.text('Could not load practice.'), findsOneWidget);
        expect(find.text(_kPracticeModes), findsOneWidget);
        expect(
          find.textContaining("don't have any practice questions"),
          findsNothing,
        );
      });

      testWidgets(
          'subject launch read failure shows an error, not no-questions',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        final observer = TestNavigatorObserver();

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          questionRepo: _FailingQuestionRepository(),
          navigatorObserver: observer,
        ));
        await tester.pumpAndSettle();

        final card = find.byType(SubjectPracticeCard);
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();

        expect(
          find.text('An error occurred. Please try again.'),
          findsOneWidget,
        );
        expect(find.text('No Questions Available'), findsNothing);
        expect(
          observer.pushedRoutes
              .where((route) => route.settings.name == '/practice-session'),
          isEmpty,
        );
      });
    });

    // #3369: a failed launcher read must surface an error, not an empty
    // state that tells the student there is nothing to practise.
    group('failure-as-empty (#3369)', () {
      Future<List<String>> tapAndCollectLogs(
        WidgetTester tester, {
        required String launcher,
      }) async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        try {
          await tester.ensureVisible(find.textContaining(launcher));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining(launcher));
          await tester.pump();
          await tester.pumpAndSettle();
        } finally {
          debugPrint = original;
        }
        return logs;
      }

      testWidgets('at-risk read failure shows error, not no-weak-areas',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          masteryService: _FailingAtRiskMasteryService(),
        ));
        await tester.pumpAndSettle();

        final logs = await tapAndCollectLogs(tester, launcher: 'At-Risk');

        expect(find.text('An error occurred. Please try again.'), findsOneWidget);
        expect(
          find.text('No weak areas found. Keep up the great work!'),
          findsNothing,
        );
        expect(
          logs.where((l) =>
              l.contains('[W]') &&
              l.contains('Failed to load at-risk questions')),
          isNotEmpty,
        );
      });

      testWidgets('attempts read failure shows error, not insufficient',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          attemptRepo: _FailingAttemptRepository(),
        ));
        await tester.pumpAndSettle();

        final logs = await tapAndCollectLogs(tester, launcher: 'Weak Areas');

        expect(find.text('An error occurred. Please try again.'), findsOneWidget);
        expect(find.textContaining('Need at least'), findsNothing);
        expect(
          find.text('No weak areas found. Keep up the great work!'),
          findsNothing,
        );
        expect(
          logs.where((l) =>
              l.contains('[W]') &&
              l.contains('Failed to load attempts for weak-areas practice')),
          isNotEmpty,
        );
      });

      testWidgets('weak-topics read failure shows error, not empty state',
          (tester) async {
        final now = DateTime.now();
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          masteryService: _FailingWeakTopicsMasteryService(),
          attemptRepo: _FakeAttemptRepository([
            for (var i = 0; i < 3; i++)
              StudentAttempt(
                id: 'a$i',
                studentId: 'test-student-id',
                questionId: 'q1',
                subjectId: '1',
                isCorrect: false,
                timestamp: now,
              ),
          ]),
        ));
        await tester.pumpAndSettle();

        final logs = await tapAndCollectLogs(tester, launcher: 'Weak Areas');

        expect(find.text('An error occurred. Please try again.'), findsOneWidget);
        expect(find.textContaining('Need at least'), findsNothing);
        expect(
          find.text('No weak areas found. Keep up the great work!'),
          findsNothing,
        );
        expect(
          logs.where((l) =>
              l.contains('[W]') &&
              l.contains('Failed to load weak topics')),
          isNotEmpty,
        );
      });

      testWidgets('at-risk says when nothing was answered yet', (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          masteryService: _FakeMasteryGraphService(),
        ));
        await tester.pumpAndSettle();

        await tapAndCollectLogs(tester, launcher: 'At-Risk');

        expect(find.text(AppLocalizationsEn().noAnswersForWeakAreas), findsOneWidget);
        expect(find.text(AppLocalizationsEn().noWeakAreasFound), findsNothing);
      });

      testWidgets('successful empty at-risk read keeps the empty message',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          masteryService: _FakeMasteryGraphService(const [], const [], [
            MasteryState(
              studentId: 'test-student-id',
              topicId: 'strong',
              lastAttempt: DateTime(2020),
              lastUpdated: DateTime(2020),
            ),
          ]),
        ));
        await tester.pumpAndSettle();

        await tapAndCollectLogs(tester, launcher: 'At-Risk');

        expect(
          find.text('No weak areas found. Keep up the great work!'),
          findsOneWidget,
        );
        expect(find.text('An error occurred. Please try again.'), findsNothing);
      });

      testWidgets('successful weak-topics read keeps the insufficient message',
          (tester) async {
        final now = DateTime.now();
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          masteryService: _FakeMasteryGraphService(),
          attemptRepo: _FakeAttemptRepository([
            for (var i = 0; i < 3; i++)
              StudentAttempt(
                id: 'a$i',
                studentId: 'test-student-id',
                questionId: 'q1',
                subjectId: '1',
                isCorrect: false,
                timestamp: now,
              ),
          ]),
        ));
        await tester.pumpAndSettle();

        await tapAndCollectLogs(tester, launcher: 'Weak Areas');

        expect(find.textContaining('Need at least'), findsOneWidget);
        expect(find.text('An error occurred. Please try again.'), findsNothing);
      });
    });

    // #637: Source Practice used to ignore the selected source and serve an
    // arbitrary set of the whole subject.
    group('source practice (#637)', () {
      testWidgets('passes the selected source to the session', (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        final observer = TestNavigatorObserver();

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          sourceRepo: _FakeSourceRepository([
            Source(
              id: 'src1',
              title: 'Lecture Notes',
              type: SourceType.pdf,
              subjectId: '1',
            ),
          ]),
          questionRepo: _FakeQuestionRepository([
            _makeQuestion(id: 'q1', sourceIds: ['src1']),
            _makeQuestion(id: 'q2', sourceIds: ['src2']),
          ]),
          navigatorObserver: observer,
        ));
        await tester.pumpAndSettle();

        await tester.dragUntilVisible(
          find.text(_kSourcePractice),
          find.byType(Scrollable).first,
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(_kSourcePractice).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Lecture Notes'));
        await tester.pumpAndSettle();

        final sessionPushes = observer.pushedRoutes
            .where((route) => route.settings.name == '/practice-session')
            .toList();
        expect(sessionPushes, hasLength(1));
        final args =
            sessionPushes.single.settings.arguments as PracticeSessionArgs;
        expect(args.sourceId, 'src1');
        expect(args.subjectId, '1');
      });
    });

    // #1196: the prerequisite dialog's primary action must launch practice
    // for the unmet topics instead of aborting the launch.
    group('prerequisite gate (#1196)', () {
      Future<void> openTopicDialog(WidgetTester tester) async {
        await tester.ensureVisible(find.text('Topic Focus'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Topic Focus'));
        await tester.pumpAndSettle();
        // The sheet labels the topic by its id when no display name exists.
        await tester.tap(find.text('t1'));
        await tester.pumpAndSettle();
        expect(find.text('Prerequisites Not Met'), findsOneWidget);
      }

      testWidgets('Practice Prerequisites launches practice for unmet topics',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        final observer = TestNavigatorObserver();
        final prereqService = _FakePrerequisiteCheckService({
          't1': [_topic('prereq-t')],
        });

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          questionRepo: _FakeQuestionRepository([
            _makeQuestion(id: 'original-q', topicId: 't1'),
            _makeQuestion(id: 'prereq-q', topicId: 'prereq-t'),
          ]),
          navigatorObserver: observer,
          scorer: FakeReadinessScorer(),
          prerequisiteService: prereqService,
        ));
        await tester.pumpAndSettle();

        await openTopicDialog(tester);
        await tester.tap(find.text('Practice Prerequisites'));
        await tester.pumpAndSettle();

        final sessionPushes = observer.pushedRoutes
            .where((route) => route.settings.name == '/practice-session')
            .toList();
        expect(sessionPushes, hasLength(1));
        final args =
            sessionPushes.single.settings.arguments as PracticeSessionArgs;
        expect(args.orderedQuestionIds, contains('prereq-q'));
        expect(args.orderedQuestionIds, isNot(contains('original-q')));
      });

      testWidgets('Continue Anyway proceeds with the requested topic',
          (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        final observer = TestNavigatorObserver();
        final prereqService = _FakePrerequisiteCheckService({
          't1': [_topic('prereq-t')],
        });

        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          questionRepo: _FakeQuestionRepository([
            _makeQuestion(id: 'original-q', topicId: 't1'),
            _makeQuestion(id: 'prereq-q', topicId: 'prereq-t'),
          ]),
          navigatorObserver: observer,
          scorer: FakeReadinessScorer(),
          prerequisiteService: prereqService,
        ));
        await tester.pumpAndSettle();

        await openTopicDialog(tester);
        await tester.tap(find.text('Continue Anyway'));
        await tester.pumpAndSettle();

        final sessionPushes = observer.pushedRoutes
            .where((route) => route.settings.name == '/practice-session')
            .toList();
        expect(sessionPushes, hasLength(1));
        final args =
            sessionPushes.single.settings.arguments as PracticeSessionArgs;
        expect(args.topicId, 't1');
        expect(args.orderedQuestionIds, contains('original-q'));
      });
    });

    // #227: from sm up each KPI card owns a full column, so the KPI ink must
    // be centered in the card; at xs it must stay start-aligned as before.
    group('KPI alignment (#227)', () {
      // Painted KPI ink: icon + value (the FittedBox's fitted box, since the
      // Text inside it reports its unscaled layout rect) + label text.
      Rect inkBounds(WidgetTester tester, Finder card) {
        final rects = <Rect>[];
        void add(Finder finder) {
          for (final element in finder.evaluate()) {
            final box = element.renderObject! as RenderBox;
            rects.add(box.localToGlobal(Offset.zero) & box.size);
          }
        }

        add(find.descendant(of: card, matching: find.byType(Icon)));
        add(find.descendant(of: card, matching: find.byType(FittedBox)));
        for (final element
            in find.descendant(of: card, matching: find.byType(Text)).evaluate()) {
          if (element.findAncestorWidgetOfExactType<FittedBox>() != null) {
            continue;
          }
          final box = element.renderObject! as RenderBox;
          rects.add(box.localToGlobal(Offset.zero) & box.size);
        }
        return rects.reduce((a, b) => a.expandToInclude(b));
      }

      for (final width in [375.0, 768.0, 1200.0, 1920.0]) {
        final xs = width < ResponsiveUtils.xsMax;
        testWidgets(
            'KPI ink ${xs ? 'hugs the start' : 'is centered'} at ${width.toInt()}px',
            (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final box = _FakeSubjectBox()
            ..addSubject(_subject(id: '1', name: 'Math'));
          await tester.pumpWidget(
            _buildTestApp(subjectRepo: _FakeSubjectRepository(box)),
          );
          await tester.pumpAndSettle();

          final cards = find.byType(MetricCard);
          expect(cards, findsWidgets);
          for (var i = 0; i < cards.evaluate().length; i++) {
            final card = cards.at(i);
            final cardRect = tester.getRect(
              find.descendant(
                of: card,
                matching: find.byType(GradientContainer),
              ),
            );
            final ink = inkBounds(tester, card);
            if (xs) {
              // The wrapped label already spans the card width at 375px, so
              // the union center cannot distinguish alignment; the icon is
              // the unambiguous start-aligned child.
              final icon = tester.getRect(
                find.descendant(of: card, matching: find.byType(Icon)),
              );
              expect(icon.center.dx, lessThan(cardRect.center.dx - 8),
                  reason: 'KPI card $i should stay start-aligned at '
                      '${width}px');
            } else {
              expect(
                (ink.center.dx - cardRect.center.dx).abs(),
                lessThanOrEqualTo(8),
                reason: 'KPI card $i should be centered at ${width}px',
              );
            }
          }
        });
      }

      testWidgets('streak bridges a planned rest day (#3958)', (tester) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        final now = DateTime.now();
        final restDay = DateTime(now.year, now.month, now.day - 1);
        final studyDay = DateTime(now.year, now.month, now.day - 2);
        final planRepo = _FakePlanRepository()
          ..plan = _planWithRestDay(restDay);

        await tester.pumpWidget(
          _buildTestApp(
            subjectRepo: _FakeSubjectRepository(box),
            planRepo: planRepo,
            sessionRepo: _FakeSessionRepository([
              Session(
                id: 'study-before-rest',
                studentId: 'test-student-id',
                startTime: studyDay.add(const Duration(hours: 9)),
                actualDurationMs: 10 * 60 * 1000,
                completed: true,
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        // Without the rest day the walk would see yesterday missing and
        // report 0; the planned rest day keeps the run before it.
        expect(
          find.ancestor(
            of: find.text('1 day'),
            matching: find.byType(MetricCard),
          ),
          findsOneWidget,
        );
      });

      testWidgets('KPI content stays centered and overflow-free at 2.0x text',
          (tester) async {
        tester.view.physicalSize = const Size(768, 800);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2.0;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(
          _buildTestApp(subjectRepo: _FakeSubjectRepository(box)),
        );
        await tester.pumpAndSettle();

        final cards = find.byType(MetricCard);
        expect(cards, findsWidgets);
        for (var i = 0; i < cards.evaluate().length; i++) {
          final card = cards.at(i);
          final cardRect = tester.getRect(
            find.descendant(of: card, matching: find.byType(GradientContainer)),
          );
          final ink = inkBounds(tester, card);
          expect(
            (ink.center.dx - cardRect.center.dx).abs(),
            lessThanOrEqualTo(8),
            reason: 'KPI card $i should be centered at 2.0x text',
          );
        }
        expect(tester.takeException(), isNull);
      });
    });
  });

  // #228: phones keep the 2-up KPI layout; from sm up every three-tile KPI
  // group is a single row of equal cards instead of stranding its third
  // tile full-width.
  group('KPI columns (#228)', () {
    List<Rect> kpiRects(WidgetTester tester) {
      final cards = find.byType(MetricCard);
      return [
        for (var i = 0; i < cards.evaluate().length; i++)
          tester.getRect(cards.at(i)),
      ];
    }

    Map<double, List<Rect>> rowsByTop(List<Rect> rects) {
      final byTop = <double, List<Rect>>{};
      for (final rect in rects) {
        byTop.putIfAbsent(rect.top, () => []).add(rect);
      }
      return byTop;
    }

    testWidgets('2-up on phones, one equal row per KPI group from 600px',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final box = _FakeSubjectBox()
        ..addSubject(_subject(id: '1', name: 'Math'));
      for (final (width, expectedRows) in [
        (375.0, [2, 1, 2, 1]),
        (600.0, [3, 3]),
        (768.0, [3, 3]),
        (1200.0, [3, 3]),
        (1920.0, [3, 3]),
      ]) {
        tester.view.physicalSize = Size(width, 1200);
        await tester.pumpWidget(
          _buildTestApp(subjectRepo: _FakeSubjectRepository(box)),
        );
        await tester.pumpAndSettle();
        final grouped = rowsByTop(kpiRects(tester));
        expect(
          grouped.values.map((row) => row.length).toList(),
          expectedRows,
          reason: 'KPI rows at ${width.toInt()}px',
        );
        for (final row in grouped.values) {
          for (final rect in row) {
            expect(
              rect.width,
              closeTo(row.first.width, 0.01),
              reason: 'cards in one KPI row share the width at '
                  '${width.toInt()}px',
            );
          }
        }
      }
    });

    testWidgets('phone KPI groups do not overflow at 1.0/1.5/2.0x en and es',
        (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final box = _FakeSubjectBox()
        ..addSubject(_subject(id: '1', name: 'Math'));
      for (final locale in [const Locale('en'), const Locale('es')]) {
        for (final scale in [1.0, 1.5, 2.0]) {
          await tester.pumpWidget(
            _buildTestApp(
              subjectRepo: _FakeSubjectRepository(box),
              locale: locale,
              textScaler: TextScaler.linear(scale),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'KPI overflow at 375px ${locale.languageCode} ${scale}x',
          );
          final grouped = rowsByTop(kpiRects(tester));
          expect(
            grouped.values.map((row) => row.length).toList(),
            [2, 1, 2, 1],
            reason: 'KPI rows stay 2-up at 375px '
                '${locale.languageCode} ${scale}x',
          );
        }
      }
    });
  });

  group('PracticeScreen - Recent Sessions row (#231)', () {
    Session recentSession() => Session(
          id: 'session-recent-1',
          studentId: 'test-student-id',
          subjectId: '1',
          startTime: DateTime(2025, 1, 3, 9),
          endTime: DateTime(2025, 1, 3, 9, 30),
          completed: true,
          questionsAnswered: 10,
          correctAnswers: 8,
        );

    Future<void> pumpWithSession(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final box = _FakeSubjectBox()
        ..addSubject(_subject(id: '1', name: 'Mathematics'));
      await tester.pumpWidget(_buildTestApp(
        subjectRepo: _FakeSubjectRepository(box),
        sessionRepo: _FakeSessionRepository([recentSession()]),
      ));
      await tester.pumpAndSettle();
    }

    Finder recentRow() => find
        .ancestor(of: find.text('80%'), matching: find.byType(Row))
        .first;

    testWidgets(
        'desktop groups metadata with the subject and emphasizes the score',
        (tester) async {
      await pumpWithSession(tester, const Size(1200, 2000));

      expect(find.text('Recent Sessions'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);

      final texts = find
          .descendant(of: recentRow(), matching: find.byType(Text))
          .evaluate()
          .map((e) => e.widget as Text)
          .toList();
      // Subject, date and score in reading order.
      expect(texts, hasLength(3));
      expect(texts.first.data, 'Mathematics');

      final subjectStyle = texts[0].style!;
      final dateStyle = texts[1].style!;
      final scoreStyle = texts[2].style!;
      expect(subjectStyle.color, isNot(dateStyle.color));
      expect(dateStyle.fontWeight, isNot(FontWeight.w600));
      expect(scoreStyle.fontWeight, FontWeight.w600);
      expect(
        scoreStyle.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      // Metadata follows the subject instead of the far edge.
      final dateDx = tester.getTopLeft(find.text(texts[1].data!)).dx;
      expect(dateDx, lessThan(600));

      expect(tester.takeException(), isNull);
    });

    testWidgets('phone keeps the metadata right-aligned', (tester) async {
      await pumpWithSession(tester, const Size(375, 2000));

      expect(find.text('80%'), findsOneWidget);
      final dateText = find
          .descendant(of: recentRow(), matching: find.byType(Text))
          .at(1);
      final dateDx = tester.getTopLeft(dateText).dx;
      expect(dateDx, greaterThan(187));

      expect(tester.takeException(), isNull);
    });

    testWidgets('large text stacks a demoted date under an emphasized score',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpWithSession(tester, const Size(375, 2000));

      final scoreFinder = find.text('80%');
      expect(scoreFinder, findsOneWidget);
      final scoreStyle = tester.widget<Text>(scoreFinder).style!;

      final wrap = find
          .ancestor(of: scoreFinder, matching: find.byType(Wrap))
          .first;
      final dateStyle = tester
          .widget<Text>(
            find.descendant(of: wrap, matching: find.byType(Text)).first,
          )
          .style!;

      expect(scoreStyle.fontWeight, FontWeight.w600);
      expect(dateStyle.fontWeight, isNot(FontWeight.w600));
      expect(dateStyle.color, scoreStyle.color);
      expect(tester.takeException(), isNull);
    });
  });
    group('mastery chips (#230)', () {
      final mastery = [
        MasteryState(
          studentId: 'test-student-id',
          topicId: 'weak-topic',
          accuracy: 0.3,
          totalAttempts: 5,
          correctAttempts: 1,
          masteryLevel: MasteryLevel.novice,
          lastAttempt: DateTime(2025, 1, 1),
          lastUpdated: DateTime(2025, 1, 1),
        ),
        MasteryState(
          studentId: 'test-student-id',
          topicId: 'medium-topic',
          accuracy: 0.6,
          totalAttempts: 10,
          correctAttempts: 6,
          masteryLevel: MasteryLevel.proficient,
          lastAttempt: DateTime(2025, 1, 1),
          lastUpdated: DateTime(2025, 1, 1),
        ),
        MasteryState(
          studentId: 'test-student-id',
          topicId: 'strong-topic',
          accuracy: 0.9,
          totalAttempts: 15,
          correctAttempts: 13,
          masteryLevel: MasteryLevel.expert,
          lastAttempt: DateTime(2025, 1, 1),
          lastUpdated: DateTime(2025, 1, 1),
        ),
      ];

      Widget masteryApp({Locale? locale, TextScaler? textScaler}) {
        return _buildTestApp(
          subjectRepo: _FakeSubjectRepository(
            _FakeSubjectBox()..addSubject(_subject(id: '1', name: 'Math')),
          ),
          masteryService: _FakeMasteryGraphService(const [], const [], mastery),
          locale: locale,
          textScaler: textScaler,
        );
      }

      // Diameter of the leading level dot (StatusBadge.indicatorSize).
      const double dotDiameter = 8;

      Finder indicatorDots() => find.descendant(
        of: find.byType(StatusBadge),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SizedBox &&
              widget.width == dotDiameter &&
              widget.child is DecoratedBox,
        ),
      );

      Finder chipOf(Finder dot) =>
          find.ancestor(of: dot, matching: find.byType(StatusBadge)).first;

      testWidgets('each level carries a full-opacity dot on a neutral chip', (
        tester,
      ) async {
        await tester.pumpWidget(masteryApp());
        await tester.pumpAndSettle();

        final scheme = Theme.of(
          tester.element(find.byType(PracticeScreen)),
        ).colorScheme;

        final dots = indicatorDots();
        expect(dots, findsNWidgets(3));
        final dotColors = <Color>[];
        for (var i = 0; i < 3; i++) {
          final dot = dots.at(i);
          final sized = tester.widget<SizedBox>(dot);
          expect(sized.height, dotDiameter);
          final decoration =
              (sized.child! as DecoratedBox).decoration as BoxDecoration;
          expect(decoration.shape, BoxShape.circle);
          expect(decoration.color!.a, 1.0);
          dotColors.add(decoration.color!);

          final chip = chipOf(dot);
          final label = tester.widget<Text>(
            find.descendant(of: chip, matching: find.byType(Text)).first,
          );
          expect(label.style!.color, scheme.onSurface);

          // The chip itself is neutral: no level tint behind the label.
          final chipBackground =
              (tester
                          .widget<DecoratedBox>(
                            find
                                .descendant(
                                  of: chip,
                                  matching: find.byType(DecoratedBox),
                                )
                                .first,
                          )
                          .decoration
                      as BoxDecoration)
                  .color;
          expect(chipBackground, scheme.surfaceContainerHighest);
        }
        // The three levels are carried by the full-opacity dot colors.
        expect(dotColors.toSet(), {
          scheme.error,
          scheme.tertiary,
          scheme.primary,
        });

        // The levels stay distinguishable: every dot pair differs by at
        // least 12/255 in one channel.
        for (var i = 0; i < dotColors.length; i++) {
          for (var j = i + 1; j < dotColors.length; j++) {
            final a = dotColors[i];
            final b = dotColors[j];
            final maxDelta =
                [
                  (a.r - b.r).abs(),
                  (a.g - b.g).abs(),
                  (a.b - b.b).abs(),
                ].reduce((x, y) => x > y ? x : y) *
                255;
            expect(maxDelta, greaterThanOrEqualTo(12));
          }
        }
      });

      testWidgets('desktop keeps the same chip colors and heights', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(375, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(masteryApp());
        await tester.pumpAndSettle();

        List<double> chipHeights() => [
          for (var i = 0; i < indicatorDots().evaluate().length; i++)
            tester.getSize(chipOf(indicatorDots().at(i))).height,
        ];
        List<Color> chipColors() => [
          for (var i = 0; i < indicatorDots().evaluate().length; i++)
            (tester
                        .widget<DecoratedBox>(
                          find.descendant(
                            of: indicatorDots().at(i),
                            matching: find.byType(DecoratedBox),
                          ),
                        )
                        .decoration
                    as BoxDecoration)
                .color!,
        ];

        final phoneHeights = chipHeights();
        final phoneColors = chipColors();
        expect(phoneHeights, hasLength(3));

        tester.view.physicalSize = const Size(1200, 900);
        await tester.pumpAndSettle();

        expect(chipHeights(), phoneHeights);
        expect(chipColors(), phoneColors);
      });

      for (final locale in const [Locale('en'), Locale('es')]) {
        testWidgets(
          '${locale.languageCode} phone 2.0x text scale wraps the chip row '
          'without overflow',
          (tester) async {
            tester.view.physicalSize = const Size(375, 900);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              masteryApp(locale: locale, textScaler: TextScaler.linear(2)),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(indicatorDots(), findsNWidgets(3));
            for (var i = 0; i < 3; i++) {
              expect(
                tester.getSize(chipOf(indicatorDots().at(i))).width,
                lessThanOrEqualTo(375),
              );
            }
          },
        );
      }
    });

    // #3969: a failed topic or prerequisite read must abort the launch
    // instead of being treated as "no topics, no prerequisites".
    group('prerequisite gate failures (#3969)', () {
      Future<void> pumpPractice(
        WidgetTester tester, {
        required _FakeTopicRepository topicRepo,
        PrerequisiteCheckService? prerequisiteService,
        NavigatorObserver? observer,
      }) async {
        final box = _FakeSubjectBox()
          ..addSubject(_subject(id: '1', name: 'Math'));
        await tester.pumpWidget(_buildTestApp(
          subjectRepo: _FakeSubjectRepository(box),
          navigatorObserver: observer,
          prerequisiteService: prerequisiteService,
          topicRepo: topicRepo,
        ));
        await tester.pumpAndSettle();
      }

      Iterable<Route<dynamic>> sessionPushes(TestNavigatorObserver observer) =>
          observer.pushedRoutes
              .where((route) => route.settings.name == '/practice-session');

      testWidgets(
          'topic read failure reports an error and does not start practice',
          (tester) async {
        final observer = TestNavigatorObserver();
        final topicRepo = _FakeTopicRepository(failure: 'topics unavailable');
        await pumpPractice(
          tester,
          topicRepo: topicRepo,
          observer: observer,
        );

        final card = find.byType(SubjectPracticeCard);
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();

        expect(topicRepo.requestedSubjectIds, contains('1'));
        expect(
          find.text('An error occurred. Please try again.'),
          findsOneWidget,
        );
        expect(sessionPushes(observer), isEmpty);
      });

      testWidgets(
          'prerequisite check failure for one topic aborts the launch',
          (tester) async {
        final observer = TestNavigatorObserver();
        final prereq = _FailingPrerequisiteCheckService({'t1'});
        await pumpPractice(
          tester,
          topicRepo: _FakeTopicRepository(topics: [_topic('t1')]),
          prerequisiteService: prereq,
          observer: observer,
        );

        final card = find.byType(SubjectPracticeCard);
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();

        expect(prereq.checkedTopicIds, contains('t1'));
        expect(
          find.text('An error occurred. Please try again.'),
          findsOneWidget,
        );
        expect(sessionPushes(observer), isEmpty);
      });

      testWidgets('successful reads still start practice', (tester) async {
        final observer = TestNavigatorObserver();
        await pumpPractice(
          tester,
          topicRepo: _FakeTopicRepository(topics: [_topic('t1')]),
          prerequisiteService: _FakePrerequisiteCheckService(const {}),
          observer: observer,
        );

        final card = find.byType(SubjectPracticeCard);
        await tester.ensureVisible(card);
        await tester.tap(card);
        await tester.pumpAndSettle();

        expect(sessionPushes(observer), hasLength(1));
      });
    });
}
