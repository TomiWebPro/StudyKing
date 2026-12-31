import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/features/planner/services/planner_advisor_strategy.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:studyking/l10n/generated/app_localizations_es.dart';

/// True when the local zone observes the 2026-03-08 US
/// spring-forward (a 23h day), e.g. America/New_York. The
/// DST regression test below can only reproduce the
/// elapsed-time window bug under such a zone; in zones
/// without that transition it is skipped.
bool _zoneObserves2026UsSpringForward() {
  return DateTime(2026, 3, 9).difference(DateTime(2026, 3, 8)) ==
      const Duration(hours: 23);
}

/// Clock that always reports [fixed], for pinning the
/// generation anchor in DST regression tests.
class _FixedClock implements Clock {
  final DateTime _fixed;
  _FixedClock(this._fixed);

  @override
  DateTime now() => _fixed;
}

/// [StudentIdService] pinned to [id] (no Hive I/O), so tests can prove a
/// plan uses the studentId it was generated for instead of the global
/// singleton (#2043).
class _FixedStudentIdService extends StudentIdService {
  _FixedStudentIdService(this.id);

  final String id;

  @override
  Result<String> getStudentId() => Result.success(id);
}

class FakeMasteryGraphService extends MasteryGraphService {
  final MasteryGraphRepository _fakeRepo;

  /// Student ids passed to [getReadinessScore] / [getReviewUrgency], in
  /// call order, so tests can prove the plan's student is used (#2043).
  final List<String> readinessStudentIds = [];
  final List<String> urgencyStudentIds = [];

  FakeMasteryGraphService(this._fakeRepo)
      : super(
          masteryStateRepo: FakeMasteryStateRepository(),
        );

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return _fakeRepo.getWeakTopics(studentId);
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return _fakeRepo.getAllMasteryStates(studentId);
  }

  @override
  Future<Result<double>> getReadinessScore(String studentId, String topicId) async {
    readinessStudentIds.add(studentId);
    final result = await _fakeRepo.getMasteryState(studentId, topicId);
    if (result.isSuccess && result.data != null) {
      return Result.success(result.data!.readinessScore);
    }
    return Result.success(0.5);
  }

  @override
  Future<Result<double>> getReviewUrgency(String studentId, String topicId) async {
    urgencyStudentIds.add(studentId);
    final result = await _fakeRepo.getMasteryState(studentId, topicId);
    if (result.isSuccess && result.data != null) {
      return Result.success(result.data!.reviewUrgency);
    }
    return Result.success(0.3);
  }
}

class FakeMasteryStateRepository extends MasteryStateRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async {
    return Result.success(MasteryState.initial(studentId: studentId, topicId: topicId));
  }

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    return Result.success([]);
  }
}

class FakeMasteryGraphRepository extends MasteryGraphRepository {
  /// Mastery states returned by [getAllMasteryStates]; when null the
  /// default two-topic fixture below is used.
  List<MasteryState>? injectedMasteryStates;

  /// Dependencies returned by [getAllDependencies]; when null the
  /// default two-topic fixture below is used.
  List<TopicDependency>? injectedDependencies;
  int getMasteryStateCallCount = 0;

  /// Review urgency reported by [getMasteryState] (0.0 keeps the
  /// historical default).
  double injectedReviewUrgency = 0.0;
  /// When true [getAllMasteryStates] fails, exercising the callers'
  /// failure branches.
  bool failOnGetAll = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async {
    getMasteryStateCallCount++;
    final state = MasteryState.initial(studentId: studentId, topicId: topicId).copyWith(
      accuracy: 0.8,
      currentStreak: 5,
      masteryLevel: MasteryLevel.proficient,
      reviewUrgency: injectedReviewUrgency,
    );
    return Result.success(state);
  }

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    if (failOnGetAll) return Result.failure('mastery read failed');
    final states = injectedMasteryStates;
    if (states != null) {
      return Result.success(states);
    }
    return Result.success([
      MasteryState.initial(studentId: studentId, topicId: 'topic1').copyWith(accuracy: 0.9, totalAttempts: 5),
      MasteryState.initial(studentId: studentId, topicId: 'topic2').copyWith(accuracy: 0.7),
    ]);
  }

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(String studentId, String questionId) async {
    return Result.success(QuestionMasteryState.initial(studentId: studentId, questionId: questionId, now: DateTime.now()));
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(QuestionMasteryState state) async => Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getDueQuestions(String studentId, {DateTime? asOf}) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String studentId, {double threshold = 0.5}) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success([
      MasteryState.initial(studentId: studentId, topicId: 'topic1').copyWith(accuracy: 0.4),
    ]);
  }

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async => Result.success({});

  @override
  Future<Result<void>> migrateFromLegacy({required String questionId, String? markscheme, String? correctAnswer, String? explanation}) async => Result.success(null);

  @override
  Future<Result<QuestionEvaluation>> getEvaluation(String questionId) async {
    final evaluation = QuestionEvaluation(
      questionId: questionId,
      correctAnswer: 'test',
      acceptableAnswers: ['A', 'B', 'C', 'D'],
      explanation: 'test',
    );
    return Result.success(evaluation);
  }

  @override
  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) async => Result.success(null);

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async {
    final injected = injectedDependencies;
    if (injected != null) return Result.success(injected);
    return Result.success([
      TopicDependency(topicId: 'topic1', prerequisites: [], downstreamTopics: ['topic2']),
      TopicDependency(topicId: 'topic2', prerequisites: ['topic1'], downstreamTopics: []),
    ]);
  }

  @override
  Future<Result<TopicDependency>> getTopicDependency(String topicId) async {
    final dep = TopicDependency(topicId: topicId);
    return Result.success(dep);
  }

  @override
  Future<Result<void>> updateTopicDependency(TopicDependency dependency) async => Result.success(null);
}

class FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};
  int getCallCount = 0;
  bool failOnGetBySubject = false;
  String getBySubjectError = 'Failed to load topics';

  void addTopic(Topic topic) {
    _topics[topic.id] = topic;
  }

  @override
  Future<Result<void>> init() async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Topic topic) async {
    _topics[topic.id] = topic;
    return Result.success(null);
  }

  @override
  Future<Result<Topic?>> get(String id) async {
    getCallCount++;
    return Result.success(_topics[id]);
  }

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics.values.toList());

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    if (failOnGetBySubject) {
      return Result.failure(getBySubjectError);
    }
    return Result.success(_topics.values.where((t) => t.subjectId == subjectId).toList());
  }

  @override
  Future<Result<List<Topic>>> getByParent(String parentId) async =>
      Result.success(_topics.values.where((t) => t.parentId == parentId).toList());

  @override
  Future<Result<List<Topic>>> getRootTopics() async =>
      Result.success(_topics.values.where((t) => t.parentId == null).toList());

  @override
  Future<Result<void>> delete(String id) async {
    _topics.remove(id);
    return Result.success(null);
  }

  @override
  Future<Result<void>> addParent(Topic topic, String parentId) async {
    return Result.success(null);
  }
}

class FakeSubjectRepository extends SubjectRepository {
  final List<Subject> subjects;

  FakeSubjectRepository([this.subjects = const []]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(subjects);
}

class _BrokenSubjectRepository extends SubjectRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.failure('subjects box unavailable');
}

class _FakePlanRepository extends PlanRepository {
  PersonalLearningPlan? _plan;
  bool throwOnLoad = false;
  bool failOnLoad = false;
  bool failOnInit = false;
  bool failOnSave = false;
  int saveCallCount = 0;

  @override
  Future<Result<void>> init() async {
    if (failOnInit) return Result.failure('plan init failed');
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    if (throwOnLoad) throw Exception('load failed');
    if (failOnLoad) return Result.failure('plan load failed');
    return Result.success(_plan);
  }

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    saveCallCount++;
    if (failOnSave) return Result.failure('plan save failed');
    _plan = plan;
    return Result.success(null);
  }

  @override
  Future<Result<bool>> hasPlan(String studentId) async =>
      Result.success(_plan != null);

  PersonalLearningPlan? get storedPlan => _plan;
}

class _FakePlanAdherenceRepository extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> _records = [];
  bool failOnCreate = false;
  bool failOnGetByStudent = false;
  String? createError;

  /// When true, the next [delete] fails once (then clears), simulating a
  /// Hive delete failure during duplicate cleanup.
  bool failNextDelete = false;

  /// When set, [create] waits for it before writing, so a test can
  /// interleave a second call or a plan mutation mid-record.
  Future<void>? createGate;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PlanAdherenceModel model) async {
    final gate = createGate;
    if (gate != null) await gate;
    if (failOnCreate) {
      return Result.failure(createError ?? 'adherence write failed');
    }
    // Mirror Hive `put` semantics: same-id writes overwrite instead of
    // duplicating, so the service's day-record upsert keeps one row.
    _records.removeWhere((m) => m.id == model.id);
    _records.add(model);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failNextDelete) {
      failNextDelete = false;
      return Result.failure('adherence delete failed');
    }
    _records.removeWhere((m) => m.id == key);
    return Result.success(null);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    if (failOnGetByStudent) return Result.failure('adherence read failed');
    return Result.success(_records.where((m) => m.studentId == studentId).toList()
      ..sort((a, b) => b.date.compareTo(a.date)));
  }

  List<PlanAdherenceModel> get records => List.unmodifiable(_records);
}

class _FakeRoadmapRepository extends RoadmapRepository {
  final Map<String, RoadmapModel> _roadmaps = {};
  int saveCount = 0;
  bool failOnSave = false;

  @override
  Future<Result<void>> init() async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> saveRoadmap(RoadmapModel roadmap) async {
    if (failOnSave) return Result.failure('roadmap save failed');
    _roadmaps[roadmap.id] = roadmap;
    saveCount++;
    return Result.success(null);
  }

  @override
  Future<Result<List<RoadmapModel>>> getRoadmapsByStudent(
      String studentId) async {
    return Result.success(
      _roadmaps.values.where((r) => r.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<RoadmapModel?>> loadRoadmap(String id) async =>
      Result.success(_roadmaps[id]);
}

class _FakeQuestionRepository extends QuestionRepository {
  final List<Question> questions = [];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async => Result.success(questions);
}

Question _questionWithDueDate(String id, String topicId, DateTime? due) {
  return Question(
    id: id,
    text: 'Question $id',
    type: QuestionType.singleChoice,
    subjectId: 'sub-1',
    topicId: topicId,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
    nextReview: due,
  );
}

/// Hand-written fake resolver that records every subject id it is
/// called with, so #963 regressions (student id passed as subject id,
/// or only the first syllabus subject resolved) fail loudly.
class _RecordingSyllabusResolver extends SyllabusResolver {
  final Map<String, List<SyllabusTopicNode>> nodesBySubjectId;
  final List<String> subjectIds = [];

  _RecordingSyllabusResolver(this.nodesBySubjectId)
      : super(
          topicRepository: FakeTopicRepository(),
          masteryRepository: FakeMasteryGraphRepository(),
        );

  @override
  Future<Result<List<SyllabusTopicNode>>> resolveSyllabus({
    required String subjectId,
    String? studentId,
    AppLocalizations? l10n,
  }) async {
    subjectIds.add(subjectId);
    final nodes = nodesBySubjectId[subjectId];
    if (nodes == null || nodes.isEmpty) {
      return Result.failure('no topics for subject $subjectId');
    }
    return Result.success(nodes);
  }
}

PersonalLearningPlan _testPlan(
  DateTime base, {
  int dayCount = 3,
  int targetMinutes = 60,
  int targetQuestions = 15,
}) {
  return PersonalLearningPlan(
    studentId: 'student1',
    generatedAt: base,
    dailyPlans: [
      for (var i = 0; i < dayCount; i++)
        DailyPlan(
          date: base.add(Duration(days: i)),
          dayNumber: i + 1,
          priorityTopics: [],
          reviewQuestionIds: [],
          stretchGoalQuestionIds: [],
          targetQuestions: targetQuestions,
          targetMinutes: targetMinutes,
          focus: 'Study',
        ),
    ],
    summary: PlanSummary(
      totalQuestions: targetQuestions * dayCount,
      totalMinutes: targetMinutes * dayCount,
      newTopics: 1,
      reviewTopics: 0,
      estimatedCoverage: 0.5,
      focusAreas: [],
    ),
    recommendations: [],
    planDurationDays: dayCount,
  );
}

/// One-day plan whose only day is [day].
PersonalLearningPlan _singleDayPlan(DailyPlan day) {
  return PersonalLearningPlan(
    studentId: 'student1',
    generatedAt: day.date,
    dailyPlans: [day],
    summary: PlanSummary(
      totalQuestions: day.targetQuestions,
      totalMinutes: day.targetMinutes,
      newTopics: 1,
      reviewTopics: 0,
      estimatedCoverage: 0.5,
      focusAreas: [],
    ),
    recommendations: [],
    planDurationDays: 1,
  );
}

/// A study day on [day] with one planned topic per id in [topicIds].
DailyPlan _dayWithTopics(
  DateTime day,
  List<String> topicIds, {
  int targetQuestions = 15,
  int targetMinutes = 30,
}) {
  return DailyPlan(
    date: day,
    dayNumber: 1,
    priorityTopics: [
      for (final id in topicIds)
        PlannedTopic(
          topicId: id,
          topicTitle: id,
          priority: 1.0,
          reason: 'test',
          readinessScore: 0.5,
          reviewUrgency: 0.0,
          estimatedQuestions: 5,
          estimatedMinutes: 10,
          reasons: const [],
        ),
    ],
    reviewQuestionIds: const [],
    stretchGoalQuestionIds: const [],
    targetQuestions: targetQuestions,
    targetMinutes: targetMinutes,
    focus: 'Study',
  );
}

final _logger = Logger('PlannerPLSPTest');

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('planner_plsp_test_').path;
    Hive.init(hivePath);
    // The service persists generated plans through the real PlanRepository
    // when no fake is injected; without registered adapters every save
    // failed at the Hive layer (and used to be swallowed).
    HiveInitializer.registerAdapters();
  });

  setUp(() async {
    // Keep the shared plans box isolated between tests now that saves
    // actually succeed.
    if (Hive.isBoxOpen(HiveBoxNames.learningPlans)) {
      await Hive.box<PersonalLearningPlan>(HiveBoxNames.learningPlans).clear();
    }
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      await Directory(hivePath).delete(recursive: true);
    } catch (e, st) {
      _logger.w('Cleanup failed: $e', e, st);
    }
  });

  group('PlanGenerationConfig', () {
    test('creates config with default values', () {
      final config = PlanGenerationConfig();

      expect(config.planDurationDays, equals(7));
      expect(config.targetQuestionsPerDay, equals(15));
      expect(config.targetMinutesPerDay, equals(30.0));
      expect(config.masteryThreshold, equals(0.8));
      expect(config.maxQuestionsPerTopic, equals(10));
      expect(config.includeRestDays, isFalse);
      expect(config.restDayFrequency, equals(7));
    });

    test('creates config with custom values', () {
      final config = PlanGenerationConfig(
        planDurationDays: 14,
        targetQuestionsPerDay: 20,
        targetMinutesPerDay: 45.0,
        masteryThreshold: 0.9,
        maxQuestionsPerTopic: 15,
        includeRestDays: true,
        restDayFrequency: 3,
      );

      expect(config.planDurationDays, equals(14));
      expect(config.targetQuestionsPerDay, equals(20));
      expect(config.targetMinutesPerDay, equals(45.0));
      expect(config.masteryThreshold, equals(0.9));
      expect(config.maxQuestionsPerTopic, equals(15));
      expect(config.includeRestDays, isTrue);
      expect(config.restDayFrequency, equals(3));
    });

    test('clamps planDurationDays to the supported range', () {
      // One DailyPlan is built and persisted per day, so a huge value must
      // never reach generation (#2128).
      final oversized = PlanGenerationConfig(planDurationDays: 100000);
      expect(
        oversized.planDurationDays,
        equals(PlanGenerationConfig.maxPlanDurationDays),
      );

      final nonPositive = PlanGenerationConfig(planDurationDays: 0);
      expect(nonPositive.planDurationDays, equals(1));

      final inRange = PlanGenerationConfig(planDurationDays: 30);
      expect(inRange.planDurationDays, equals(30));
    });
  });

  group('PersonalLearningPlanService', () {
    late PersonalLearningPlanService service;
    late FakeMasteryGraphRepository mockRepo;
    late FakeTopicRepository mockTopicRepo;
    late _FakePlanRepository genPlanRepo;

    setUp(() {
      mockRepo = FakeMasteryGraphRepository();
      mockTopicRepo = FakeTopicRepository();
      // Generation now propagates a failed plan save (#517), so the
      // generation tests must not fall through to the real Hive-backed
      // PlanRepository (its box is not open here).
      genPlanRepo = _FakePlanRepository();
      service = PersonalLearningPlanService(
        masteryService: FakeMasteryGraphService(mockRepo),
        repository: mockRepo,
        topicRepository: mockTopicRepo,
        planRepository: genPlanRepo,
        config: PlanGenerationConfig(planDurationDays: 3),
        l10n: AppLocalizationsEn(),
      );
    });

    group('generatePlan', () {
      test('generates plan successfully', () async {
        final result = await service.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.studentId, equals('student1'));
        expect(result.data!.dailyPlans.length, equals(3));
        expect(result.data!.planDurationDays, equals(3));
      });

      test('returns failure when saving the generated plan fails', () async {
        final planRepo = _FakePlanRepository()..failOnSave = true;
        final failingSaveService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          topicRepository: mockTopicRepo,
          planRepository: planRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await failingSaveService.generatePlan('student1');

        expect(result.isFailure, isTrue,
            reason: 'a failed plan save must be surfaced, not swallowed '
                'behind a success result');
        expect(result.error, contains('plan save failed'));
        expect(planRepo.saveCallCount, equals(1));
      });

      test('generates plan with correct config', () async {
        final customConfig = PlanGenerationConfig(
          planDurationDays: 5,
          targetQuestionsPerDay: 10,
          targetMinutesPerDay: 20.0,
        );

        final serviceWithConfig = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: customConfig,
          l10n: AppLocalizationsEn(),
        );

        final result = await serviceWithConfig.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.planDurationDays, equals(5));
        expect(result.data!.targetQuestionsPerDay, equals(10));
        expect(result.data!.targetMinutesPerDay, equals(20.0));
      });

      test('generates consecutive calendar dates across spring-forward', () async {
        // Regression: the empty-mastery plan dated its daily
        // plans with elapsed-time `add(Duration(days: n))`.
        // Anchored at 23:30 on the eve of the 2026-03-08
        // spring-forward, each elapsed day crosses the +1h
        // shift, so the transition day itself (2026-03-08,
        // a 23h day) was never scheduled and the plan ran
        // one calendar day long.
        if (!_zoneObserves2026UsSpringForward()) return;

        mockRepo.injectedMasteryStates = [];
        final dstService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
          clock: _FixedClock(DateTime(2026, 3, 7, 23, 30)),
        );

        final result = await dstService.generatePlan(
          'student1',
          courseName: 'IB Physics',
        );

        expect(result.isSuccess, isTrue);
        final dates = result.data!.dailyPlans.map((d) => d.date).toList();
        expect(dates, hasLength(3));
        expect(dates[0].isSameDay(DateTime(2026, 3, 7)), isTrue);
        // Pre-fix, elapsed +24h from 23:30 EST landed on
        // 2026-03-09 00:30 EDT, skipping 2026-03-08 entirely.
        expect(dates[1].isSameDay(DateTime(2026, 3, 8)), isTrue);
        expect(dates[2].isSameDay(DateTime(2026, 3, 9)), isTrue);
      });

      test('attaches each due question to its own plan day window', () async {
        // Issue #1265: a single `now` for every day attached future-due
        // questions to no day and today's due question to every day.
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'topic1')
              .copyWith(accuracy: 0.9, reviewUrgency: 0.9),
        ];
        mockRepo.injectedReviewUrgency = 0.9;
        final base = DateTime(2026, 1, 10, 9, 0);
        final questionRepo = _FakeQuestionRepository();
        questionRepo.questions.addAll([
          _questionWithDueDate(
              'q-overdue', 'topic1', base.subtract(const Duration(days: 1))),
          _questionWithDueDate('q-today', 'topic1', base),
          _questionWithDueDate(
              'q-day2', 'topic1', base.add(const Duration(days: 1))),
          _questionWithDueDate(
              'q-day10', 'topic1', base.add(const Duration(days: 9))),
        ]);
        final questionService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          topicRepository: mockTopicRepo,
          planRepository: _FakePlanRepository(),
          questionRepository: questionRepo,
          config: PlanGenerationConfig(
            planDurationDays: 3,
            maxQuestionsPerTopic: 30,
          ),
          clock: _FixedClock(base),
        );

        final result = await questionService.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        final plans = result.data!.dailyPlans;
        expect(plans[0].priorityTopics, isNotEmpty);
        // Overdue and today's due question are reviewed on the first
        // study day only.
        expect(plans[0].reviewQuestionIds,
            containsAll(['q-overdue', 'q-today']));
        // A question due on day 2 lands on day 2, not day 1.
        expect(plans[0].reviewQuestionIds, isNot(contains('q-day2')));
        expect(plans[1].reviewQuestionIds, contains('q-day2'));
        expect(plans[1].reviewQuestionIds, isNot(contains('q-today')));
        // Due after the horizon: attached to no day rather than every day.
        expect(
          plans.expand((p) => p.reviewQuestionIds),
          isNot(contains('q-day10')),
        );
      });

      test('returns failure when mastery states fail', () async {
        final failingRepo = _FailingMasteryGraphRepository();
        final failingService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(failingRepo),
          repository: failingRepo,
          topicRepository: mockTopicRepo,
          l10n: AppLocalizationsEn(),
        );

        final result = await failingService.generatePlan('student1');

        expect(result.isFailure, isTrue);
      });

      test('logs a warning when repository init fails during plan build', () async {
        final logs = <String>[];
        final original = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
        addTearDown(() => debugPrint = original);

        final failingRepo = _FailingMasteryGraphRepository();
        final failingService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(failingRepo),
          repository: failingRepo,
          topicRepository: mockTopicRepo,
          l10n: AppLocalizationsEn(),
        );

        final result = await failingService.generatePlan('student1');

        expect(result.isFailure, isTrue);
        expect(
          logs.where((l) =>
              l.contains('[W]') &&
              l.contains('Failed to initialize repository for plan build')),
          isNotEmpty,
        );
      });

      test('generates plan with recommendations', () async {
        final result = await service.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.recommendations, isNotEmpty);
      });

      test('generates plan with summary', () async {
        final result = await service.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.summary, isNotNull);
        expect(result.data!.summary.totalQuestions, greaterThan(0));
        expect(result.data!.summary.totalMinutes, greaterThan(0));
      });

      test('summary counts unstudied topics as new and weak/overdue topics as review, not mastered topics', () async {
        mockRepo.injectedMasteryStates = [
          // Mastered topic (readiness > 0.8) classifies as 'stretch' —
          // it must count as neither a new nor a review topic.
          MasteryState.initial(studentId: 'student1', topicId: 'mastered').copyWith(
            accuracy: 0.95,
            currentStreak: 10,
            readinessScore: 0.95,
            reviewUrgency: 0.1,
            masteryLevel: MasteryLevel.expert,
          ),
          // Topic still below developing mastery classifies as
          // 'foundational' — genuinely new to the student.
          MasteryState.initial(studentId: 'student1', topicId: 'fresh').copyWith(
            accuracy: 0.7,
            readinessScore: 0.5,
            reviewUrgency: 0.2,
            masteryLevel: MasteryLevel.novice,
          ),
          // Low accuracy classifies as 'weakness' — needs review.
          MasteryState.initial(studentId: 'student1', topicId: 'weak').copyWith(
            accuracy: 0.4,
            readinessScore: 0.4,
            reviewUrgency: 0.2,
            masteryLevel: MasteryLevel.developing,
          ),
          // High forgetting risk classifies as 'review_urgent' — review.
          MasteryState.initial(studentId: 'student1', topicId: 'overdue').copyWith(
            accuracy: 0.7,
            readinessScore: 0.5,
            reviewUrgency: 0.9,
            masteryLevel: MasteryLevel.developing,
          ),
        ];

        final result = await service.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.summary.newTopics, equals(1));
        expect(result.data!.summary.reviewTopics, equals(2));
      });

      test('generates plan successfully without l10n (no null-check crash)',
          () async {
        final serviceWithoutL10n = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
        );

        final result = await serviceWithoutL10n.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.dailyPlans, hasLength(3));
        for (final day in result.data!.dailyPlans) {
          expect(day.focus, isNotEmpty);
        }
        for (final recommendation in result.data!.recommendations) {
          expect(recommendation.reason, isNotEmpty);
        }
      });

      test('updateLocalization refreshes locale for subsequently generated plans',
          () async {
        final serviceWithoutL10n = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 1),
        );

        final before = await serviceWithoutL10n.generatePlan('student1');
        expect(before.isSuccess, isTrue);
        expect(before.data!.dailyPlans.first.focus, isNotEmpty);

        serviceWithoutL10n.updateLocalization(AppLocalizationsEs());

        final after = await serviceWithoutL10n.generatePlan('student1');
        expect(after.isSuccess, isTrue);
        // The persisted focus is locale-independent (#3930): it is a
        // descriptor that resolves to the Spanish label under es instead of
        // storing the Spanish text.
        expect(
          PlanText.resolve(after.data!.dailyPlans.first.focus, AppLocalizationsEs()),
          contains('repaso'),
        );
      });

      test('persists locale-independent text instead of es labels (#3930)',
          () async {
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'weak')
              .copyWith(
            accuracy: 0.4,
            readinessScore: 0.4,
            reviewUrgency: 0.9,
            currentStreak: 1,
            masteryLevel: MasteryLevel.developing,
          ),
        ];
        final es = AppLocalizationsEs();
        final esService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: es,
        );

        final result = await esService.generatePlan('student1');
        expect(result.isSuccess, isTrue);
        final plan = result.data!;

        final esLabels = <String>{
          es.planRestAndReview,
          es.planGeneralReview,
          es.planFocusWeakAreas,
          es.planPracticeAndReview,
          es.planHighMastery,
          es.planGoodProgress,
          es.planDeveloping,
          es.planAtRisk,
          es.planNeedsAttention,
          es.planAccuracyLow,
          es.planReviewOverdue,
          es.planStreakLow,
          es.planPrerequisite,
          es.planPartOfSyllabusGoal,
          es.planRequiredForDependent,
          es.planWeakPerformance,
          es.planHighForgettingRisk,
          es.planNewSyllabusTopic,
        };

        void expectLocaleIndependent(String? stored, String context) {
          if (stored == null) return;
          expect(PlanText.containsDescriptor(stored), isTrue,
              reason: '$context: $stored');
          for (final label in esLabels) {
            expect(stored, isNot(contains(label)),
                reason: '$context leaked es label: $stored');
          }
          // Still renders in both locales.
          expect(PlanText.resolve(stored, es), isNotEmpty);
          expect(PlanText.resolve(stored, AppLocalizationsEn()), isNotEmpty);
        }

        for (final day in plan.dailyPlans) {
          expectLocaleIndependent(day.focus, 'DailyPlan.focus');
        }
        for (final rec in plan.recommendations) {
          expectLocaleIndependent(rec.reason, 'PlanRecommendation.reason');
          expectLocaleIndependent(
              rec.prerequisiteReason, 'PlanRecommendation.prerequisiteReason');
          expectLocaleIndependent(
              rec.weaknessReason, 'PlanRecommendation.weaknessReason');
          expectLocaleIndependent(
              rec.reviewReason, 'PlanRecommendation.reviewReason');
          for (final explanation in rec.explanations) {
            expectLocaleIndependent(
                explanation, 'PlanRecommendation.explanations');
          }
        }
      });

      test('includes rest days when configured', () async {
        final configWithRest = PlanGenerationConfig(
          planDurationDays: 7,
          includeRestDays: true,
          restDayFrequency: 3,
        );

        final serviceWithRest = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: configWithRest,
          l10n: AppLocalizationsEn(),
        );

        final result = await serviceWithRest.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        final hasRestDay = result.data!.dailyPlans.any((d) => d.isRestDay);
        expect(hasRestDay, isTrue);
      });

      test('rest days do not advance the topic rotation (#3308)', () async {
        // Regression (#3308): the empty-mastery loop indexed the topic by
        // calendar day, so every rest day burned a rotation slot. With 7
        // topics, 14 days and a rest day every 7th day, topic 7 was never
        // taught at all.
        final emptyRepo = _EmptyMasteryGraphRepository();
        final subjectRepo = FakeSubjectRepository([
          Subject(id: 'subj1', name: 'Chemistry'),
        ]);
        final topicRepo = FakeTopicRepository();
        for (var i = 1; i <= 7; i++) {
          topicRepo.addTopic(
            Topic(
              id: 'topic$i',
              subjectId: 'subj1',
              title: 'Topic $i',
              description: '',
              syllabusText: '',
            ),
          );
        }
        final rotationService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: topicRepo,
          subjectRepository: subjectRepo,
          config: PlanGenerationConfig(
            planDurationDays: 14,
            includeRestDays: true,
            restDayFrequency: 7,
          ),
          l10n: AppLocalizationsEn(),
        );

        final result = await rotationService.generatePlan(
          'student1',
          courseName: 'Chemistry',
        );

        expect(result.isSuccess, isTrue);
        final plan = result.data!;
        // Both rest days stay empty.
        final restDays = plan.dailyPlans.where((d) => d.isRestDay).toList();
        expect(restDays.map((d) => d.dayNumber), [7, 14]);
        for (final day in restDays) {
          expect(day.priorityTopics, isEmpty);
          expect(day.reviewQuestionIds, isEmpty);
          expect(day.stretchGoalQuestionIds, isEmpty);
          expect(day.targetQuestions, 0);
          expect(day.targetMinutes, 0);
        }
        // Day eight teaches topic seven...
        final day8 = plan.dailyPlans.firstWhere((d) => d.dayNumber == 8);
        expect(day8.priorityTopics.single.topicTitle, 'Topic 7');
        // ...and all seven topics appear before any repetition.
        final taught = plan.dailyPlans
            .where((d) => !d.isRestDay)
            .map((d) => d.priorityTopics.single.topicId)
            .toList();
        expect(taught.take(7).toSet(), hasLength(7));
        expect(taught[7], taught[0]);
      });

      test('summary folds the day targets when rest days are enabled', () async {
        // Regression (#2852): the empty-mastery plan multiplied the daily
        // config by the plan length, counting zero-target rest days as full
        // workload and breaking the documented summary == dailyPlans fold.
        final emptyRepo = _EmptyMasteryGraphRepository();
        final summaryService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(
            planDurationDays: 7,
            includeRestDays: true,
            restDayFrequency: 3,
          ),
          l10n: AppLocalizationsEn(),
        );

        final result = await summaryService.generatePlan(
          'student1',
          courseName: 'Chemistry',
        );

        expect(result.isSuccess, isTrue);
        final plan = result.data!;
        expect(plan.dailyPlans.where((d) => d.isRestDay), isNotEmpty);
        expect(
          plan.summary.totalQuestions,
          plan.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetQuestions),
        );
        expect(
          plan.summary.totalMinutes,
          plan.dailyPlans.fold<int>(0, (sum, d) => sum + d.targetMinutes),
        );
        // Rest days carry zero targets, so the folded summary is strictly
        // smaller than the config multiplication it used to report.
        expect(plan.summary.totalQuestions, lessThan(15 * 7));
        expect(plan.summary.totalMinutes, lessThan(30 * 7));
      });

      test('masteryThreshold decides which topics count as completed', () async {
        // A topic at 0.75 accuracy counts as completed at a 0.7 threshold
        // and not at 0.8, so its dependent topic is only scheduled in the
        // first case (#2853: the configured threshold used to be dead and
        // an enum-index comparison decided instead).
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'topic1')
              .copyWith(
                  accuracy: 0.75,
                  totalAttempts: 5,
                  masteryLevel: MasteryLevel.developing),
          MasteryState.initial(studentId: 'student1', topicId: 'topic2')
              .copyWith(
                  accuracy: 0.4,
                  totalAttempts: 5,
                  masteryLevel: MasteryLevel.developing),
        ];
        mockRepo.injectedDependencies = [
          TopicDependency(topicId: 'topic1', downstreamTopics: ['topic2']),
          // Readiness is not the gate under test here.
          TopicDependency(
            topicId: 'topic2',
            prerequisites: ['topic1'],
            masteryThreshold: 0.0,
          ),
        ];

        Future<Set<String>> scheduledTopicIds(double threshold) async {
          final gatedService = PersonalLearningPlanService(
            masteryService: FakeMasteryGraphService(mockRepo),
            repository: mockRepo,
            planRepository: genPlanRepo,
            topicRepository: mockTopicRepo,
            config: PlanGenerationConfig(
              planDurationDays: 1,
              targetQuestionsPerDay: 30,
              targetMinutesPerDay: 90,
              masteryThreshold: threshold,
            ),
            l10n: AppLocalizationsEn(),
          );
          final result = await gatedService.generatePlan('student1');
          expect(result.isSuccess, isTrue);
          return result.data!.dailyPlans
              .expand((d) => d.priorityTopics)
              .map((t) => t.topicId)
              .toSet();
        }

        expect(await scheduledTopicIds(0.7), contains('topic2'));
        expect(await scheduledTopicIds(0.8), isNot(contains('topic2')));
      });

      test('a single correct answer is not mastery evidence', () async {
        mockRepo.injectedDependencies = [
          TopicDependency(topicId: 'topic1', downstreamTopics: ['topic2']),
          // Readiness is not the gate under test here.
          TopicDependency(
            topicId: 'topic2',
            prerequisites: ['topic1'],
            masteryThreshold: 0.0,
          ),
        ];

        final oneDayService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(
            planDurationDays: 1,
            targetQuestionsPerDay: 30,
            targetMinutesPerDay: 90,
          ),
          l10n: AppLocalizationsEn(),
        );

        Future<Set<String>> firstDayFor(MasteryState topic1) async {
          mockRepo.injectedMasteryStates = [
            topic1,
            MasteryState.initial(studentId: 'student1', topicId: 'topic2')
                .copyWith(accuracy: 0.4, totalAttempts: 5),
          ];
          final result = await oneDayService.generatePlan('student1');
          expect(result.isSuccess, isTrue);
          return result.data!.dailyPlans.first.priorityTopics
              .map((t) => t.topicId)
              .toSet();
        }

        // One lucky answer: 100% accuracy from a single attempt must not
        // complete the topic nor satisfy its dependent's prerequisite
        // within the same day.
        expect(
          await firstDayFor(
            MasteryState.initial(studentId: 'student1', topicId: 'topic1')
                .copyWith(accuracy: 1.0, totalAttempts: 1),
          ),
          isNot(contains('topic2')),
        );
        // A restored state can carry accuracy with zero attempts.
        expect(
          await firstDayFor(
            MasteryState.initial(studentId: 'student1', topicId: 'topic1')
                .copyWith(accuracy: 0.9),
          ),
          isNot(contains('topic2')),
        );
        // The same accuracy backed by real practice completes the
        // prerequisite, so its dependent is scheduled the same day.
        expect(
          await firstDayFor(
            MasteryState.initial(studentId: 'student1', topicId: 'topic1')
                .copyWith(accuracy: 0.9, totalAttempts: 5),
          ),
          contains('topic2'),
        );
      });

      test('returns failure when topicMastery isEmpty and no courseName or syllabusGoals', () async {
        final emptyRepo = _EmptyMasteryGraphRepository();
        final emptyService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          l10n: AppLocalizationsEn(),
        );

        final result = await emptyService.generatePlan('student1');

        expect(result.isFailure, isTrue);
        expect(result.error, contains('add a subject'));
      });

      test('uses seed curriculum topics (not placeholders) for exact IB Chemistry', () async {
        final emptyRepo = _EmptyMasteryGraphRepository();
        final emptyService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await emptyService.generatePlan(
          'student1',
          courseName: 'IB Chemistry',
        );

        expect(result.isSuccess, isTrue);
        final plan = result.data!;

        // No placeholder titles like "Chemistry - Topic 1".
        final topicTitles = plan.dailyPlans
            .expand((dp) => dp.priorityTopics)
            .map((t) => t.topicTitle)
            .toList();
        expect(
          topicTitles.any((t) => t.contains('Topic 1') && t.contains('Chemistry - ')),
          isFalse,
          reason: 'Should not contain placeholder topics',
        );
        // Should contain real seed curriculum topic titles.
        expect(topicTitles, contains('Stoichiometric Relationships'));

        // Topic IDs should be seed-based, not "generated_*".
        final topicIds = plan.dailyPlans
            .expand((dp) => dp.priorityTopics)
            .map((t) => t.topicId)
            .toList();
        expect(
          topicIds.any((id) => id.startsWith('generated_')),
          isFalse,
          reason: 'Should use seed-based topic IDs, not generated placeholders',
        );
        expect(
          topicIds.any((id) => id.startsWith('seed_')),
          isTrue,
        );

        // Metadata should mark the plan as AI-generated with seed validation.
        expect(plan.metadata, isNotNull);
        expect(plan.metadata!['ai-generated'], isTrue);
        expect(plan.metadata!['validation_status'], 'seed_curriculum');
        expect(plan.metadata!['seed_curriculum_name'], 'IB Chemistry');
      });

      test(
          'does not silently guess a curriculum for "Math AA" (#1694)',
          () async {
        // The AA/AI qualifier is not a keyword to score: without an exact
        // curriculum name the plan keeps placeholders instead of linking a
        // possibly wrong IB/A-Level Mathematics entry.
        final emptyRepo = _EmptyMasteryGraphRepository();
        final emptyService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await emptyService.generatePlan(
          'student1',
          courseName: 'Math AA',
        );

        expect(result.isSuccess, isTrue);
        final plan = result.data!;
        final topicIds = plan.dailyPlans
            .expand((dp) => dp.priorityTopics)
            .map((t) => t.topicId)
            .toList();
        expect(topicIds.any((id) => id.startsWith('seed_')), isFalse);
        expect(topicIds.any((id) => id.startsWith('generated_')), isTrue);
        expect(plan.metadata?['validation_status'], isNot('seed_curriculum'));
      });

      test('falls back to placeholders when no seed curriculum matches', () async {
        final emptyRepo = _EmptyMasteryGraphRepository();
        final emptyService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await emptyService.generatePlan(
          'student1',
          courseName: 'Quantum Mechanics',
        );

        expect(result.isSuccess, isTrue);
        final plan = result.data!;

        // No seed match → placeholders remain.
        final topicTitles = plan.dailyPlans
            .expand((dp) => dp.priorityTopics)
            .map((t) => t.topicTitle)
            .toList();
        expect(
          topicTitles.any((t) => t.contains('Quantum Mechanics - Topic')),
          isTrue,
        );
        // Placeholder topic IDs.
        final topicIds = plan.dailyPlans
            .expand((dp) => dp.priorityTopics)
            .map((t) => t.topicId)
            .toList();
        expect(
          topicIds.any((id) => id.startsWith('generated_')),
          isTrue,
        );
      });

      test('placeholder topic ids are stable across cycles', () async {
        final emptyRepo = _EmptyMasteryGraphRepository();
        final emptyService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 7),
          l10n: AppLocalizationsEn(),
        );

        final result = await emptyService.generatePlan(
          'student1',
          courseName: 'Quantum Mechanics',
        );

        expect(result.isSuccess, isTrue);
        final plan = result.data!;

        // 7 days → 3 placeholder topics, so every title repeats at least
        // once. A repeated title must keep the same topic id.
        final idsByTitle = <String, Set<String>>{};
        for (final day in plan.dailyPlans) {
          for (final topic in day.priorityTopics) {
            idsByTitle.putIfAbsent(topic.topicTitle, () => <String>{})
                .add(topic.topicId);
          }
        }
        expect(idsByTitle, isNotEmpty);
        for (final entry in idsByTitle.entries) {
          expect(
            entry.value,
            hasLength(1),
            reason: '${entry.key} must map to one stable topic id',
          );
        }
        // The first cycle keeps the historical index-based id.
        expect(
          plan.dailyPlans.first.priorityTopics.first.topicId,
          'generated_1_student1',
        );
      });

      test('generates plan with advisor metadata when advisor is provided', () async {
        final advisor = FakePlannerAdvisorStrategy();
        final serviceWithAdvisor = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
          advisor: advisor,
        );

        final result = await serviceWithAdvisor.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.metadata, isNotNull);
        expect(result.data!.metadata!.containsKey('advisor_analysis'), isTrue);
      });

      test('cycles recommendations across a long plan and enforces the per-topic cap', () async {
        // Six topics and a 30-day plan: the recommendation list must cycle
        // (the old code scheduled each recommendation once, so every day after
        // the list was exhausted was a zero-target study day) and
        // maxQuestionsPerTopic must throttle the repeats.
        mockRepo.injectedMasteryStates = [
          for (var i = 1; i <= 6; i++)
            MasteryState.initial(studentId: 'student1', topicId: 'topic$i')
                .copyWith(accuracy: 0.5),
        ];
        final longService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 30),
          l10n: AppLocalizationsEn(),
        );

        final result = await longService.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        final plan = result.data!;
        expect(plan.dailyPlans, hasLength(30));
        // No zero-target study day: every day is either content or a rest day.
        for (final day in plan.dailyPlans) {
          if (day.isRestDay) continue;
          expect(day.priorityTopics, isNotEmpty);
          expect(day.targetQuestions, greaterThan(0));
        }
        expect(plan.dailyPlans.where((d) => !d.isRestDay), isNotEmpty);

        final appearances = <String, int>{};
        final questionsPerTopic = <String, int>{};
        for (final day in plan.dailyPlans) {
          for (final topic in day.priorityTopics) {
            appearances[topic.topicId] = (appearances[topic.topicId] ?? 0) + 1;
            questionsPerTopic[topic.topicId] =
                (questionsPerTopic[topic.topicId] ?? 0) +
                    topic.estimatedQuestions;
          }
        }
        // A topic is revisited across days...
        expect(appearances.values.any((count) => count > 1), isTrue);
        // ...but never past the configured cap, which is actually reached.
        expect(questionsPerTopic.values.every((q) => q <= 10), isTrue);
        expect(questionsPerTopic.values.any((q) => q == 10), isTrue);
      });

      test('pre-fetches topic data once per unique topic, not per day', () async {
        // With a long plan, topic lookups must be batched (pre-fetched for all
        // unique topics before the day loop), not repeated per-day-per-topic.
        mockTopicRepo.getCallCount = 0;
        mockRepo.getMasteryStateCallCount = 0;

        mockTopicRepo.addTopic(Topic(
          id: 'topic1', subjectId: 'subj', title: 'Topic 1',
          description: '', syllabusText: '',
        ));
        mockTopicRepo.addTopic(Topic(
          id: 'topic2', subjectId: 'subj', title: 'Topic 2',
          description: '', syllabusText: '',
        ));

        // 365-day plan with only 2 unique topics.
        final largeService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(planDurationDays: 365),
          l10n: AppLocalizationsEn(),
        );

        final result = await largeService.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data!.dailyPlans.length, equals(365));

        // _getTopicTitle + _getSubjectId each call _topicRepository.get once
        // per unique topic = 2 × 2 = 4, NOT 2 × 365 × 2.
        expect(mockTopicRepo.getCallCount, lessThanOrEqualTo(4));

        // _getReadinessScore + _getReviewUrgency each call
        // getMasteryState once per unique topic = 2 × 2 = 4, NOT 2 × 365 × 2.
        expect(mockRepo.getMasteryStateCallCount, lessThanOrEqualTo(4));
      });

      test(
          'readiness and review urgency use the plan studentId, not the StudentIdService singleton (#2043)',
          () async {
        final masteryService = FakeMasteryGraphService(mockRepo);
        final scopedService = PersonalLearningPlanService(
          masteryService: masteryService,
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          // The singleton points at a DIFFERENT student than the plan.
          studentIdService: _FixedStudentIdService('singleton-student'),
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await scopedService.generatePlan('plan-student');

        expect(result.isSuccess, isTrue);
        expect(masteryService.readinessStudentIds, isNotEmpty);
        expect(
          masteryService.readinessStudentIds,
          everyElement('plan-student'),
        );
        expect(masteryService.urgencyStudentIds, isNotEmpty);
        expect(
          masteryService.urgencyStudentIds,
          everyElement('plan-student'),
        );
      });
      test('linear 3-topic chain: dependent topics are deferred, not dropped, and all appear (#1239)', () async {
        mockRepo.injectedMasteryStates = [
          for (final id in const ['lin1', 'lin2', 'lin3'])
            MasteryState.initial(studentId: 'student1', topicId: id),
        ];
        mockRepo.injectedDependencies = [
          TopicDependency(topicId: 'lin1', prerequisites: [], downstreamTopics: ['lin2']),
          TopicDependency(topicId: 'lin2', prerequisites: ['lin1'], downstreamTopics: ['lin3']),
          TopicDependency(topicId: 'lin3', prerequisites: ['lin2']),
        ];
        for (final id in const ['lin1', 'lin2', 'lin3']) {
          mockTopicRepo.addTopic(Topic(
            id: id,
            subjectId: 'subj_lin',
            title: 'Topic $id',
            description: '',
            syllabusText: '',
          ));
        }

        final result = await service.generatePlan('student1');

        expect(result.isSuccess, isTrue);
        final scheduledIds = result.data!.dailyPlans
            .expand((d) => d.priorityTopics)
            .map((t) => t.topicId)
            .toList();
        expect(scheduledIds, containsAll(['lin1', 'lin2', 'lin3']));
        expect(scheduledIds.toSet(), hasLength(3));

        int dayOf(String topicId) => result.data!.dailyPlans
            .firstWhere((d) => d.priorityTopics.any((t) => t.topicId == topicId))
            .dayNumber;
        // Prerequisites scheduled on earlier generated days unblock
        // dependents on later days, in chain order.
        expect(dayOf('lin1'), lessThan(dayOf('lin2')));
        expect(dayOf('lin2'), lessThan(dayOf('lin3')));
      });

      group('course scope (#4225)', () {
        final chemistry = Subject(
            id: 'chem-1', name: 'IB Chemistry HL', topicIds: const []);

        PersonalLearningPlanService scoped(SubjectRepository subjects) =>
            PersonalLearningPlanService(
              masteryService: FakeMasteryGraphService(mockRepo),
              repository: mockRepo,
              planRepository: genPlanRepo,
              topicRepository: mockTopicRepo,
              subjectRepository: subjects,
              config: PlanGenerationConfig(planDurationDays: 3),
              l10n: AppLocalizationsEn(),
            );

        setUp(() {
          mockRepo.injectedMasteryStates = [
            for (final id in ['chem-topic-1', 'physics-topic-1'])
              MasteryState.initial(studentId: 'student1', topicId: id),
          ];
          for (final (id, subject) in [
            ('chem-topic-1', 'chem-1'),
            ('physics-topic-1', 'phys-1'),
          ]) {
            mockTopicRepo.addTopic(Topic(
              id: id,
              subjectId: subject,
              title: id,
              description: '',
              syllabusText: '',
            ));
          }
        });

        test('a name matching no subject, or several, is refused', () async {
          for (final (subjects, name) in [
            ([chemistry], 'Chemistry'),
            (
              [
                chemistry,
                Subject(
                    id: 'chem-2', name: 'IB Chemistry HL', topicIds: const []),
              ],
              'IB Chemistry HL',
            ),
          ]) {
            final writes = genPlanRepo.saveCallCount;
            final result = await scoped(FakeSubjectRepository(subjects))
                .generatePlan('student1', courseName: name);

            expect(result.isFailure, isTrue, reason: name);
            expect(genPlanRepo.saveCallCount, writes);
          }
        });

        test('a failed subject or topic read fails the generation', () async {
          final writes = genPlanRepo.saveCallCount;
          final subjectsDown = await scoped(_BrokenSubjectRepository())
              .generatePlan('student1', courseName: 'IB Chemistry HL');
          expect(subjectsDown.isFailure, isTrue);

          mockTopicRepo.failOnGetBySubject = true;
          final topicsDown = await scoped(FakeSubjectRepository([chemistry]))
              .generatePlan('student1', courseName: 'IB Chemistry HL');
          expect(topicsDown.isFailure, isTrue);
          expect(genPlanRepo.saveCallCount, writes);
        });

        test('a subject id picks one of two equally named subjects', () async {
          final result = await scoped(FakeSubjectRepository([
            Subject(id: 'phys-1', name: 'IB Chemistry HL', topicIds: const []),
            chemistry,
          ])).generatePlan('student1',
              courseName: 'IB Chemistry HL', subjectId: 'chem-1');

          final topicIds = {
            for (final day in result.data!.dailyPlans)
              for (final topic in day.priorityTopics) topic.topicId,
            for (final r in result.data!.recommendations) r.topicId,
          };
          expect(topicIds, {'chem-topic-1'});
        });
      });

      test('a course-filtered plan never schedules another subject\'s mastery topics', () async {
        // Issue #519: with mastery only in Physics and a Chemistry course
        // filter, the empty filtered list used to keep the Physics mastery,
        // so a Chemistry plan scheduled Physics topics.
        final scopedService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          subjectRepository: FakeSubjectRepository([
            Subject(id: 'chem-1', name: 'Chemistry', topicIds: ['chem-topic-1']),
          ]),
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );
        mockTopicRepo.addTopic(Topic(
          id: 'chem-topic-1', subjectId: 'chem-1', title: 'Chemical Bonding',
          description: '', syllabusText: '',
        ));
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'physics-topic-1')
              .copyWith(accuracy: 0.9),
        ];

        final result = await scopedService.generatePlan(
          'student1',
          courseName: 'Chemistry',
        );

        expect(result.isSuccess, isTrue);
        final scheduledTopicIds = result.data!.dailyPlans
            .expand((d) => d.priorityTopics)
            .map((t) => t.topicId)
            .toList();
        expect(scheduledTopicIds, isNot(contains('physics-topic-1')),
            reason: 'a Chemistry plan must not schedule Physics topics');
        expect(scheduledTopicIds, contains('chem-topic-1'));
        expect(result.data!.metadata?['empty_mastery_fallback'], isTrue);
      });
    });

    group('resolveSyllabus subject ids (#963)', () {
      Topic topic(String id, String subjectId) => Topic(
            id: id,
            subjectId: subjectId,
            title: 'Title $id',
            description: '',
            syllabusText: '',
          );

      PersonalLearningPlanService serviceWithResolver(
        _RecordingSyllabusResolver resolver,
      ) {
        return PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          topicRepository: mockTopicRepo,
          // Generation propagates a failed plan save (#517): keep the
          // Hive-backed PlanRepository out of these tests too, exactly like
          // the main group's setUp.
          planRepository: _FakePlanRepository(),
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
          syllabusResolver: resolver,
        );
      }

      void seedTopicMastery() {
        // topicB outranks topicA on priority alone (accuracy 0.1 vs
        // 0.9); only the learning-level sort can put topicA first.
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'topicA')
              .copyWith(accuracy: 0.9),
          MasteryState.initial(studentId: 'student1', topicId: 'topicB')
              .copyWith(accuracy: 0.1),
        ];
      }

      _RecordingSyllabusResolver resolverFor(Topic a, Topic b) {
        return _RecordingSyllabusResolver({
          a.subjectId: [
            SyllabusTopicNode(topic: a, prerequisiteTopicIds: const []),
          ],
          b.subjectId: [
            SyllabusTopicNode(topic: b, prerequisiteTopicIds: [a.id]),
          ],
        });
      }

      test('never called with the student id; level order applies across subjects', () async {
        final a = topic('topicA', 'subj-a');
        final b = topic('topicB', 'subj-b');
        mockTopicRepo.addTopic(a);
        mockTopicRepo.addTopic(b);
        seedTopicMastery();
        final resolver = resolverFor(a, b);

        final result = await serviceWithResolver(resolver)
            .generatePlan('student-uuid-123');

        expect(result.isSuccess, isTrue);
        // Behavioral: every distinct subject present is resolved, and
        // the student id never masquerades as a subject id.
        expect(resolver.subjectIds, containsAll(['subj-a', 'subj-b']));
        expect(resolver.subjectIds, isNot(contains('student-uuid-123')));
        final firstDayTopicIds = result.data!.dailyPlans.first.priorityTopics
            .map((t) => t.topicId)
            .toList();
        expect(firstDayTopicIds.first, 'topicA');
        expect(
          firstDayTopicIds.indexOf('topicA'),
          lessThan(firstDayTopicIds.indexOf('topicB')),
        );
      });

      test('resolves every syllabus goal subject, not just the first', () async {
        final a = topic('topicA', 'subj-a');
        final b = topic('topicB', 'subj-b');
        mockTopicRepo.addTopic(a);
        mockTopicRepo.addTopic(b);
        seedTopicMastery();
        final resolver = resolverFor(a, b);

        final result = await serviceWithResolver(resolver)
            .generatePlanFromSyllabus(
          studentId: 'student1',
          syllabusGoals: const [
            SyllabusGoal(subjectId: 'subj-a', subjectTitle: 'A'),
            SyllabusGoal(subjectId: 'subj-b', subjectTitle: 'B'),
          ],
        );

        expect(result.isSuccess, isTrue);
        expect(resolver.subjectIds, containsAll(['subj-a', 'subj-b']));
        expect(resolver.subjectIds, isNot(contains('student1')));
        final firstDayTopicIds = result.data!.dailyPlans.first.priorityTopics
            .map((t) => t.topicId)
            .toList();
        expect(firstDayTopicIds.first, 'topicA');
      });

      test('skips the resolver entirely when no subject id is known', () async {
        // No topics in the repo backing the recommendations, so no
        // subject id can be derived: the resolver must not be called
        // with the student id as a fallback.
        final resolver = _RecordingSyllabusResolver({});

        final result = await serviceWithResolver(resolver)
            .generatePlan('student1');

        expect(result.isSuccess, isTrue);
        expect(resolver.subjectIds, isEmpty);
      });
    });

    group('getNextStudyTopics', () {
      PlannedTopic plannedTopic(String id, double priority) => PlannedTopic(
            topicId: id,
            topicTitle: 'Topic $id',
            priority: priority,
            reason: 'reason',
            readinessScore: 0.5,
            reviewUrgency: 0.3,
            estimatedQuestions: 5,
            estimatedMinutes: 15,
            reasons: const [],
          );

      PersonalLearningPlan planWithTopics(List<PlannedTopic> topics) {
        return PersonalLearningPlan(
          studentId: 'student1',
          generatedAt: DateTime(2026, 1, 1),
          dailyPlans: [
            DailyPlan(
              date: DateTime(2026, 1, 1),
              dayNumber: 1,
              priorityTopics: topics,
              reviewQuestionIds: const [],
              stretchGoalQuestionIds: const [],
              targetQuestions: 10,
              targetMinutes: 30,
              focus: 'Study',
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 30,
            newTopics: topics.length,
            reviewTopics: 0,
            estimatedCoverage: 0.5,
            focusAreas: const [],
          ),
          recommendations: const [],
          planDurationDays: 1,
        );
      }

      PersonalLearningPlanService queryService(_FakePlanRepository planRepo) {
        return PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          topicRepository: mockTopicRepo,
          planRepository: planRepo,
          l10n: AppLocalizationsEn(),
        );
      }

      test('returns topics from the stored plan without writing to it',
          () async {
        final planRepo = _FakePlanRepository();
        final plan = planWithTopics([
          plannedTopic('t1', 0.9),
          plannedTopic('t2', 0.5),
        ]);
        await planRepo.savePlan(plan);
        final savesBefore = planRepo.saveCallCount;

        final result = await queryService(planRepo)
            .getNextStudyTopics('student1', limit: 5);

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((t) => t.topicId).toList(), ['t1', 't2']);
        // The query must not regenerate/overwrite the persisted plan (#2503).
        expect(planRepo.saveCallCount, savesBefore);
        expect(planRepo.storedPlan, same(plan));
      });

      test('respects the limit and sorts by priority', () async {
        final planRepo = _FakePlanRepository();
        await planRepo.savePlan(planWithTopics([
          plannedTopic('low', 0.2),
          plannedTopic('high', 0.9),
          plannedTopic('mid', 0.5),
        ]));

        final result =
            await queryService(planRepo).getNextStudyTopics('student1', limit: 2);

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((t) => t.topicId).toList(), ['high', 'mid']);
      });

      test('returns an empty list when no plan is stored', () async {
        final planRepo = _FakePlanRepository();

        final result = await queryService(planRepo).getNextStudyTopics('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      });

      test('rejects a non-positive limit without touching the plan',
          () async {
        final planRepo = _FakePlanRepository();

        for (final limit in [0, -1]) {
          final result = await queryService(planRepo)
              .getNextStudyTopics('student1', limit: limit);
          expect(result.isFailure, isTrue, reason: 'limit $limit');
        }
        expect(planRepo.saveCallCount, 0);
      });

      test('returns failure when the stored plan cannot be read', () async {
        final planRepo = _FakePlanRepository()..failOnLoad = true;

        final result = await queryService(planRepo).getNextStudyTopics('student1');

        expect(result.isFailure, isTrue);
      });
    });

    group('getAtRiskTopicIds', () {
      test('returns weak topic ids', () async {
        final result = await service.getAtRiskTopicIds('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<List<String>>());
      });

      test('returns failure on error', () async {
        final failingRepo = _FailingMasteryGraphRepository();
        final failingService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(failingRepo),
          repository: failingRepo,
          topicRepository: mockTopicRepo,
          l10n: AppLocalizationsEn(),
        );

        final result = await failingService.getAtRiskTopicIds('student1');

        expect(result.isFailure, isTrue);
      });
    });

    group('getReadyToAdvanceTopicIds', () {
      test('returns ready topic ids', () async {
        final result = await service.getReadyToAdvanceTopicIds('student1');

        expect(result.isSuccess, isTrue);
        expect(result.data, isA<List<String>>());
      });

      test('honours the configured masteryThreshold', () async {
        // A topic at 0.75 mastery with a 3-day streak is ready at a 0.7
        // threshold and not at 0.8 (#2853).
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'topic1')
              .copyWith(accuracy: 0.75, currentStreak: 3),
        ];

        Future<List<String>> readyAt(double threshold) async {
          final gatedService = PersonalLearningPlanService(
            masteryService: FakeMasteryGraphService(mockRepo),
            repository: mockRepo,
            topicRepository: mockTopicRepo,
            config: PlanGenerationConfig(masteryThreshold: threshold),
          );
          final result =
              await gatedService.getReadyToAdvanceTopicIds('student1');
          expect(result.isSuccess, isTrue);
          return result.data!;
        }

        expect(await readyAt(0.7), contains('topic1'));
        expect(await readyAt(0.8), isEmpty);
      });

      test('returns failure on error', () async {
        final failingRepo = _FailingMasteryGraphRepository();
        final failingService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(failingRepo),
          repository: failingRepo,
          topicRepository: mockTopicRepo,
          l10n: AppLocalizationsEn(),
        );

        final result = await failingService.getReadyToAdvanceTopicIds('student1');

        expect(result.isFailure, isTrue);
      });
    });

    group('generatePlanFromSyllabus', () {
      test('generates plan from syllabus goals', () async {
        mockTopicRepo.addTopic(Topic(
          id: 'syl-topic-1',
          subjectId: 'sub_physics',
          title: 'Kinematics',
          description: '',
          syllabusText: '',
        ));
        final result = await service.generatePlanFromSyllabus(
          studentId: 'student1',
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
        );
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!.dailyPlans, hasLength(3));
        expect(result.data!.recommendations, isNotEmpty);
      });

      test('linear 3-topic syllabus generates a plan containing all 3 topics (#1239)', () async {
        mockRepo.injectedMasteryStates = [];
        mockRepo.injectedDependencies = [
          TopicDependency(topicId: 'lin1', prerequisites: [], downstreamTopics: ['lin2']),
          TopicDependency(topicId: 'lin2', prerequisites: ['lin1'], downstreamTopics: ['lin3']),
          TopicDependency(topicId: 'lin3', prerequisites: ['lin2']),
        ];
        for (final id in const ['lin1', 'lin2', 'lin3']) {
          mockTopicRepo.addTopic(Topic(
            id: id,
            subjectId: 'subj_lin',
            title: 'Topic $id',
            description: '',
            syllabusText: '',
          ));
        }

        final result = await service.generatePlanFromSyllabus(
          studentId: 'student1',
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'subj_lin',
              subjectTitle: 'Linear',
              targetDays: 3,
              targetHoursPerDay: 1,
            ),
          ],
        );

        expect(result.isSuccess, isTrue);
        final scheduledIds = result.data!.dailyPlans
            .expand((d) => d.priorityTopics)
            .map((t) => t.topicId)
            .toSet();
        expect(scheduledIds, containsAll(['lin1', 'lin2', 'lin3']));
      });

      test('never schedules mastery topics from unselected subjects', () async {
        // Student selected Math only, but has mastery records in Physics too.
        // Physics topics must not leak into the daily plans: the subject tabs
        // and subject_plans metadata only expose the selected goals.
        mockTopicRepo.addTopic(Topic(
          id: 'math-t1',
          subjectId: 'sub_math',
          title: 'Algebra',
          description: '',
          syllabusText: '',
        ));
        mockTopicRepo.addTopic(Topic(
          id: 'phys-t1',
          subjectId: 'sub_physics',
          title: 'Mechanics',
          description: '',
          syllabusText: '',
        ));
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'math-t1')
              .copyWith(accuracy: 0.5),
          MasteryState.initial(studentId: 'student1', topicId: 'phys-t1')
              .copyWith(accuracy: 0.4),
        ];

        final result = await service.generatePlanFromSyllabus(
          studentId: 'student1',
          syllabusGoals: const [
            SyllabusGoal(
              subjectId: 'sub_math',
              subjectTitle: 'Mathematics',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
        );

        expect(result.isSuccess, isTrue);
        final scheduledTopicIds = result.data!.dailyPlans
            .expand((d) => d.priorityTopics)
            .map((t) => t.topicId)
            .toSet();
        expect(scheduledTopicIds, contains('math-t1'));
        expect(scheduledTopicIds, isNot(contains('phys-t1')));
      });

      test('syllabus and non-syllabus paths agree on completed topics', () async {
        for (final id in const ['agree-t1', 'agree-t2']) {
          mockTopicRepo.addTopic(Topic(
            id: id,
            subjectId: 'sub_agree',
            title: 'Agreement $id',
            description: '',
            syllabusText: '',
          ));
        }
        // Accuracy passes the threshold but the level is still developing:
        // the old syllabus branch completed by enum index while the plain
        // path completed by accuracy, so agree-t2's prerequisite was met in
        // one path and missing in the other.
        mockRepo.injectedMasteryStates = [
          MasteryState.initial(studentId: 'student1', topicId: 'agree-t1')
              .copyWith(
                  accuracy: 0.85,
                  totalAttempts: 5,
                  masteryLevel: MasteryLevel.developing),
          MasteryState.initial(studentId: 'student1', topicId: 'agree-t2')
              .copyWith(accuracy: 0.4, totalAttempts: 5),
        ];
        mockRepo.injectedDependencies = [
          TopicDependency(
              topicId: 'agree-t1', downstreamTopics: ['agree-t2']),
          TopicDependency(
            topicId: 'agree-t2',
            prerequisites: ['agree-t1'],
            masteryThreshold: 0.0,
          ),
        ];

        final oneDayService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(mockRepo),
          repository: mockRepo,
          planRepository: genPlanRepo,
          topicRepository: mockTopicRepo,
          config: PlanGenerationConfig(
            planDurationDays: 1,
            targetQuestionsPerDay: 30,
            targetMinutesPerDay: 90,
          ),
          l10n: AppLocalizationsEn(),
        );

        Future<Set<String>> firstDayFrom(bool syllabus) async {
          final result = syllabus
              ? await oneDayService.generatePlanFromSyllabus(
                  studentId: 'student1',
                  syllabusGoals: const [
                    SyllabusGoal(
                      subjectId: 'sub_agree',
                      subjectTitle: 'Agreement',
                      targetDays: 7,
                      targetHoursPerDay: 2,
                    ),
                  ],
                )
              : await oneDayService.generatePlan('student1');
          expect(result.isSuccess, isTrue);
          return result.data!.dailyPlans.first.priorityTopics
              .map((t) => t.topicId)
              .toSet();
        }

        final syllabusDay = await firstDayFrom(true);
        final plainDay = await firstDayFrom(false);
        expect(syllabusDay, equals(plainDay));
        expect(syllabusDay, contains('agree-t2'));
      });

      test('returns failure, not a zero-workload success plan, when syllabus topic read fails (#1240)', () async {
        final emptyRepo = _EmptyMasteryGraphRepository();
        final failingTopicRepo = FakeTopicRepository()
          ..failOnGetBySubject = true
          ..getBySubjectError = 'topic read failed: box closed';
        final planRepo = _FakePlanRepository();
        final failingService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          topicRepository: failingTopicRepo,
          planRepository: planRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await failingService.generatePlanFromSyllabus(
          studentId: 'student1',
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_physics',
              subjectTitle: 'IB Physics',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('topic read failed'));
        expect(result.data, isNull);
        expect(planRepo.storedPlan, isNull);
      });

      test('returns failure when syllabus topics cannot be loaded and no recommendations exist (#1240)', () async {
        final emptyRepo = _EmptyMasteryGraphRepository();
        final planRepo = _FakePlanRepository();
        final emptyTopicService = PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(emptyRepo),
          repository: emptyRepo,
          topicRepository: FakeTopicRepository(),
          planRepository: planRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
          l10n: AppLocalizationsEn(),
        );

        final result = await emptyTopicService.generatePlanFromSyllabus(
          studentId: 'student1',
          syllabusGoals: [
            const SyllabusGoal(
              subjectId: 'sub_missing',
              subjectTitle: 'Missing',
              targetDays: 7,
              targetHoursPerDay: 2,
            ),
          ],
        );

        expect(result.isFailure, isTrue);
        expect(result.error, contains('no topics'));
        expect(result.data, isNull);
        expect(planRepo.storedPlan, isNull);
      });
    });

    group('with injected fakes', () {
      late _FakePlanRepository planRepo;
      late _FakePlanAdherenceRepository adherenceRepo;
      late _FakeRoadmapRepository roadmapRepo;
      late FakeMasteryGraphRepository masteryRepo;
      late PersonalLearningPlanService svc;

      setUp(() {
        planRepo = _FakePlanRepository();
        adherenceRepo = _FakePlanAdherenceRepository();
        roadmapRepo = _FakeRoadmapRepository();
        masteryRepo = FakeMasteryGraphRepository();
        svc = PersonalLearningPlanService(
          planRepository: planRepo,
          adherenceRepository: adherenceRepo,
          roadmapRepository: roadmapRepo,
          repository: masteryRepo,
          config: PlanGenerationConfig(planDurationDays: 3),
        );
      });

      group('recordDailyAdherence', () {
        test('returns success when no plan exists', () async {
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 10,
            actualMinutes: 30,
          );
          expect(result.isSuccess, isTrue);
        });

        test('each plan keeps its own row after a mid-day switch (#4200)',
            () async {
          final now = DateTime.now();
          PersonalLearningPlan plan(String id) => PersonalLearningPlan(
                planId: id,
                studentId: 'student1',
                generatedAt: now,
                dailyPlans: [
                  DailyPlan(
                    date: now,
                    dayNumber: 1,
                    priorityTopics: [],
                    reviewQuestionIds: [],
                    stretchGoalQuestionIds: [],
                    targetQuestions: 15,
                    targetMinutes: 30,
                  ),
                ],
                summary: PlanSummary(
                  totalQuestions: 15, totalMinutes: 30,
                  newTopics: 1, reviewTopics: 0,
                  estimatedCoverage: 0.5, focusAreas: [],
                ),
                recommendations: [],
              );
          Future<Map<String?, PlanAdherenceModel>> study(
              String id, int minutes) async {
            await planRepo.savePlan(plan(id));
            await svc.recordDailyAdherence(
                studentId: 'student1',
                actualQuestions: 0,
                actualMinutes: minutes);
            final rows = (await adherenceRepo.getByStudent('student1')).data!;
            final byPlan = {for (final r in rows) r.planId: r};
            expect(byPlan, hasLength(rows.length));
            return byPlan;
          }

          final first = (await study('a', 20))['a']!;
          final switched = await study('b', 10);
          expect(switched['a']!.id, first.id);
          expect(switched['a']!.actualMinutes, 20);
          expect(switched['a']!.adherenceScore, first.adherenceScore);
          expect(switched['b']!.actualMinutes, 10);

          final back = await study('a', 5);
          expect(back['a']!.id, first.id);
          expect(back['a']!.actualMinutes, 25);
          expect(back['b']!.actualMinutes, 10);
        });

        test('records adherence with good score', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
          );
          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(adherenceRepo.records.first.adherenceScore, greaterThanOrEqualTo(0.5));
        });

        test('keeps a reported zero distinct from an unobserved dimension',
            () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          // A focus session observes minutes only: the unanswered questions
          // are unknown, not zero (#1938).
          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 0,
            actualMinutes: 30,
            reportedDimensions: {AdherenceDimension.minutes},
          );
          expect(adherenceRepo.records, hasLength(1));
          expect(
            adherenceRepo.records.first.reportedDimensions,
            {AdherenceDimension.minutes},
          );
          expect(adherenceRepo.records.first.adherenceScore, 1.0);

          // A later quiz observes questions: the day now reports both, and
          // its zero answered questions is a real zero, so the merged score
          // drops instead of staying perfect.
          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 0,
            actualMinutes: 0,
            reportedDimensions: {AdherenceDimension.questions},
          );
          expect(adherenceRepo.records, hasLength(1));
          expect(
            adherenceRepo.records.first.reportedDimensions,
            AdherenceDimension.values.toSet(),
          );
          expect(adherenceRepo.records.first.adherenceScore, lessThan(1.0));
        });

        test('a half-adhered day does not complete milestones for its topics',
            () async {
          final now = DateTime.now();
          PlannedTopic topic(String id) => PlannedTopic(
                topicId: id,
                topicTitle: id,
                priority: 1.0,
                reason: 'reason',
                readinessScore: 0.5,
                reviewUrgency: 0.1,
                estimatedQuestions: 8,
                estimatedMinutes: 15,
                reasons: const [],
              );
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [topic('topic-1'), topic('topic-2')],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);
          await roadmapRepo.saveRoadmap(RoadmapModel(
            id: 'rm-gate',
            studentId: 'student1',
            goal: 'Gate',
            createdAt: now,
            milestones: [
              MilestoneModel(
                  id: 'ms-1',
                  title: 'T1',
                  deadline: now,
                  topicsCovered: ['topic-1'],
                  order: 1),
              MilestoneModel(
                  id: 'ms-2',
                  title: 'T2',
                  deadline: now,
                  topicsCovered: ['topic-2'],
                  order: 2),
            ],
          ));
          final savesBefore = roadmapRepo.saveCount;

          // 8/15 questions + 15/30 minutes scores ~0.52: past the old 0.5
          // gate, but far from the whole day done.
          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 8,
            actualMinutes: 15,
          );

          expect(roadmapRepo.saveCount, savesBefore);
          final half = (await roadmapRepo.loadRoadmap('rm-gate')).data!;
          expect(half.milestones.every((m) => !m.isCompleted), isTrue);

          // Topic attempts are the evidence that marks a topic studied:
          // inject today's attempts for both planned topics, then finish
          // the day. Only now do the planned topics count as studied.
          masteryRepo.injectedMasteryStates = [
            MasteryState.initial(studentId: 'student1', topicId: 'topic-1')
                .copyWith(totalAttempts: 1, lastAttempt: now),
            MasteryState.initial(studentId: 'student1', topicId: 'topic-2')
                .copyWith(totalAttempts: 1, lastAttempt: now),
          ];
          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 7,
            actualMinutes: 15,
          );

          final full = (await roadmapRepo.loadRoadmap('rm-gate')).data!;
          expect(full.milestones.every((m) => m.isCompleted), isTrue);
        });

        test('persists the plan\'s own planId (not studentId) when planId is omitted', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            planId: 'plan-regenerated-42',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
          );
          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          // The record must reference the plan it belongs to. When a plan is
          // regenerated over an existing one, plan.planId differs from
          // studentId, so falling back to studentId mislinks the history.
          expect(adherenceRepo.records.first.planId, 'plan-regenerated-42');
          expect(adherenceRepo.records.first.planId, isNot('student1'));
        });

        test('uses the explicit planId parameter when provided', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            planId: 'plan-own-id',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
            planId: 'plan-explicit-77',
          );
          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(adherenceRepo.records.first.planId, 'plan-explicit-77');
        });

        test('propagates adherence create failure instead of masking success',
            () async {
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          addTearDown(() => debugPrint = original);

          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          adherenceRepo.failOnCreate = true;
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
          );

          expect(result.isFailure, isTrue);
          expect(result.error, 'adherence write failed');
          expect(adherenceRepo.records, isEmpty);
          expect(
            logs.any((l) =>
                l.contains('[W]') &&
                l.contains('Failed to persist daily adherence')),
            isTrue,
          );
        });

        test('logs a mastery read failure during milestone linking', () async {
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          addTearDown(() => debugPrint = original);

          final now = DateTime.now();
          await planRepo.savePlan(
              _singleDayPlan(_dayWithTopics(now, ['topic1'])));
          masteryRepo.failOnGetAll = true;

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
          );

          // The failure is logged, not fatal: the adherence record is
          // still written and no milestone is completed from guesswork.
          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(roadmapRepo.saveCount, 0);
          expect(
            logs.any((l) =>
                l.contains('[W]') &&
                l.contains('Failed to read mastery states for roadmap linking')),
            isTrue,
          );
        });

        test('logs a failed roadmap save during milestone linking', () async {
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          addTearDown(() => debugPrint = original);

          final now = DateTime.now();
          await planRepo.savePlan(
              _singleDayPlan(_dayWithTopics(now, ['topic1'])));
          masteryRepo.injectedMasteryStates = [
            MasteryState.initial(studentId: 'student1', topicId: 'topic1')
                .copyWith(totalAttempts: 2, lastAttempt: now),
          ];
          await roadmapRepo.saveRoadmap(RoadmapModel(
            id: 'rm-1',
            studentId: 'student1',
            goal: 'Goal',
            createdAt: now,
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: now,
                topicsCovered: ['topic1'],
                order: 1,
              ),
            ],
          ));
          roadmapRepo.failOnSave = true;

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
          );

          // The save Result is checked and logged; the adherence write
          // does not silently claim the milestone was persisted.
          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(
            logs.any((l) =>
                l.contains('[W]') &&
                l.contains('Failed to update roadmap milestones')),
            isTrue,
          );
        });

        test('returns failure and writes nothing when getByStudent fails', () async {
          // Issue #2293: a failed read must not be treated as "no records
          // today" — the day row cannot be computed safely, and no
          // redistribution may run on partial/unknown actuals.
          final now = DateTime.now();
          final yesterday = now.subtract(const Duration(days: 1));
          await planRepo.savePlan(_testPlan(yesterday, dayCount: 4));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-yesterday',
            studentId: 'student1',
            date: yesterday,
            plannedQuestions: 15,
            actualQuestions: 0,
            plannedMinutes: 60,
            actualMinutes: 0,
            adherenceScore: 0.0,
          ));

          adherenceRepo.failOnGetByStudent = true;
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 0,
            actualMinutes: 0,
          );

          expect(result.isFailure, isTrue);
          expect(result.error, 'adherence read failed');
          // Only the seeded yesterday row remains: nothing was written.
          expect(adherenceRepo.records, hasLength(1));
          expect(adherenceRepo.records.single.id, 'adh-yesterday');
          // No redistribution ran on unknown actuals.
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, 60);
          expect(planRepo.storedPlan!.dailyPlans[3].targetMinutes, 60);
          expect(
            planRepo.storedPlan!.metadata?['lastRedistributionDate'],
            isNull,
          );
        });

        test('returns failure and writes nothing when plan load fails', () async {
          planRepo.failOnLoad = true;
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 60,
          );
          expect(result.isFailure, isTrue);
          expect(result.error, 'plan load failed');
          expect(adherenceRepo.records, isEmpty);
        });

        test('returns failure and logs when plan repository init fails',
            () async {
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          addTearDown(() => debugPrint = original);

          planRepo.failOnInit = true;
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 60,
          );

          expect(result.isFailure, isTrue);
          expect(result.error, 'plan init failed');
          expect(adherenceRepo.records, isEmpty);
          expect(
            logs.any((l) =>
                l.contains('[W]') &&
                l.contains('Failed to init plan repository')),
            isTrue,
          );
        });

        test('records poor adherence without redistributing the in-progress day', () async {
          final now = DateTime.now();
          final futurePlan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 1)),
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 2)),
                dayNumber: 3,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 90,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          // Save the original plan
          await planRepo.savePlan(futurePlan);
          // Verify plan was saved
          expect(planRepo.storedPlan, isNotNull);

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 0,
            actualMinutes: 0,
          );
          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(adherenceRepo.records.first.adherenceScore, lessThan(0.3));
          // Today is still in progress: its low aggregate must not
          // inflate the future days' targets yet.
          expect(planRepo.storedPlan!.dailyPlans[1].targetMinutes, 30);
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, 30);
          expect(
            planRepo.storedPlan!.metadata?['lastRedistributionDate'],
            isNull,
          );
        });

        test('partial day followed by completion leaves future targets unchanged',
            () async {
          // Issue #1867 example: a 60 min / 15 question day, first
          // session 25 minutes with 0 questions scores ~0.167 (< 0.3).
          // Finishing the remaining 35 minutes the same day must
          // leave future targets exactly as planned.
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (final i in const <int>[0, 1, 2])
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i + 1,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 60,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 180,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 0,
            actualMinutes: 25,
          );
          expect(planRepo.storedPlan!.dailyPlans[1].targetMinutes, 60);
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, 60);

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 35,
          );

          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records.first.adherenceScore, closeTo(1.0, 0.001));
          expect(planRepo.storedPlan!.dailyPlans[1].targetMinutes, 60);
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, 60);
          expect(
            planRepo.storedPlan!.metadata?['lastRedistributionDate'],
            isNull,
          );
        });

        test('first session of the next day redistributes the finalized missed day',
            () async {
          // Yesterday finalized with no work done (score 0). Today's
          // first session defers redistribution to now: the 60 missed
          // minutes spread over the two future days (cap 30 each).
          final now = DateTime.now();
          final yesterday = now.subtract(const Duration(days: 1));
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: yesterday,
            dailyPlans: [
              DailyPlan(
                date: yesterday,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 60,
                focus: 'Study',
              ),
              DailyPlan(
                date: now,
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 60,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 1)),
                dayNumber: 3,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 60,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 2)),
                dayNumber: 4,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 60,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 60, totalMinutes: 240,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-yesterday',
            studentId: 'student1',
            date: yesterday,
            plannedQuestions: 15,
            actualQuestions: 0,
            plannedMinutes: 60,
            actualMinutes: 0,
            adherenceScore: 0.0,
          ));

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 60,
          );

          expect(result.isSuccess, isTrue);
          final stored = planRepo.storedPlan!;
          // Finalized and today are untouched; future days absorb
          // 30 each (60 missed, per-day cap = half of 60).
          expect(stored.dailyPlans[0].targetMinutes, 60);
          expect(stored.dailyPlans[1].targetMinutes, 60);
          expect(stored.dailyPlans[2].targetMinutes, 90);
          expect(stored.dailyPlans[3].targetMinutes, 90);
          // Summary follows the redistributed targets (issue #1869).
          expect(stored.summary.totalMinutes, 300);
          expect(stored.summary.totalQuestions, 60);

          // A second session today must not redistribute yesterday again.
          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 0,
            actualMinutes: 10,
          );
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, 90);
          expect(planRepo.storedPlan!.dailyPlans[3].targetMinutes, 90);
        });

        test('upserts one day record across sessions summing to the day target',
            () async {
          PersonalLearningPlan threeDayPlan(DateTime now) => PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (final i in const <int>[0, 1, 2])
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i + 1,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 60,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 180,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );

          final now = DateTime.now();
          await planRepo.savePlan(threeDayPlan(now));

          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 5,
            actualMinutes: 20,
          );
          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 2,
            actualMinutes: 10,
          );
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 8,
            actualMinutes: 30,
          );

          expect(result.isSuccess, isTrue);
          // One record per day, not one per session.
          expect(adherenceRepo.records, hasLength(1));
          final record = adherenceRepo.records.first;
          expect(record.actualQuestions, equals(15));
          expect(record.actualMinutes, equals(60));
          expect(record.plannedQuestions, equals(15));
          expect(record.plannedMinutes, equals(60));
          // Day total matches the day target: full score, not ~0.33.
          expect(record.adherenceScore, closeTo(1.0, 0.001));
        });

        test('does not redistribute while the day aggregate is on track',
            () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (final i in const <int>[0, 1, 2])
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i + 1,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 60,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 180,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 5,
            actualMinutes: 20,
          );
          // Scored alone this session is ~0.15 (< 0.3) and would have
          // redistributed pre-fix; the day aggregate is ~0.48, so no-op.
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 2,
            actualMinutes: 10,
          );

          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(planRepo.storedPlan!.dailyPlans[1].targetMinutes, equals(60));
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, equals(60));
          expect(
            planRepo.storedPlan!.metadata?['lastRedistributionDate'],
            isNull,
          );
        });

        test('merges legacy same-day rows into a single record', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 60,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 60,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-old-1', studentId: 'student1', date: now,
            plannedQuestions: 15, actualQuestions: 5,
            plannedMinutes: 60, actualMinutes: 20,
            adherenceScore: 0.33,
          ));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-old-2', studentId: 'student1', date: now,
            plannedQuestions: 15, actualQuestions: 2,
            plannedMinutes: 60, actualMinutes: 10,
            adherenceScore: 0.15,
          ));

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 8,
            actualMinutes: 30,
          );

          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          final record = adherenceRepo.records.first;
          expect(record.actualQuestions, equals(15));
          expect(record.actualMinutes, equals(60));
          expect(record.adherenceScore, closeTo(1.0, 0.001));
        });

        test('a failed duplicate cleanup never double-counts the next record',
            () async {
          // Issue #1336: writing the merged row before deleting the
          // superseded rows meant a failed delete left the merged totals
          // next to the raw rows, so the next session summed them again
          // (35 + 10 + 5 became 65 instead of the true 50).
          final now = DateTime.now();
          await planRepo.savePlan(_testPlan(now, dayCount: 3));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-old-1', studentId: 'student1',
            date: now.subtract(const Duration(minutes: 1)),
            plannedQuestions: 15, actualQuestions: 5,
            plannedMinutes: 60, actualMinutes: 35,
            adherenceScore: 0.4,
          ));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-old-2', studentId: 'student1', date: now,
            plannedQuestions: 15, actualQuestions: 2,
            plannedMinutes: 60, actualMinutes: 10,
            adherenceScore: 0.2,
          ));

          adherenceRepo.failNextDelete = true;
          final failed = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 1,
            actualMinutes: 5,
          );
          expect(failed.isFailure, isTrue);
          // No merged row was written and no raw row was lost: the day
          // totals are intact for the retry.
          expect(
            adherenceRepo.records.map((r) => r.id).toSet(),
            {'adh-old-1', 'adh-old-2'},
          );

          final retried = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 1,
            actualMinutes: 5,
          );
          expect(retried.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(adherenceRepo.records.single.actualMinutes, 50);
          expect(adherenceRepo.records.single.actualQuestions, 8);
        });

        test('two interleaved calls sum their actuals instead of losing one',
            () async {
          await planRepo.savePlan(_testPlan(DateTime.now(), dayCount: 3));

          final gate = Completer<void>();
          adherenceRepo.createGate = gate.future;

          final first = svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 5,
            actualMinutes: 10,
          );
          await pumpEventQueue();
          final second = svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 5,
            actualMinutes: 10,
          );
          await pumpEventQueue();

          gate.complete();
          await Future.wait([first, second]);

          expect(adherenceRepo.records, hasLength(1));
          final record = adherenceRepo.records.first;
          // Serialized read-modify-write keeps both sessions; without it both
          // calls read the same empty row and the last write wins with 5/10.
          expect(record.actualQuestions, 10);
          expect(record.actualMinutes, 20);
        });

        test('a plan mutation made during adherence recording survives redistribution',
            () async {
          final now = DateTime.now();
          final yesterday = DateTime(now.year, now.month, now.day - 1);
          await planRepo.savePlan(_testPlan(yesterday, dayCount: 4));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-yesterday', studentId: 'student1', date: yesterday,
            plannedQuestions: 15, actualQuestions: 0,
            plannedMinutes: 60, actualMinutes: 0,
            adherenceScore: 0.0,
          ));

          final gate = Completer<void>();
          adherenceRepo.createGate = gate.future;

          final recording = svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 60,
          );
          await pumpEventQueue();

          // Student marks the last day as a rest day while the adherence
          // write is in flight; redistribution must not save the stale
          // snapshot it loaded before that.
          final latest = planRepo.storedPlan!;
          await planRepo.savePlan(latest.copyWith(
            dailyPlans: [
              for (var i = 0; i < latest.dailyPlans.length; i++)
                i == 3
                    ? latest.dailyPlans[i].copyWith(isRestDay: true)
                    : latest.dailyPlans[i],
            ],
          ));

          gate.complete();
          await recording;

          final stored = planRepo.storedPlan!;
          expect(stored.dailyPlans[3].isRestDay, isTrue);
          // Redistribution still reached the remaining future non-rest day.
          expect(stored.dailyPlans[2].targetMinutes, greaterThan(60));
        });

        test('does not record adherence on a rest day', () async {
          // Issue #520: a rest day has no planned work, and 0/0 used to
          // score 1.0, inflating the average and streaks whenever the
          // student studied on a rest day.
          final now = DateTime.now();
          await planRepo.savePlan(_singleDayPlan(DailyPlan(
            date: now,
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 0,
            targetMinutes: 0,
            focus: 'Rest and review',
            isRestDay: true,
          )));

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 10,
            actualMinutes: 30,
          );

          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, isEmpty);
        });

        test('uses the injected clock for the adherence day', () async {
          // The row is dated by the clock's day, not the wall clock: with a
          // fixed clock on yesterday, yesterday's plan day is the one that
          // merges (pre-fix DateTime.now() found no plan day and skipped
          // the record entirely).
          final yesterday = DateTime.now().subtract(const Duration(days: 1));
          final fixed =
              DateTime(yesterday.year, yesterday.month, yesterday.day, 12);
          final clockedService = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            repository: masteryRepo,
            clock: _FixedClock(fixed),
          );
          await planRepo.savePlan(_singleDayPlan(DailyPlan(
            date: fixed,
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 60,
            focus: 'Study',
          )));

          final result = await clockedService.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 10,
            actualMinutes: 40,
          );

          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, hasLength(1));
          expect(adherenceRepo.records.single.date, fixed);
        });

        test('does not record adherence outside the plan', () async {
          // The plan ended days ago: a session now has no planned target
          // to adhere to and must not be recorded as a perfect day.
          final now = DateTime.now();
          await planRepo.savePlan(
            _testPlan(now.subtract(const Duration(days: 5)), dayCount: 3),
          );

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 10,
            actualMinutes: 30,
          );

          expect(result.isSuccess, isTrue);
          expect(adherenceRepo.records, isEmpty);
        });

        test('a half-adherence day with no topic attempts completes no milestone',
            () async {
          // Issue #518: a 0.8 day used to complete every milestone touched
          // by the plan, although no topic was actually studied.
          final now = DateTime.now();
          await planRepo.savePlan(
            _singleDayPlan(_dayWithTopics(now, ['topic-1'])),
          );
          masteryRepo.injectedMasteryStates = [];
          await roadmapRepo.saveRoadmap(RoadmapModel(
            id: 'rm-518',
            studentId: 'student1',
            goal: 'Learn topic-1',
            createdAt: now,
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Topic 1',
                deadline: now.add(const Duration(days: 7)),
                topicsCovered: ['topic-1'],
                order: 1,
              ),
            ],
          ));

          // 15/15 questions but 15/30 minutes → 0.8: a half-done day.
          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 15,
          );

          expect(result.isSuccess, isTrue);
          final saved = await roadmapRepo.loadRoadmap('rm-518');
          expect(saved.data!.milestones.single.isCompleted, isFalse);
        });

        test('a full day completes only the milestones of topics attempted today',
            () async {
          final now = DateTime.now();
          await planRepo.savePlan(
            _singleDayPlan(_dayWithTopics(now, ['topic-1', 'topic-2'])),
          );
          masteryRepo.injectedMasteryStates = [
            MasteryState.initial(studentId: 'student1', topicId: 'topic-1')
                .copyWith(totalAttempts: 3, lastAttempt: now),
            MasteryState.initial(studentId: 'student1', topicId: 'topic-2')
                .copyWith(
                  totalAttempts: 3,
                  lastAttempt: now.subtract(const Duration(days: 1)),
                ),
          ];
          await roadmapRepo.saveRoadmap(RoadmapModel(
            id: 'rm-518b',
            studentId: 'student1',
            goal: 'Learn topics',
            createdAt: now,
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Topic 1',
                deadline: now,
                topicsCovered: ['topic-1'],
                order: 1,
              ),
              MilestoneModel(
                id: 'ms-2',
                title: 'Topic 2',
                deadline: now,
                topicsCovered: ['topic-2'],
                order: 2,
              ),
            ],
          ));

          final result = await svc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 15,
            actualMinutes: 30,
          );

          expect(result.isSuccess, isTrue);
          final saved = (await roadmapRepo.loadRoadmap('rm-518b')).data!;
          expect(saved.milestones[0].isCompleted, isTrue);
          expect(saved.milestones[1].isCompleted, isFalse,
              reason: 'topic-2 was not attempted today');
        });

        test('returns failure when error occurs', () async {
          planRepo.failOnLoad = true;
          final throwingSvc = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
          );
          final result = await throwingSvc.recordDailyAdherence(
            studentId: 'student1',
            actualQuestions: 10,
            actualMinutes: 30,
          );
          expect(result.isFailure, isTrue);
        });
      });

      group('linkDailyPlanToRoadmap', () {
        test('returns success when no roadmaps exist', () async {
          final result = await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);
          expect(result.isSuccess, isTrue);
        });

        test('tracks partial progress without completing a milestone', () async {
          final roadmap = RoadmapModel(
            id: 'rm-progress',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1', 'topic-2', 'topic-3'],
                order: 1,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);

          final stored = (await roadmapRepo.loadRoadmap('rm-progress')).data!;
          // One of three covered topics is 1/3 progress, never a
          // completed milestone (the old hasAny check completed it).
          expect(stored.milestones.single.isCompleted, isFalse);
          expect(stored.milestones.single.progress, closeTo(1 / 3, 0.001));
          expect(stored.completionPercentage, 0.0);
        });

        test('completes a milestone only when all covered topics are done',
            () async {
          final roadmap = RoadmapModel(
            id: 'rm-all',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1', 'topic-2', 'topic-3'],
                order: 1,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);

          await svc.linkDailyPlanToRoadmap(
              'student1', ['topic-1', 'topic-2', 'topic-3']);

          final stored = (await roadmapRepo.loadRoadmap('rm-all')).data!;
          expect(stored.milestones.single.isCompleted, isTrue);
          expect(stored.milestones.single.progress, 1.0);
          expect(stored.completionPercentage, 100.0);
        });

        test(
            'accumulates milestone progress across separate days/calls '
            'and completes only at the end', () async {
          // Regression for the gate finding: the evidence of a previous day
          // must survive the next call, or a 3-topic milestone can never
          // pass 1/3 when the student studies one topic per day.
          final roadmap = RoadmapModel(
            id: 'rm-multiday',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1', 'topic-2', 'topic-3'],
                order: 1,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);
          var stored = (await roadmapRepo.loadRoadmap('rm-multiday')).data!;
          expect(stored.milestones.single.progress, closeTo(1 / 3, 0.001));
          expect(stored.milestones.single.isCompleted, isFalse);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-2']);
          stored = (await roadmapRepo.loadRoadmap('rm-multiday')).data!;
          expect(stored.milestones.single.progress, closeTo(2 / 3, 0.001));
          expect(stored.milestones.single.isCompleted, isFalse,
              reason: 'a partial multi-day sequence must stay incomplete');

          await svc.linkDailyPlanToRoadmap('student1', ['topic-3']);
          stored = (await roadmapRepo.loadRoadmap('rm-multiday')).data!;
          expect(stored.milestones.single.progress, 1.0);
          expect(stored.milestones.single.isCompleted, isTrue);
          expect(stored.completionPercentage, 100.0);
        });

        test('accumulates a split 2+1 milestone across calls', () async {
          final roadmap = RoadmapModel(
            id: 'rm-split',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1', 'topic-2', 'topic-3'],
                order: 1,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-1', 'topic-2']);
          var stored = (await roadmapRepo.loadRoadmap('rm-split')).data!;
          expect(stored.milestones.single.progress, closeTo(2 / 3, 0.001));
          expect(stored.milestones.single.isCompleted, isFalse);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-3']);
          stored = (await roadmapRepo.loadRoadmap('rm-split')).data!;
          expect(stored.milestones.single.progress, 1.0);
          expect(stored.milestones.single.isCompleted, isTrue);
        });

        test('keeps legacy progress without regressing it', () async {
          // Records written before completedTopicIds existed only carry a
          // scalar progress; it must not drop when new evidence arrives.
          final roadmap = RoadmapModel(
            id: 'rm-legacy',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1', 'topic-2', 'topic-3'],
                order: 1,
                progress: 0.5,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);
          var stored = (await roadmapRepo.loadRoadmap('rm-legacy')).data!;
          expect(stored.milestones.single.progress, 0.5,
              reason: 'legacy displayed progress must not regress');
          expect(stored.milestones.single.completedTopicIds, ['topic-1']);
          expect(stored.milestones.single.isCompleted, isFalse);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-2', 'topic-3']);
          stored = (await roadmapRepo.loadRoadmap('rm-legacy')).data!;
          expect(stored.milestones.single.progress, 1.0);
          expect(stored.milestones.single.isCompleted, isTrue);
        });

        test('returns failure when the roadmap save fails', () async {
          final roadmap = RoadmapModel(
            id: 'rm-save-fail',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1'],
                order: 1,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);
          roadmapRepo.failOnSave = true;

          final result =
              await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);

          expect(result.isFailure, isTrue);
          expect(result.error, 'roadmap save failed');
        });

        test('marks milestone completed when topic matches', () async {
          final roadmap = RoadmapModel(
            id: 'rm-1',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1'],
                order: 1,
              ),
              MilestoneModel(
                id: 'ms-2',
                title: 'Week 2',
                deadline: DateTime.now().add(const Duration(days: 7)),
                topicsCovered: ['topic-2'],
                order: 2,
              ),
            ],
          );
          await roadmapRepo.saveRoadmap(roadmap);

          await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);

          expect(roadmapRepo.saveCount, greaterThanOrEqualTo(1));
        });

        test('skips already completed roadmaps', () async {
          // The milestone is still open so, without the completed-status
          // guard, linking the topic would complete it and save the roadmap.
          final roadmap = RoadmapModel(
            id: 'rm-completed',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: DateTime.now(),
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: DateTime.now(),
                topicsCovered: ['topic-1'],
                isCompleted: false,
                order: 1,
              ),
            ],
            status: 'completed',
          );
          await roadmapRepo.saveRoadmap(roadmap);
          final savesBefore = roadmapRepo.saveCount;

          final result =
              await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);

          expect(result.isSuccess, isTrue);
          expect(
            roadmapRepo.saveCount,
            savesBefore,
            reason: 'a completed roadmap must not be modified',
          );
        });

        test('propagates a failed roadmap save instead of discarding it',
            () async {
          // Issue #518: the save Result was discarded, so a milestone
          // completion that was never persisted still looked successful.
          final now = DateTime.now();
          await roadmapRepo.saveRoadmap(RoadmapModel(
            id: 'rm-save-fail',
            studentId: 'student1',
            goal: 'Learn Physics',
            createdAt: now,
            milestones: [
              MilestoneModel(
                id: 'ms-1',
                title: 'Week 1',
                deadline: now,
                topicsCovered: ['topic-1'],
                order: 1,
              ),
            ],
          ));
          roadmapRepo.failOnSave = true;

          final result =
              await svc.linkDailyPlanToRoadmap('student1', ['topic-1']);

          expect(result.isFailure, isTrue);
          expect(result.error, 'roadmap save failed');
        });
      });

      group('plan generation save failures', () {
        test('generatePlan returns failure when the generated plan save fails',
            () async {
          // Issue #517: the save Result was discarded, so a plan that was
          // never persisted was reported as successfully generated.
          planRepo.failOnSave = true;

          final result = await svc.generatePlan('student1');

          expect(result.isFailure, isTrue);
          expect(result.error, 'plan save failed');
          expect(planRepo.storedPlan, isNull);
        });

        test(
            'generatePlan returns failure when the empty-mastery plan save '
            'fails', () async {
          // Issue #517/#546: the empty-mastery fallback had the same
          // discard-and-report-success shape.
          masteryRepo.injectedMasteryStates = [];
          planRepo.failOnSave = true;

          final result =
              await svc.generatePlan('student1', courseName: 'IB Physics');

          expect(result.isFailure, isTrue);
          expect(result.error, 'plan save failed');
          expect(planRepo.storedPlan, isNull);
        });
      });

      group('redistributeMissedWorkload', () {
        test('completes without error when plan exists', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(
                date: now.add(const Duration(days: 1)),
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 2)),
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 30, totalMinutes: 60,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1',
            30,
            plan,
            strategy: 'days:2',
          );
          expect(result.isSuccess, isTrue);
        });

        test('uses "all" strategy', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(
                date: now.add(const Duration(days: 1)),
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 2)),
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 30, totalMinutes: 60,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 60, plan,
            strategy: 'all',
          );
          expect(result.isSuccess, isTrue);
        });

        test('caps each day by half of its own target and spills the excess to spare capacity',
            () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now.add(const Duration(days: 1)),
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 5,
                targetMinutes: 30, // per-day cap: ceil(30 * 0.5) = 15
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 2)),
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 20,
                targetMinutes: 120, // per-day cap: ceil(120 * 0.5) = 60
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 3)),
                dayNumber: 3,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 20,
                targetMinutes: 120,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 270,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );

          // 90 missed minutes over 2 days, window capacity 15 + 60
          // = 75, so 75 is redistributed (issue #1868: the added
          // total is min(missed, remaining capacity)). The even
          // split (37/38) caps day 1 at 15; the excess spills to
          // day 2's spare capacity up to its own 60-minute cap.
          final result = await svc.redistributeMissedWorkload(
            'student1', 90, plan,
            strategy: 'days:2',
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          expect(saved.dailyPlans[0].targetMinutes, 45); // 30 + 15
          expect(saved.dailyPlans[1].targetMinutes, 180); // 120 + 60
          // Day 3 is outside the 2-day redistribution window.
          expect(saved.dailyPlans[2].targetMinutes, 120);
        });

        test('redistributes over exactly the requested calendar days across a spring-forward',
            () async {
          // Regression: the day-window filter compared two
          // local calendar midnights with elapsed-time
          // arithmetic. When the span contains a
          // spring-forward (a 23h day), the elapsed
          // difference is one hour short of whole days, so
          // a day at calendar distance redistributeDays + 1
          // measured as redistributeDays and wrongly
          // received extra minutes — one day of
          // over-redistribution.
          if (!_zoneObserves2026UsSpringForward()) return;

          final today = DateTime(2026, 3, 7);
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: today,
            dailyPlans: [
              for (var i = 1; i <= 5; i++)
                DailyPlan(
                  date: DateTime(2026, 3, 7 + i), // 03-08 .. 03-12
                  dayNumber: i,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 30,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 75, totalMinutes: 150,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
            planDurationDays: 5,
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 90, plan,
            strategy: 'days:3',
            now: today,
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          // 90 missed over the first three remaining days, each
          // capped at ceil(30 * 0.5) = 15 (capacity 45): +15 on
          // each of the three in-window days.
          expect(saved.dailyPlans[0].targetMinutes, 45); // 2026-03-08
          expect(saved.dailyPlans[1].targetMinutes, 45); // 2026-03-09
          expect(saved.dailyPlans[2].targetMinutes, 45); // 2026-03-10
          // Calendar +4d and +5d are outside the 3-day
          // window; pre-fix, 2026-03-11 measured as 3
          // elapsed days and wrongly absorbed +15 minutes.
          expect(saved.dailyPlans[3].targetMinutes, 30); // 2026-03-11
          expect(saved.dailyPlans[4].targetMinutes, 30); // 2026-03-12
        });

        test('returns success when no future non-rest days remain and student was away', () async {
          // Regression: daysSinceLastActivity.clamp(1, remainingDays)
          // threw ArgumentError when every remaining day was a rest day.
          final awayService = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
            studentIdService: await _studentIdServiceAwayFor(days: 3),
          );
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
                isRestDay: true),
              DailyPlan(date: now.add(const Duration(days: 2)), dayNumber: 2,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
                isRestDay: true),
            ],
            summary: PlanSummary(totalQuestions: 30, totalMinutes: 60, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 3,
          );
          await planRepo.savePlan(plan);

          final result = await awayService.redistributeMissedWorkload(
            'student1', 30, plan, strategy: 'days:2',
          );
          expect(result.isSuccess, isTrue);
        });

        test('returns success when plan ends today and student was away', () async {
          // Regression: the same clamp(1, 0) throw when the plan has
          // no future days left at all.
          final awayService = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
            studentIdService: await _studentIdServiceAwayFor(days: 3),
          );
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: now, dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
            ],
            summary: PlanSummary(totalQuestions: 15, totalMinutes: 30, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 1,
          );
          await planRepo.savePlan(plan);

          final result = await awayService.redistributeMissedWorkload('student1', 30, plan);
          expect(result.isSuccess, isTrue);
        });

        test('returns success when plan has no daily plans', () async {
          // Regression: the strategy clamp (parsed ?? 3).clamp(1, 0)
          // threw ArgumentError for an empty dailyPlans list.
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [],
            summary: PlanSummary(totalQuestions: 0, totalMinutes: 0, newTopics: 0, reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: []),
            recommendations: [],
            planDurationDays: 3,
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload('student1', 30, plan);
          expect(result.isSuccess, isTrue);
        });

        test('still redistributes to remaining days when student was away longer', () async {
          final awayService = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
            studentIdService: await _studentIdServiceAwayFor(days: 5),
          );
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
            ],
            summary: PlanSummary(totalQuestions: 15, totalMinutes: 30, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 1,
          );
          await planRepo.savePlan(plan);

          final result = await awayService.redistributeMissedWorkload(
            'student1', 30, plan, strategy: 'days:3',
          );
          expect(result.isSuccess, isTrue);
          final stored = planRepo.storedPlan!;
          // The window is capped to the single remaining day, whose
          // capacity is maxExtraPerDay (30 * 0.5 = 15): it gains
          // 15 of the 30 missed minutes.
          expect(stored.dailyPlans.first.targetMinutes, equals(45));
        });

        test('distributes exactly the missed minutes: floor plus remainder to first days',
            () async {
          // Issue #1868: 10 missed over 3 days -> 4+3+3 = 10, not
          // ceil(10/3)=4 per day = 12.
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (var i = 1; i <= 3; i++)
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 60,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 180,
              newTopics: 2, reviewTopics: 1,
              estimatedCoverage: 0.5, focusAreas: ['focus-a'],
              workloadDistribution: {'mon': 60},
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 10, plan,
            strategy: 'days:3',
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          expect(saved.dailyPlans.map((d) => d.targetMinutes), [64, 63, 63]);
          // Summary invariant after redistribution (issue #1869),
          // with the non-total fields preserved.
          expect(
            saved.summary.totalMinutes,
            saved.dailyPlans.fold<int>(0, (s, d) => s + d.targetMinutes),
          );
          expect(
            saved.summary.totalQuestions,
            saved.dailyPlans.fold<int>(0, (s, d) => s + d.targetQuestions),
          );
          expect(saved.summary.totalMinutes, 190);
          expect(saved.summary.newTopics, 2);
          expect(saved.summary.reviewTopics, 1);
          expect(saved.summary.estimatedCoverage, 0.5);
          expect(saved.summary.focusAreas, ['focus-a']);
          expect(saved.summary.workloadDistribution, {'mon': 60});
        });

        test('places only the window capacity and logs the unplaced remainder',
            () async {
          // Issue #516: 120 missed minutes over three 30-minute days.
          // Each day's cap is ceil(30 * 0.5) = 15, so the window
          // capacity is 45: every day takes 15 and the other 75
          // minutes stay unplaced, with a trace so a later retry can
          // be reasoned about.
          final logs = <String>[];
          final original = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          addTearDown(() => debugPrint = original);

          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (var i = 1; i <= 3; i++)
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 30,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 90,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 120, plan,
            strategy: 'days:3',
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          // 45 placed = min(120 missed, 45 capacity), 15 per day.
          expect(saved.dailyPlans.map((d) => d.targetMinutes), [45, 45, 45]);
          expect(
            saved.summary.totalMinutes,
            saved.dailyPlans.fold<int>(0, (s, d) => s + d.targetMinutes),
          );
          expect(saved.summary.totalMinutes, 135);
          expect(
            logs.where((l) => l.contains(
                'placed 45 of 120 missed minutes; 75 remain unplaced')),
            isNotEmpty,
          );
        });

        test('spreads the missed minutes exactly instead of ceil per day',
            () async {
          // Issue #516: 5 missed minutes over three 30-minute days must be
          // 2+2+1 = 5, not ceil(5/3)=2 for every day (6, one minute
          // invented out of nowhere).
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (var i = 1; i <= 3; i++)
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 30,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 45, totalMinutes: 90,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 5, plan,
            strategy: 'days:3',
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          expect(saved.dailyPlans.map((d) => d.targetMinutes), [32, 32, 31]);
          expect(
            saved.summary.totalMinutes,
            saved.dailyPlans.fold<int>(0, (s, d) => s + d.targetMinutes),
          );
        });

        test('respects each day cap and spills the rest to spare capacity',
            () async {
          // Issue #516: the first day absorbs at most ceil(30*0.5)=15 extra
          // minutes, so the 100 missed minutes fill it to its cap and spill
          // onto the second day (cap ceil(300*0.5)=150).
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now.add(const Duration(days: 1)),
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
              DailyPlan(
                date: now.add(const Duration(days: 2)),
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 150,
                targetMinutes: 300,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 165, totalMinutes: 330,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 100, plan,
            strategy: 'days:2',
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          expect(saved.dailyPlans.map((d) => d.targetMinutes), [45, 385]);
        });

        test("'all' spreads over remaining days only, not past plan days", () async {
          // Issue #1868: on a plan with past/today days, 'all' must
          // divide over the remaining days only.
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 2)),
            dailyPlans: [
              DailyPlan(date: now.subtract(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
              DailyPlan(date: now, dayNumber: 2,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
              for (var i = 1; i <= 4; i++)
                DailyPlan(date: now.add(Duration(days: i)), dayNumber: 2 + i,
                  priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                  targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
            ],
            summary: PlanSummary(totalQuestions: 90, totalMinutes: 180, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 6,
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 60, plan,
            strategy: 'all',
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          // 60 over the 4 remaining days = 15/day (each day's cap);
          // dividing by all 6 plan days would add only 10/day.
          expect(saved.dailyPlans[0].targetMinutes, 30);
          expect(saved.dailyPlans[1].targetMinutes, 30);
          expect(saved.dailyPlans.sublist(2).map((d) => d.targetMinutes),
              [45, 45, 45, 45]);
          expect(saved.summary.totalMinutes, 240);
        });

        test('being away one day does not aim all missed minutes at a single day',
            () async {
          // Issue #1868: daysSinceLastActivity == 1 previously
          // overrode the requested 3-day window entirely.
          final awayService = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
            studentIdService: await _studentIdServiceAwayFor(days: 1),
          );
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              for (var i = 1; i <= 3; i++)
                DailyPlan(
                  date: now.add(Duration(days: i)),
                  dayNumber: i,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 60,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(totalQuestions: 45, totalMinutes: 180, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
          );
          await planRepo.savePlan(plan);

          final result = await awayService.redistributeMissedWorkload(
            'student1', 30, plan,
            strategy: 'days:3',
          );

          expect(result.isSuccess, isTrue);
          expect(planRepo.storedPlan!.dailyPlans.map((d) => d.targetMinutes),
              [70, 70, 70]);
        });

        test('adds only the remaining capacity when missed minutes exceed it',
            () async {
          // Issue #1868 example: 1 future day, 90 missed, per-day
          // cap 15 -> exactly the 15-minute capacity is added.
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
            ],
            summary: PlanSummary(totalQuestions: 15, totalMinutes: 30, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 1,
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 90, plan,
            strategy: 'days:3',
          );

          expect(result.isSuccess, isTrue);
          expect(planRepo.storedPlan!.dailyPlans.single.targetMinutes, 45);
          expect(planRepo.storedPlan!.summary.totalMinutes, 45);
        });

        test('redistributeMissedWorkload returns failure when save fails', () async {
          // Issue #2292: the save Result must be propagated, not discarded.
          final now = DateTime.now();
          final plan = _testPlan(now, dayCount: 3);
          await planRepo.savePlan(plan);
          planRepo.failOnSave = true;

          final result = await svc.redistributeMissedWorkload(
            'student1', 30, plan,
            strategy: 'days:2',
          );

          expect(result.isFailure, isTrue);
          expect(result.error, 'plan save failed');
          // The failed save left the stored plan untouched.
          expect(planRepo.storedPlan!.dailyPlans[1].targetMinutes, 60);
          expect(planRepo.storedPlan!.dailyPlans[2].targetMinutes, 60);
        });

        test('redistributeMissedWorkloadForStudent returns failure when plan load fails', () async {
          // Issue #2292: a failed load is not a missing plan.
          planRepo.failOnLoad = true;
          final result = await svc.redistributeMissedWorkloadForStudent(
            'student1', 30,
          );
          expect(result.isFailure, isTrue);
          expect(result.error, 'plan load failed');
        });

        test('redistributeMissedWorkloadForStudent returns success(null) when no plan exists', () async {
          final result = await svc.redistributeMissedWorkloadForStudent(
            'student1', 30,
          );
          expect(result.isSuccess, isTrue);
          expect(result.isFailure, isFalse);
        });

        test('redistributeMissedWorkloadForStudent returns failure when save fails', () async {
          final now = DateTime.now();
          await planRepo.savePlan(_testPlan(now, dayCount: 3));
          planRepo.failOnSave = true;

          final result = await svc.redistributeMissedWorkloadForStudent(
            'student1', 30,
            strategy: 'days:2',
          );

          expect(result.isFailure, isTrue);
          expect(result.error, 'plan save failed');
          expect(planRepo.storedPlan!.dailyPlans[1].targetMinutes, 60);
        });
      });

      group('extendPlan', () {
        /// Service with a pinned clock so "today" is deterministic.
        PersonalLearningPlanService clockedSvc(DateTime now) =>
            PersonalLearningPlanService(
              planRepository: planRepo,
              adherenceRepository: adherenceRepo,
              roadmapRepository: roadmapRepo,
              config: PlanGenerationConfig(planDurationDays: 3),
              clock: _FixedClock(now),
            );

        test('extends plan by given days', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
            planDurationDays: 3,
          );
          await planRepo.savePlan(plan);

          final result = await svc.extendPlan('student1', 2);
          expect(result.isSuccess, isTrue);
          expect(planRepo.storedPlan!.dailyPlans, hasLength(3));
          expect(planRepo.storedPlan!.planDurationDays, equals(5));
        });

        test('recomputes summary totals from the extended daily plans', () async {
          // Issue #1869: extending must not leave PlanSummary at the
          // pre-extension totals (a 7-day plan at 30 min/day extended
          // by 7 days kept totalMinutes at 210 instead of 420).
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 3, reviewTopics: 2,
              estimatedCoverage: 0.4, focusAreas: ['focus-a'],
              workloadDistribution: {'mon': 30},
            ),
            recommendations: [],
            planDurationDays: 1,
            targetMinutesPerDay: 30,
            targetQuestionsPerDay: 15,
          );
          await planRepo.savePlan(plan);

          final result = await svc.extendPlan('student1', 2);

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          expect(saved.dailyPlans, hasLength(3));
          expect(saved.summary.totalMinutes, 90);
          expect(saved.summary.totalQuestions, 45);
          expect(
            saved.summary.totalMinutes,
            saved.dailyPlans.fold<int>(0, (s, d) => s + d.targetMinutes),
          );
          expect(
            saved.summary.totalQuestions,
            saved.dailyPlans.fold<int>(0, (s, d) => s + d.targetQuestions),
          );
          // Non-total summary fields are preserved.
          expect(saved.summary.newTopics, 3);
          expect(saved.summary.reviewTopics, 2);
          expect(saved.summary.estimatedCoverage, 0.4);
          expect(saved.summary.focusAreas, ['focus-a']);
          expect(saved.summary.workloadDistribution, {'mon': 30});
        });

        test('extends with consecutive calendar dates across spring-forward', () async {
          // Regression: `extendPlan` advanced the extension
          // base with elapsed-time `add(Duration(days: i))`.
          // From a 23:30 anchor on the eve of the 2026-03-08
          // spring-forward, the first extension day landed on
          // 2026-03-09 00:30 EDT, skipping the 2026-03-08
          // transition day.
          if (!_zoneObserves2026UsSpringForward()) return;

          final anchor = DateTime(2026, 3, 7, 23, 30);
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: anchor,
            dailyPlans: [
              DailyPlan(
                date: anchor,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 30,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 30,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
            planDurationDays: 1,
          );
          await planRepo.savePlan(plan);

          final result = await clockedSvc(anchor).extendPlan('student1', 2);

          expect(result.isSuccess, isTrue);
          final extended = planRepo.storedPlan!.dailyPlans;
          expect(extended, hasLength(3));
          expect(extended[1].date.isSameDay(DateTime(2026, 3, 8)), isTrue);
          expect(extended[2].date.isSameDay(DateTime(2026, 3, 9)), isTrue);
        });

        test('anchors extension at today when the plan already ended', () async {
          // #1473: the catch-up sheet passes only the missed day count, so
          // extending an ended plan used to append days that all lay in the
          // past and recovered no study time.
          final today = DateTime(2026, 12, 10, 9);
          await planRepo.savePlan(_testPlan(DateTime(2026, 12, 1), dayCount: 3));

          final result = await clockedSvc(today).extendPlan('student1', 2);

          expect(result.isSuccess, isTrue);
          final extended = planRepo.storedPlan!.dailyPlans;
          expect(extended, hasLength(5));
          final added = extended.skip(3).toList();
          expect(added[0].date.isSameDay(DateTime(2026, 12, 11)), isTrue);
          expect(added[1].date.isSameDay(DateTime(2026, 12, 12)), isTrue);
          for (final day in added) {
            expect(
              day.date.isBefore(DateTime(2026, 12, 10)),
              isFalse,
              reason: 'extension day ${day.date} must not lie before today',
            );
          }
        });

        test('still appends after the last day when the plan is live', () async {
          final today = DateTime(2026, 12, 10, 9);
          await planRepo.savePlan(_testPlan(DateTime(2026, 12, 15), dayCount: 2));

          final result = await clockedSvc(today).extendPlan('student1', 2);

          expect(result.isSuccess, isTrue);
          final extended = planRepo.storedPlan!.dailyPlans;
          expect(extended, hasLength(4));
          expect(extended[2].date.isSameDay(DateTime(2026, 12, 17)), isTrue);
          expect(extended[3].date.isSameDay(DateTime(2026, 12, 18)), isTrue);
        });

        test('carries unresolved topics from past days into the new days',
            () async {
          // New days used to be appended with priorityTopics: [], so even a
          // future extension contained nothing to study.
          final today = DateTime(2026, 12, 10, 9);
          final past = DateTime(2026, 12, 1);
          PlannedTopic topic(String id) => PlannedTopic(
                topicId: id,
                topicTitle: 'Topic $id',
                priority: 0.9,
                reason: 'weak',
                readinessScore: 0.3,
                reviewUrgency: 0.5,
                estimatedQuestions: 5,
                estimatedMinutes: 20,
                reasons: const [],
              );
          await planRepo.savePlan(PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: past,
            dailyPlans: [
              DailyPlan(
                date: past,
                dayNumber: 1,
                priorityTopics: [topic('t1'), topic('t2')],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 15,
                targetMinutes: 60,
                focus: 'Study',
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 15, totalMinutes: 60,
              newTopics: 2, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
            planDurationDays: 1,
          ));

          final result = await clockedSvc(today).extendPlan('student1', 2);

          expect(result.isSuccess, isTrue);
          final added = planRepo.storedPlan!.dailyPlans.skip(1).toList();
          expect(added, hasLength(2));
          expect(
            added[0].priorityTopics.map((t) => t.topicId).toList(),
            ['t1'],
          );
          expect(
            added[1].priorityTopics.map((t) => t.topicId).toList(),
            ['t2'],
          );
        });

        test('rejects non-positive extraDays', () async {
          await planRepo.savePlan(_testPlan(DateTime(2026, 12, 1), dayCount: 1));

          final result =
              await clockedSvc(DateTime(2026, 12, 10)).extendPlan('student1', 0);

          expect(result.isFailure, isTrue);
          expect(result.error, contains('at least 1'));
          expect(planRepo.storedPlan!.dailyPlans, hasLength(1));
        });

        test('returns success when no plan exists', () async {
          final result = await svc.extendPlan('student1', 2);
          expect(result.isSuccess, isTrue);
          expect(result.isFailure, isFalse);
        });

        test('returns failure when plan load fails (not success(null))', () async {
          // Issue #2292: a failed load must not be masked as a missing plan.
          planRepo.failOnLoad = true;
          final result = await svc.extendPlan('student1', 2);
          expect(result.isFailure, isTrue);
          expect(result.error, 'plan load failed');
          expect(planRepo.storedPlan, isNull);
        });

        test('returns failure when save fails', () async {
          // Issue #2292: the save Result must be propagated, not discarded.
          final now = DateTime.now();
          await planRepo.savePlan(_testPlan(now, dayCount: 1));
          planRepo.failOnSave = true;

          final result = await svc.extendPlan('student1', 2);

          expect(result.isFailure, isTrue);
          expect(result.error, 'plan save failed');
          // Stored plan is unchanged by the failed save.
          expect(planRepo.storedPlan!.dailyPlans, hasLength(1));
        });

        test('returns failure when plan has no daily plans', () async {
          // Regression: plan.dailyPlans.last threw 'Bad state: No element'
          // when the plan had an empty dailyPlans list.
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [],
            summary: PlanSummary(totalQuestions: 0, totalMinutes: 0, newTopics: 0, reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: []),
            recommendations: [],
            planDurationDays: 3,
          );
          await planRepo.savePlan(plan);

          final result = await svc.extendPlan('student1', 2);
          expect(result.isFailure, isTrue);
          // The explicit guard must report the missing daily plans rather
          // than surfacing a 'Bad state: No element' from .last.
          expect(result.error, contains('no daily plans'));
        });

        test('rejects non-positive extraDays without writing the plan (#1346)',
            () async {
          final now = DateTime.now();
          await planRepo.savePlan(_testPlan(now, dayCount: 2));
          final before = planRepo.storedPlan!;
          final savesBefore = planRepo.saveCallCount;

          for (final extraDays in [0, -3]) {
            final result = await svc.extendPlan('student1', extraDays);
            expect(result.isFailure, isTrue,
                reason: 'extraDays=$extraDays must be rejected');
            expect(result.error, contains('at least 1'));
          }

          // Nothing was re-saved and the stored plan is untouched: no
          // phantom duration adjustment for days that were never added.
          expect(planRepo.saveCallCount, savesBefore);
          expect(planRepo.storedPlan!.dailyPlans, hasLength(before.dailyPlans.length));
          expect(planRepo.storedPlan!.planDurationDays, before.planDurationDays);
        });

        test('returns failure when error occurs', () async {
          planRepo.failOnLoad = true;
          final throwingSvc = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: adherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
          );
          final result = await throwingSvc.extendPlan('student1', 2);
          expect(result.isFailure, isTrue);
        });
      });

      group('getCurrentAdherence', () {
        test('returns success with 0.0 when no records exist', () async {
          final result = await svc.getCurrentAdherence('student1');
          expect(result.isSuccess, isTrue);
          expect(result.data, equals(0.0));
        });

        test('returns success with average adherence from records', () async {
          final now = DateTime.now();
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-1', studentId: 'student1', date: now,
            plannedQuestions: 10, actualQuestions: 10,
            plannedMinutes: 30, actualMinutes: 30,
            adherenceScore: 0.8,
          ));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-2', studentId: 'student1', date: now,
            plannedQuestions: 10, actualQuestions: 5,
            plannedMinutes: 30, actualMinutes: 15,
            adherenceScore: 0.5,
          ));
          final result = await svc.getCurrentAdherence('student1');
          expect(result.isSuccess, isTrue);
          expect(result.data, closeTo(0.65, 0.01));
        });

        test('returns failure when repository init fails', () async {
          final failingAdherenceRepo = _FailingAdherenceRepository();
          final failingSvc = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: failingAdherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
          );
          final result = await failingSvc.getCurrentAdherence('student1');
          expect(result.isFailure, isTrue);
          expect(result.error, isNotNull);
        });

        test('returns failure when getAverageAdherence returns failure', () async {
          final errorAdherenceRepo = _ErrorAdherenceRepository();
          final errorSvc = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: errorAdherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
          );
          final result = await errorSvc.getCurrentAdherence('student1');
          expect(result.isFailure, isTrue);
        });
      });

      group('getConsecutiveLowAdherenceDays', () {
        test('returns success with 0 when no records exist', () async {
          final result = await svc.getConsecutiveLowAdherenceDays('student1');
          expect(result.isSuccess, isTrue);
          expect(result.data, equals(0));
        });

        test('returns success with consecutive low days from records', () async {
          final today = DateTime.now().dateOnly;
          // Today is still accumulating, so a low record today never
          // extends the walk (canonical streak semantics, #351): the
          // two completed low days before it are the streak.
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-0', studentId: 'student1',
            date: today,
            adherenceScore: 0.3,
          ));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-1', studentId: 'student1',
            date: DateTime(today.year, today.month, today.day - 1),
            adherenceScore: 0.3,
          ));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-2', studentId: 'student1',
            date: DateTime(today.year, today.month, today.day - 2),
            adherenceScore: 0.4,
          ));
          final result = await svc.getConsecutiveLowAdherenceDays('student1');
          expect(result.isSuccess, isTrue);
          expect(result.data, equals(2));
        });

        test('returns 0 when low records have no activity near today', () async {
          // Streaks anchor at today (yesterday's run is still current
          // when today has no record yet): low records from over a week
          // ago with nothing since must not surface as a current streak.
          final today = DateTime.now().dateOnly;
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-stale-1', studentId: 'student1',
            date: DateTime(today.year, today.month, today.day - 11),
            adherenceScore: 0.3,
          ));
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh-stale-2', studentId: 'student1',
            date: DateTime(today.year, today.month, today.day - 10),
            adherenceScore: 0.4,
          ));
          final result = await svc.getConsecutiveLowAdherenceDays('student1');
          expect(result.isSuccess, isTrue);
          expect(result.data, equals(0));
        });

        test('returns failure when repository init fails', () async {
          final failingAdherenceRepo = _FailingAdherenceRepository();
          final failingSvc = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: failingAdherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
          );
          final result = await failingSvc.getConsecutiveLowAdherenceDays('student1');
          expect(result.isFailure, isTrue);
          expect(result.error, isNotNull);
        });

        test('returns failure when getConsecutiveLowAdherenceDays returns failure', () async {
          final errorAdherenceRepo = _ErrorAdherenceRepository();
          final errorSvc = PersonalLearningPlanService(
            planRepository: planRepo,
            adherenceRepository: errorAdherenceRepo,
            roadmapRepository: roadmapRepo,
            config: PlanGenerationConfig(planDurationDays: 3),
          );
          final result = await errorSvc.getConsecutiveLowAdherenceDays('student1');
          expect(result.isFailure, isTrue);
        });
      });

      group('catch block coverage', () {
        test('redistributeMissedWorkload handles rest days correctly', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
                isRestDay: true,
              ),
              DailyPlan(date: now.add(const Duration(days: 2)), dayNumber: 2,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
              ),
            ],
            summary: PlanSummary(totalQuestions: 30, totalMinutes: 60, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 2,
          );
          await planRepo.savePlan(plan);
          final result = await svc.redistributeMissedWorkload('student1', 30, plan, strategy: 'days:1');
          expect(result.isSuccess, isTrue);
        });

        test('redistributeMissedWorkload skips when it already ran today', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 2)),
            dailyPlans: [
              DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
              ),
            ],
            summary: PlanSummary(totalQuestions: 15, totalMinutes: 30, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 3,
            metadata: {'lastRedistributionDate': now.toIso8601String()},
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload('student1', 30, plan, strategy: 'days:1');
          expect(result.isSuccess, isTrue);
          final stored = planRepo.storedPlan!;
          expect(stored.metadata!['lastRedistributionDate'], now.toIso8601String());
          expect(stored.dailyPlans.single.targetMinutes, 30);
        });

        test('redistributeMissedWorkload skips a yesterday marker on the spring-forward day',
            () async {
          // Regression (#2855): the once-per-day guard subtracted 24
          // elapsed hours from local midnight. On the spring-forward day
          // that boundary lands on 2026-03-07T00:00, so a marker from
          // 2026-03-07 (yesterday) classified as stale and redistribution
          // re-ran. Calendar-day comparison keeps yesterday recent no
          // matter how long the day is.
          if (!_zoneObserves2026UsSpringForward()) return;

          final today = DateTime(2026, 3, 8);
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: DateTime(2026, 3, 7),
            dailyPlans: [
              for (var i = 0; i < 4; i++)
                DailyPlan(
                  date: DateTime(2026, 3, 8 + i),
                  dayNumber: i + 1,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 30,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 60, totalMinutes: 120,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
            planDurationDays: 4,
            metadata: {
              'lastRedistributionDate': DateTime(2026, 3, 7).toIso8601String(),
            },
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 30, plan,
            strategy: 'days:2',
            now: today,
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          expect(saved.dailyPlans[1].targetMinutes, 30);
          expect(saved.dailyPlans[2].targetMinutes, 30);
        });

        test('redistributeMissedWorkload skips a yesterday marker but runs for an older one after spring-forward',
            () async {
          // The guard deliberately keeps yesterday recent: the day a
          // redistribution ran only becomes finalized the day after, so it
          // must not be handled twice. A marker older than yesterday is
          // finalized and redistribution still runs across the transition
          // (#2855 acceptance).
          if (!_zoneObserves2026UsSpringForward()) return;

          final today = DateTime(2026, 3, 9);
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: DateTime(2026, 3, 8),
            dailyPlans: [
              for (var i = 0; i < 4; i++)
                DailyPlan(
                  date: DateTime(2026, 3, 9 + i),
                  dayNumber: i + 1,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 15,
                  targetMinutes: 30,
                  focus: 'Study',
                ),
            ],
            summary: PlanSummary(
              totalQuestions: 60, totalMinutes: 120,
              newTopics: 1, reviewTopics: 0,
              estimatedCoverage: 0.5, focusAreas: [],
            ),
            recommendations: [],
            planDurationDays: 4,
            metadata: {
              'lastRedistributionDate': DateTime(2026, 3, 8).toIso8601String(),
            },
          );
          await planRepo.savePlan(plan);

          final skipped = await svc.redistributeMissedWorkload(
            'student1', 30, plan,
            strategy: 'days:2',
            now: today,
          );

          expect(skipped.isSuccess, isTrue);
          final unchanged = planRepo.storedPlan!;
          expect(unchanged.dailyPlans[1].targetMinutes, 30);
          expect(unchanged.dailyPlans[2].targetMinutes, 30);
          expect(unchanged.metadata!['lastRedistributionDate'],
              DateTime(2026, 3, 8).toIso8601String());

          // Two calendar days back: finalized, so the same call runs.
          final older = plan.copyWith(metadata: {
            'lastRedistributionDate': DateTime(2026, 3, 7).toIso8601String(),
          });
          final result = await svc.redistributeMissedWorkload(
            'student1', 30, older,
            strategy: 'days:2',
            now: today,
          );

          expect(result.isSuccess, isTrue);
          final saved = planRepo.storedPlan!;
          // 30 missed minutes over the two receiving days after today,
          // each capped at ceil(30 * 0.5) = 15.
          expect(saved.dailyPlans[1].targetMinutes, 45); // 2026-03-10
          expect(saved.dailyPlans[2].targetMinutes, 45); // 2026-03-11
          expect(saved.dailyPlans[3].targetMinutes, 30); // 2026-03-12
        });

        test('rest-day-only window leaves the marker untouched for a retry',
            () async {
          // Issue #1337: stamping lastRedistributionDate when no minute was
          // placed blocked the day's catch-up via the ranRecently guard.
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: today, dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
              DailyPlan(date: today.add(const Duration(days: 1)), dayNumber: 2,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
                isRestDay: true),
              DailyPlan(date: today.add(const Duration(days: 2)), dayNumber: 3,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
                isRestDay: true),
            ],
            summary: PlanSummary(totalQuestions: 45, totalMinutes: 90, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 3,
          );
          await planRepo.savePlan(plan);

          final first = await svc.redistributeMissedWorkload(
            'student1', 30, plan, strategy: 'days:1', now: today,
          );
          expect(first.isSuccess, isTrue);
          expect(planRepo.storedPlan!.metadata?['lastRedistributionDate'], isNull);

          // The student (or planner) frees a day: the same catch-up can now
          // run because the failed attempt did not stamp the marker.
          final freed = plan.copyWith(
            dailyPlans: [
              plan.dailyPlans[0],
              plan.dailyPlans[1].copyWith(isRestDay: false),
              plan.dailyPlans[2],
            ],
          );
          await planRepo.savePlan(freed);
          final second = await svc.redistributeMissedWorkload(
            'student1', 30, freed, strategy: 'days:1', now: today,
          );
          expect(second.isSuccess, isTrue);
          final stored = planRepo.storedPlan!;
          expect(stored.metadata?['lastRedistributionDate'],
              today.toIso8601String());
          expect(stored.dailyPlans[1].targetMinutes, greaterThan(30));
        });

        test('zero missed minutes leaves the marker untouched', () async {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: today.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study'),
            ],
            summary: PlanSummary(totalQuestions: 15, totalMinutes: 30, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 1,
          );
          await planRepo.savePlan(plan);

          final result = await svc.redistributeMissedWorkload(
            'student1', 0, plan, strategy: 'days:1', now: today,
          );
          expect(result.isSuccess, isTrue);
          expect(planRepo.storedPlan!.metadata?['lastRedistributionDate'], isNull);
          expect(planRepo.storedPlan!.dailyPlans.single.targetMinutes, 30);
        });

        test('redistributeMissedWorkload handles invalid strategy default', () async {
          final now = DateTime.now();
          final plan = PersonalLearningPlan(
            studentId: 'student1',
            generatedAt: now.subtract(const Duration(days: 1)),
            dailyPlans: [
              DailyPlan(date: now.add(const Duration(days: 1)), dayNumber: 1,
                priorityTopics: [], reviewQuestionIds: [], stretchGoalQuestionIds: [],
                targetQuestions: 15, targetMinutes: 30, focus: 'Study',
              ),
            ],
            summary: PlanSummary(totalQuestions: 15, totalMinutes: 30, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
            recommendations: [],
            planDurationDays: 1,
          );
          await planRepo.savePlan(plan);
          final result = await svc.redistributeMissedWorkload('student1', 30, plan, strategy: 'invalid');
          expect(result.isSuccess, isTrue);
        });

        test('redistributeMissedWorkloadForStudent returns failure when plan load throws', () async {
          planRepo.throwOnLoad = true;
          final result = await svc.redistributeMissedWorkloadForStudent('student1', 30);
          expect(result.isFailure, isTrue);
        });
      });
    });
  });

  group('wall-clock reads use the injected clock (#365)', () {
    late FakeMasteryGraphRepository masteryRepo;
    late FakeTopicRepository topicRepo;
    late _FakePlanRepository planRepo;
    late _FakePlanAdherenceRepository adherenceRepo;
    late _FakeRoadmapRepository roadmapRepo;

    setUp(() {
      masteryRepo = FakeMasteryGraphRepository();
      topicRepo = FakeTopicRepository();
      planRepo = _FakePlanRepository();
      adherenceRepo = _FakePlanAdherenceRepository();
      roadmapRepo = _FakeRoadmapRepository();
    });

    PersonalLearningPlanService clockedService(DateTime fixed) =>
        PersonalLearningPlanService(
          masteryService: FakeMasteryGraphService(masteryRepo),
          repository: masteryRepo,
          topicRepository: topicRepo,
          planRepository: planRepo,
          adherenceRepository: adherenceRepo,
          roadmapRepository: roadmapRepo,
          l10n: AppLocalizationsEn(),
          config: PlanGenerationConfig(planDurationDays: 3),
          clock: _FixedClock(fixed),
        );

    test('generatePlan stamps generatedAt from the injected clock', () async {
      final fixed = DateTime(2026, 5, 4, 23, 59, 30);

      final result = await clockedService(fixed).generatePlan('student1');

      expect(result.isSuccess, isTrue);
      expect(result.data!.generatedAt, fixed);
    });

    test('recordDailyAdherence attributes the record to the injected clock day',
        () async {
      // 00:01 - the session belongs to the new day, not the real wall day.
      final fixed = DateTime(2026, 1, 6, 0, 1);
      final plan = PersonalLearningPlan(
        studentId: 'student1',
        generatedAt: fixed.subtract(const Duration(days: 1)),
        dailyPlans: [
          DailyPlan(
            date: fixed,
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 30,
            focus: 'Study',
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 15, totalMinutes: 30,
          newTopics: 1, reviewTopics: 0,
          estimatedCoverage: 0.5, focusAreas: [],
        ),
        recommendations: [],
      );
      await planRepo.savePlan(plan);

      final result = await clockedService(fixed).recordDailyAdherence(
        studentId: 'student1',
        actualQuestions: 15,
        actualMinutes: 30,
      );

      expect(result.isSuccess, isTrue);
      expect(adherenceRepo.records, hasLength(1));
      expect(adherenceRepo.records.single.date, fixed);
    });

    test('redistributeMissedWorkload falls back to the injected clock', () async {
      // Plan is in the future relative to the fixed clock; the metadata stamp
      // is old for the fixed clock but "recent" for the real wall clock.
      final fixed = DateTime(2027, 1, 10, 12);
      final plan = PersonalLearningPlan(
        studentId: 'student1',
        generatedAt: fixed.subtract(const Duration(days: 1)),
        dailyPlans: [
          for (var i = 1; i <= 3; i++)
            DailyPlan(
              date: DateTime(2027, 1, 10 + i),
              dayNumber: i,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 15,
              targetMinutes: 30,
              focus: 'Study',
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 45, totalMinutes: 90,
          newTopics: 1, reviewTopics: 0,
          estimatedCoverage: 0.5, focusAreas: [],
        ),
        recommendations: [],
        planDurationDays: 3,
        metadata: {
          'lastRedistributionDate':
              DateTime(2026, 12, 30).toIso8601String(),
        },
      );
      await planRepo.savePlan(plan);

      final result = await clockedService(fixed)
          .redistributeMissedWorkload('student1', 30, plan);

      expect(result.isSuccess, isTrue);
      final stored = planRepo.storedPlan!;
      final totalMinutes = stored.dailyPlans
          .fold<int>(0, (sum, d) => sum + d.targetMinutes);
      expect(totalMinutes, greaterThan(90));
    });
  });
}

/// Creates a [StudentIdService] whose last recorded activity was
/// [days] days ago, so `getDaysSinceLastActivity()` reports a
/// positive absence. The stale `lastActivityAt` key is removed
/// again after the test.
Future<StudentIdService> _studentIdServiceAwayFor({required int days}) async {
  final service = StudentIdService();
  await service.init();
  final box = Hive.box(HiveBoxNames.studentId);
  await box.put('lastActivityAt',
      DateTime.now().subtract(Duration(days: days)).toIso8601String());
  addTearDown(() async {
    await box.delete('lastActivityAt');
  });
  return service;
}

class FakePlannerAdvisorStrategy implements PlannerAdvisorStrategy {
  @override
  Future<Result<AdvisorAnalysis>> analyzeForPlanGeneration({
    required String studentId,
    required String courseName,
    required int planDurationDays,
    required double targetMinutesPerDay,
    List<String> weakTopicIds = const [],
    List<String> atRiskTopicIds = const [],
    double currentAdherence = 0.0,
    int consecutiveLowAdherenceDays = 0,
  }) async {
    return Result.success(const AdvisorAnalysis(
      workloadEstimate: 'Moderate',
      pathwaySuggestion: 'Start with basics',
      motivationalReasoning: 'Keep going',
      adaptationReasoning: 'On track',
    ));
  }

  @override
  Future<Result<AdvisorAnalysis>> analyzeForAdaptation({
    required String studentId,
    required double currentAdherence,
    required int consecutiveLowDays,
    required String planSummary,
  }) async {
    return Result.success(const AdvisorAnalysis(
      workloadEstimate: 'Reduced',
      pathwaySuggestion: 'Focus on weak areas',
      motivationalReasoning: 'Adjust pace',
      adaptationReasoning: 'Student needs lighter load',
    ));
  }
}

class _EmptyMasteryGraphRepository extends MasteryGraphRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async {
    return Result.success(MasteryState.initial(studentId: studentId, topicId: topicId));
  }

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async {
    return Result.success([]);
  }

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(String studentId, String questionId) async {
    return Result.success(QuestionMasteryState.initial(studentId: studentId, questionId: questionId, now: DateTime.now()));
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(QuestionMasteryState state) async => Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getDueQuestions(String studentId, {DateTime? asOf}) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String studentId, {double threshold = 0.5}) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async => Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async => Result.success({});

  @override
  Future<Result<void>> migrateFromLegacy({required String questionId, String? markscheme, String? correctAnswer, String? explanation}) async => Result.success(null);

  @override
  Future<Result<QuestionEvaluation>> getEvaluation(String questionId) async => Result.failure('Failed');

  @override
  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) async => Result.success(null);

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async => Result.success([]);

  @override
  Future<Result<TopicDependency>> getTopicDependency(String topicId) async => Result.success(TopicDependency(topicId: topicId));

  @override
  Future<Result<void>> updateTopicDependency(TopicDependency dependency) async => Result.success(null);
}

class _FailingAdherenceRepository extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => throw Exception('init failed');

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async => Result.failure('failed');

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId, {double threshold = 0.5, Set<DateTime> restDays = const {}}) async => Result.failure('failed');
}

class _ErrorAdherenceRepository extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async => Result.failure('getAverageAdherence failed');

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId, {double threshold = 0.5, Set<DateTime> restDays = const {}}) async => Result.failure('getConsecutiveLowAdherenceDays failed');
}

class _FailingMasteryGraphRepository extends MasteryGraphRepository {
  @override
  Future<Result<void>> init() async => throw Exception('Init failed');

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async =>
      Result.failure('Failed to get mastery state');

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async =>
      Result.failure('Failed to get all mastery states');

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(String studentId, String questionId) async =>
      Result.success(QuestionMasteryState.initial(studentId: studentId, questionId: questionId, now: DateTime.now()));

  @override
  Future<Result<void>> updateQuestionMasteryState(QuestionMasteryState state) async => Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getDueQuestions(String studentId, {DateTime? asOf}) async =>
      Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String studentId, {double threshold = 0.5}) async =>
      Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async => Result.failure('Failed to get weak topics');

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async => Result.success({});

  @override
  Future<Result<void>> migrateFromLegacy({required String questionId, String? markscheme, String? correctAnswer, String? explanation}) async =>
      Result.success(null);

  @override
  Future<Result<QuestionEvaluation>> getEvaluation(String questionId) async =>
      Result.failure('Failed to get evaluation');

  @override
  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) async => Result.success(null);

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async =>
      Result.failure('Failed to get dependencies');

  @override
  Future<Result<TopicDependency>> getTopicDependency(String topicId) async =>
      Result.failure('Failed to get topic dependency');

  @override
  Future<Result<void>> updateTopicDependency(TopicDependency dependency) async => Result.success(null);
}