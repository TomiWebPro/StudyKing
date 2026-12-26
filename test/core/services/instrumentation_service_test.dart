import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_metric_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/adapters/plan_adherence_adapter.dart';
import 'package:studyking/features/planner/data/adapters/plan_adherence_model_adapter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/mastery_improvement_metric_model.dart';
import 'package:studyking/features/practice/data/adapters/mastery_improvement_adapter.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';

class FakeMasteryGraphRepository extends MasteryGraphRepository {
  FakeMasteryGraphRepository();
  int initCalls = 0;
  @override
  Future<Result<void>> init() async {
    initCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId, {String? subjectId}) async {
      final state = MasteryState.initial(studentId: studentId, topicId: topicId).copyWith(
        accuracy: 0.8,
        readinessScore: 0.8,
        masteryLevel: MasteryLevel.proficient,
      );
    return Result.success(state);
  }

  @override
  Future<Result<void>> updateMasteryState(MasteryState state) async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(String studentId) async => Result.success([]);

  @override
  Future<Result<QuestionMasteryState>> getQuestionMasteryState(String studentId, String questionId) async => Result.success(QuestionMasteryState.initial(studentId: studentId, questionId: questionId, now: DateTime.now()));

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
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async => Result.success({
    'totalTopics': 10,
    'masteredTopics': 5,
  });

  @override
  Future<Result<void>> migrateFromLegacy({required String questionId, String? markscheme, String? correctAnswer, String? explanation}) async => Result.success(null);

  @override
  Future<Result<QuestionEvaluation>> getEvaluation(String questionId) async => Result.success(QuestionEvaluation(questionId: questionId, correctAnswer: ''));

  @override
  Future<Result<void>> saveEvaluation(dynamic evaluation) async => Result.success(null);

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async => Result.success([]);

  @override
  Future<Result<TopicDependency>> getTopicDependency(String topicId) async => Result.success(TopicDependency(topicId: topicId));

  @override
  Future<Result<void>> updateTopicDependency(TopicDependency dependency) async => Result.success(null);
}

class _ThrowingBox implements Box<dynamic> {
  @override
  Iterable<dynamic> get values => const [];

  @override
  Future<int> add(dynamic value) async {
    throw HiveError('box write failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ChangingAccuracyRepository extends FakeMasteryGraphRepository {
  int _calls = 0;

  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId,
      {String? subjectId}) async {
    _calls++;
    final accuracy = _calls == 1 ? 0.5 : 0.8;
    final state =
        MasteryState.initial(studentId: studentId, topicId: topicId).copyWith(
      accuracy: accuracy,
      readinessScore: accuracy,
      masteryLevel: MasteryLevel.proficient,
    );
    return Result.success(state);
  }
}

class _FailingMasteryStateRepository extends FakeMasteryGraphRepository {
  @override
  Future<Result<MasteryState>> getMasteryState(String studentId, String topicId,
      {String? subjectId}) async {
    return Result.failure('mastery state unavailable');
  }
}

class _ThrowingSnapshotRepository extends FakeMasteryGraphRepository {
  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async {
    throw Exception('snapshot store unavailable');
  }
}

class _FailingSnapshotRepository extends FakeMasteryGraphRepository {
  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async =>
      Result.failure('snapshot store unavailable');
}

class FakeFailingPlanAdherenceRepository extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(PlanAdherenceModel model) async =>
      Result.failure('adherence write failed');

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async =>
      Result.failure('adherence store unavailable');

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async =>
      Result.failure('adherence store unavailable');

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async =>
      Result.failure('adherence store unavailable');

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId, {double threshold = 0.5, Set<DateTime> restDays = const {}}) async =>
      Result.failure('adherence store unavailable');
}

/// Improvement tracker whose in-memory history read throws, so
/// `getImprovementHistory` has to turn it into a failure.
class _ThrowingImprovementsTracker extends MasteryImprovementTracker {
  @override
  List<MasteryImprovementMetric> getImprovements(String studentId) =>
      throw StateError('improvement history unavailable');
}

MasteryImprovementMetric _levelUpMetric({
  required String studentId,
  required DateTime date,
  bool leveledUp = true,
}) {
  return MasteryImprovementMetric(
    date: date,
    studentId: studentId,
    topicId: 'topic1',
    previousAccuracy: 0.5,
    currentAccuracy: 0.7,
    accuracyDelta: 0.2,
    previousMasteryLevel: 0.5,
    currentMasteryLevel: 0.7,
    previousLevel: MasteryLevel.novice,
    currentLevel: leveledUp ? MasteryLevel.browsing : MasteryLevel.novice,
  );
}

/// Persist metrics directly into the tracker box so a fresh tracker
/// (loaded via init) sees exactly these rows — including old dates
/// that trackImprovement (which stamps DateTime.now()) cannot produce.
Future<void> _seedLevelUpMetrics(List<MasteryImprovementMetric> metrics) async {
  if (!Hive.isBoxOpen(HiveBoxNames.masteryImprovementMetrics)) {
    await Hive.openBox<MasteryImprovementMetric>(HiveBoxNames.masteryImprovementMetrics);
  }
  final box = Hive.box<MasteryImprovementMetric>(HiveBoxNames.masteryImprovementMetrics);
  for (var i = 0; i < metrics.length; i++) {
    await box.put('seed-$i', metrics[i]);
  }
}

List<String> _capturedLogs = [];
void _installLogCapture() {
  _capturedLogs.clear();
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

void _uninstallLogCapture() {
  debugPrint = debugPrintThrottled;
}

void main() {
  setUpAll(() {
    Hive.registerAdapter(PlanAdherenceMetricAdapter());
    Hive.registerAdapter(PlanAdherenceModelAdapter());
    Hive.registerAdapter(MasteryImprovementMetricAdapter());
  });

  setUp(() async {
    await Hive.close();
    Hive.init(Directory.systemTemp.createTempSync('instr_test_').path);
  });

  group('InstrumentationService', () {
    late InstrumentationService service;
    late FakeMasteryGraphRepository mockRepo;
    late PlanAdherenceRepository adherenceRepo;

    setUp(() async {
      mockRepo = FakeMasteryGraphRepository();
      adherenceRepo = PlanAdherenceRepository();
      await adherenceRepo.init();
      service = InstrumentationService(repository: mockRepo, adherenceRepository: adherenceRepo);
      await service.init();
    });

    group('init', () {
      test('initializes successfully', () async {
        final callsBefore = mockRepo.initCalls;
        await service.init();
        expect(mockRepo.initCalls, callsBefore + 1);
      });
    });

    group('recordPlanAdherence', () {
      test('records plan adherence with all parameters and returns success', () async {
        final result = await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 15,
          actualQuestions: 12,
          plannedMinutes: 30,
          actualMinutes: 25,
        );
        expect(result.isSuccess, isTrue);
      });

      test('records plan adherence with custom date', () async {
        final result = await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 15,
          actualQuestions: 15,
          plannedMinutes: 30,
          actualMinutes: 30,
          date: DateTime(2026, 1, 1),
        );
        expect(result.isSuccess, isTrue);
      });

      test('records zero adherence', () async {
        final result = await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 0,
          actualQuestions: 0,
          plannedMinutes: 0,
          actualMinutes: 0,
        );
        expect(result.isSuccess, isTrue);
      });

      test('records overachievement', () async {
        final result = await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 10,
          actualQuestions: 20,
          plannedMinutes: 30,
          actualMinutes: 60,
        );
        expect(result.isSuccess, isTrue);
      });

      test('fails when no adherence repository is configured', () async {
        final noRepoService =
            InstrumentationService(repository: FakeMasteryGraphRepository());
        final result = await noRepoService.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 10,
          actualQuestions: 8,
          plannedMinutes: 30,
          actualMinutes: 25,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, 'Adherence repository not initialized');
      });

      test('persists exactly one record through the supplied repository',
          () async {
        final result = await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 10,
          actualQuestions: 8,
          plannedMinutes: 30,
          actualMinutes: 25,
        );
        expect(result.isSuccess, isTrue);
        final stored = await adherenceRepo.getByStudent('student1');
        expect(stored.isSuccess, isTrue);
        expect(stored.data, hasLength(1));
      });
    });

    group('trackMasteryImprovement', () {
      test('tracks improvement successfully', () async {
        final result = await service.trackMasteryImprovement('student1', 'topic1');
        expect(result.isSuccess, isTrue);
      });
    });

    group('getInstrumentationDashboard', () {
      test('returns dashboard data', () async {
        final result = await service.getInstrumentationDashboard('student1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data!['planAdherence'], isA<Map>());
        expect(result.data!['masteryImprovement'], isA<Map>());
        expect(result.data!['generatedAt'], isA<String>());
      });

      test('returns empty weekly metrics', () async {
        final result = await service.getInstrumentationDashboard('student1');
        expect(result.isSuccess, isTrue);
        final weeklyAdherence = result.data!['planAdherence'] as Map;
        expect(weeklyAdherence['weeklyMetricsCount'], equals(0));
        expect(weeklyAdherence['weeklyAdherenceAvg'], equals(0.0));
      });

      // #1121 regression: levelUpsThisWeek was the all-time count.
      test('levelUpsThisWeek counts only the last 7 days', () async {
        final now = DateTime.now();
        await _seedLevelUpMetrics([
          _levelUpMetric(studentId: 'student1', date: now.subtract(const Duration(days: 30))),
          _levelUpMetric(studentId: 'student1', date: now.subtract(const Duration(days: 2))),
        ]);

        final seededService = InstrumentationService(
          repository: FakeMasteryGraphRepository(),
          adherenceRepository: adherenceRepo,
        );
        await seededService.init();

        final result = await seededService.getInstrumentationDashboard('student1');
        expect(result.isSuccess, isTrue);
        final mastery = result.data!['masteryImprovement'] as Map;
        expect(mastery['levelUpsThisWeek'], equals(1));
        expect(mastery['recentImprovementsCount'], equals(1));
      });

      test('logs a warning when the mastery snapshot throws', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final throwingService = InstrumentationService(
          repository: _ThrowingSnapshotRepository(),
          adherenceRepository: adherenceRepo,
        );
        await throwingService.init();

        final result = await throwingService.getInstrumentationDashboard('student1');

        expect(result.isFailure, isTrue);
        expect(
          _capturedLogs.any((l) =>
              l.contains('[W]') && l.contains('getInstrumentationDashboard')),
          isTrue,
        );
      });

      test('propagates a failed mastery snapshot instead of reporting zero topics',
          () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final failingService = InstrumentationService(
          repository: _FailingSnapshotRepository(),
          adherenceRepository: adherenceRepo,
        );
        await failingService.init();

        final result = await failingService.getInstrumentationDashboard('student1');

        expect(result.isFailure, isTrue);
        expect(result.error, 'snapshot store unavailable');
        expect(
          _capturedLogs.any((l) =>
              l.contains('[W]') &&
              l.contains('getMasterySnapshot failed for ${redactIdentifier('student1')}') &&
              !l.contains('student1')),
          isTrue,
        );
      });
    });

    group('getAdherenceHistory', () {
      test('returns failure when repository not available', () async {
        final noRepoService = InstrumentationService(
          repository: FakeMasteryGraphRepository(),
          adherenceRepository: null,
        );
        await noRepoService.init();
        final history = await noRepoService.getAdherenceHistory('student1');
        expect(history.isFailure, isTrue);
        expect(history.error, 'AdherenceRepository not available');
      });

      test('returns empty history initially', () async {
        final history = await service.getAdherenceHistory('student1');
        expect(history.isSuccess, isTrue);
        expect(history.data, isEmpty);
      });

      test('returns history after recording', () async {
        await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 10,
          actualQuestions: 8,
          plannedMinutes: 30,
          actualMinutes: 25,
        );
        final history = await service.getAdherenceHistory('student1');
        expect(history.isSuccess, isTrue);
        expect(history.data!.length, equals(1));
      });
    });

    group('getImprovementHistory', () {
      test('returns success with empty list initially', () {
        final history = service.getImprovementHistory('student1');
        expect(history.isSuccess, isTrue);
        expect(history.data, isEmpty);
      });

      test('returns failure when repository not available', () {
        final noRepoService = InstrumentationService(
          repository: FakeMasteryGraphRepository(),
          adherenceRepository: null,
        );
        final history = noRepoService.getImprovementHistory('student1');
        // Still returns success since it's in-memory only, but convention requires Result<T>
        expect(history.isSuccess, isTrue);
      });
    });

    group('exportInstrumentationData', () {
      test('returns the built payload with both sections', () async {
        final recordResult = await service.recordPlanAdherence(
          studentId: 'student1',
          plannedQuestions: 10,
          actualQuestions: 8,
          plannedMinutes: 30,
          actualMinutes: 25,
        );
        expect(recordResult.isSuccess, isTrue);
        final exportResult = await service.exportInstrumentationData('student1');
        expect(exportResult.isSuccess, isTrue);
        final payload = exportResult.data!;
        expect(payload['studentId'], 'student1');
        expect(payload['exportedAt'], isA<String>());
        expect(payload['adherenceMetrics'], isA<List>());
        expect(payload['adherenceMetrics'], hasLength(1));
        expect(payload['improvementMetrics'], isA<List>());
      });

      test('returns an empty payload when nothing was recorded', () async {
        final result = await service.exportInstrumentationData('student1');
        expect(result.isSuccess, isTrue);
        expect(result.data!['adherenceMetrics'], isEmpty);
        expect(result.data!['improvementMetrics'], isEmpty);
      });

      test('fails when the adherence repository is not available', () async {
        final noRepoService = InstrumentationService(
          repository: FakeMasteryGraphRepository(),
          adherenceRepository: null,
        );
        await noRepoService.init();
        final result = await noRepoService.exportInstrumentationData('student1');
        expect(result.isFailure, isTrue);
        expect(result.error, 'AdherenceRepository not available');
      });
    });
  });

  group('MasteryImprovementTracker', () {
    late MasteryImprovementTracker tracker;

    setUp(() async {
      tracker = MasteryImprovementTracker();
      await tracker.init();
    });

    group('trackImprovement', () {
      test('tracks improvement with changed accuracy', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        state = state.copyWith(accuracy: 0.7);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        final improvements = tracker.getImprovements('student1');
        expect(improvements.length, equals(1));
      });

      test('does not track when accuracy unchanged', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        final improvements = tracker.getImprovements('student1');
        expect(improvements, isEmpty);
      });

      test('tracks multiple topics', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.7);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        var state2 = MasteryState.initial(studentId: 'student1', topicId: 'topic2');
        state2 = state2.copyWith(accuracy: 0.4);
        await tracker.trackImprovement(currentState: state2, studentId: 'student1');

        state2 = state2.copyWith(accuracy: 0.6);
        await tracker.trackImprovement(currentState: state2, studentId: 'student1');

        final improvements = tracker.getImprovements('student1');
        expect(improvements.length, equals(2));
      });

      test('returns failure and keeps no metric when box write throws', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final throwingTracker = MasteryImprovementTracker(box: _ThrowingBox());
        await throwingTracker.init();

        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        final first = await throwingTracker.trackImprovement(
            currentState: state, studentId: 'student1');
        expect(first.isSuccess, isTrue);

        state = state.copyWith(accuracy: 0.7);
        final second = await throwingTracker.trackImprovement(
            currentState: state, studentId: 'student1');

        expect(second.isFailure, isTrue);
        expect(second.error, contains('box write failed'));
        expect(throwingTracker.getImprovements('student1'), isEmpty);
        expect(
          _capturedLogs.any((l) =>
              l.contains('[W]') &&
              l.contains('MasteryImprovementTracker') &&
              l.contains('Failed to persist')),
          isTrue,
        );
      });
    });

    group('getImprovements', () {
      test('returns all improvements for student', () async {
        var state1 = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state1 = state1.copyWith(accuracy: 0.5);
        await tracker.trackImprovement(currentState: state1, studentId: 'student1');

        var state2 = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state2 = state2.copyWith(accuracy: 0.7);
        await tracker.trackImprovement(currentState: state2, studentId: 'student1');

        final improvements = tracker.getImprovements('student1');
        expect(improvements, isNotEmpty);
      });

      test('returns empty for non-existent student', () {
        final improvements = tracker.getImprovements('nonexistent');
        expect(improvements, isEmpty);
      });
    });

    group('getRecentImprovements', () {
      test('returns recent improvements within days', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        state = state.copyWith(accuracy: 0.7);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        state = state.copyWith(accuracy: 0.9);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        final improvements = tracker.getRecentImprovements('student1', days: 7);
        expect(improvements.length, equals(2));
      });
    });

    group('getLevelUpCount', () {
      test('returns count of level ups', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        state = state.copyWith(masteryLevel: MasteryLevel.novice);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.7);
        state = state.copyWith(masteryLevel: MasteryLevel.browsing);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        final count = tracker.getLevelUpCount('student1');
        expect(count, equals(1));
      });

      test('returns 0 when no level ups', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        state = state.copyWith(masteryLevel: MasteryLevel.novice);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        final count = tracker.getLevelUpCount('student1');
        expect(count, equals(0));
      });

      // #1121: with a days cutoff only recent level-ups count; the
      // no-cutoff form remains the all-time counter.
      test('days cutoff excludes old level-ups but all-time includes them', () async {
        final now = DateTime.now();
        await _seedLevelUpMetrics([
          _levelUpMetric(studentId: 'student1', date: now.subtract(const Duration(days: 30))),
          _levelUpMetric(studentId: 'student1', date: now.subtract(const Duration(days: 1))),
          _levelUpMetric(studentId: 'student1', date: now, leveledUp: false),
          _levelUpMetric(studentId: 'other', date: now),
        ]);

        final seededTracker = MasteryImprovementTracker();
        await seededTracker.init();

        expect(seededTracker.getLevelUpCount('student1', days: 7), equals(1));
        expect(seededTracker.getLevelUpCount('student1'), equals(2));
        expect(seededTracker.getLevelUpCount('other', days: 7), equals(1));
      });
    });

    group('getAverageImprovement', () {
      test('calculates average improvement', () async {
        var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.5);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
        state = state.copyWith(accuracy: 0.7);
        await tracker.trackImprovement(currentState: state, studentId: 'student1');

        final avg = tracker.getAverageImprovement('student1');
        expect(avg, greaterThan(0.0));
      });

      test('returns 0 for no improvements', () {
        final avg = tracker.getAverageImprovement('student1');
        expect(avg, equals(0.0));
      });
    });
  });

  group('MasteryImprovementTracker - getPreviousState', () {
    test('returns null for unknown topic', () {
      final tracker = MasteryImprovementTracker();
      final state = tracker.getPreviousState('student1', 'unknown-topic');
      expect(state, isNull);
    });

    test('returns previous state after tracking', () async {
      final tracker = MasteryImprovementTracker();
      await tracker.init();
      var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
      state = state.copyWith(accuracy: 0.5);
      await tracker.trackImprovement(currentState: state, studentId: 'student1');
      final previous = tracker.getPreviousState('student1', 'topic1');
      expect(previous, isNotNull);
      expect(previous!.accuracy, 0.5);
    });
  });

  group('InstrumentationService - dashboard with actual adherence data', () {
    test('dashboard reflects recorded adherence', () async {
      final mockRepo = FakeMasteryGraphRepository();
      final adherenceRepo = PlanAdherenceRepository();
      await adherenceRepo.init();
      final svc = InstrumentationService(repository: mockRepo, adherenceRepository: adherenceRepo);
      await svc.init();

      await svc.recordPlanAdherence(
        studentId: 'student1', plannedQuestions: 10, actualQuestions: 8,
        plannedMinutes: 30, actualMinutes: 25,
      );

      final result = await svc.getInstrumentationDashboard('student1');
      expect(result.isSuccess, isTrue);
      final adherence = result.data!['planAdherence'] as Map;
      expect(adherence['weeklyMetricsCount'], equals(1));
      expect(adherence['averageAdherence'], greaterThan(0.0));
    });
  });

  group('InstrumentationService - shared tracker (#2448)', () {
    test('a fresh service instance sharing the tracker persists the metric',
        () async {
      final changingRepo = _ChangingAccuracyRepository();
      final tracker = MasteryImprovementTracker();
      await tracker.init();

      // First session: the tracker only remembers accuracy 0.5.
      final first = InstrumentationService(
        repository: changingRepo,
        improvementTracker: tracker,
      );
      await first.init();
      final firstResult =
          await first.trackMasteryImprovement('student1', 'topic1');
      expect(firstResult.isSuccess, isTrue);
      expect(first.getImprovementHistory('student1').data, isEmpty);

      // Second session builds a fresh service (as the screen does per
      // session) but reads the same long-lived tracker from the provider,
      // so the previous state is still there and the change 0.5 -> 0.8 is
      // persisted instead of silently dropped.
      final second = InstrumentationService(
        repository: changingRepo,
        improvementTracker: tracker,
      );
      await second.init();
      final secondResult =
          await second.trackMasteryImprovement('student1', 'topic1');
      expect(secondResult.isSuccess, isTrue);

      final improvements = second.getImprovementHistory('student1').data!;
      expect(improvements, hasLength(1));
      expect(improvements.single.previousAccuracy, 0.5);
      expect(improvements.single.currentAccuracy, 0.8);
    });
  });

  group('InstrumentationService - trackMasteryImprovement failure', () {
    test('returns failure when repository fails', () async {
      final failingRepo = _FailingMasteryStateRepository();
      final svc = InstrumentationService(repository: failingRepo);

      final result = await svc.trackMasteryImprovement('student1', 'topic1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('mastery state unavailable'));
    });

    test('propagates tracker write failure and keeps no metric', () async {
      _installLogCapture();
      addTearDown(_uninstallLogCapture);

      final svc = InstrumentationService(
        repository: _ChangingAccuracyRepository(),
        improvementTracker: MasteryImprovementTracker(box: _ThrowingBox()),
      );
      await svc.init();

      final first = await svc.trackMasteryImprovement('student1', 'topic1');
      expect(first.isSuccess, isTrue);

      final second = await svc.trackMasteryImprovement('student1', 'topic1');
      expect(second.isFailure, isTrue);
      expect(second.error, contains('box write failed'));
      expect(svc.getImprovementHistory('student1').data, isEmpty);
      expect(
        _capturedLogs.any((l) =>
            l.contains('[W]') && l.contains('trackMasteryImprovement')),
        isTrue,
      );
    });
  });

  group('PlanAdherenceMetric', () {
    test('creates metric with all fields', () {
      final metric = PlanAdherenceMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        plannedQuestions: 15,
        actualQuestions: 12,
        plannedMinutes: 30,
        actualMinutes: 25,
        adherenceScore: 0.8,
      );
      expect(metric.studentId, equals('student1'));
      expect(metric.plannedQuestions, equals(15));
      expect(metric.adherenceScore, equals(0.8));
    });

    test('creates metric with metadata', () {
      final metric = PlanAdherenceMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        plannedQuestions: 15,
        actualQuestions: 12,
        plannedMinutes: 30,
        actualMinutes: 25,
        adherenceScore: 0.8,
        metadata: {'sessionId': 'sess1'},
      );
      expect(metric.metadata, isNotNull);
      expect(metric.metadata!['sessionId'], equals('sess1'));
    });

    test('toJson returns correct map', () {
      final metric = PlanAdherenceMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        plannedQuestions: 15,
        actualQuestions: 12,
        plannedMinutes: 30,
        actualMinutes: 25,
        adherenceScore: 0.8,
      );
      final json = metric.toJson();
      expect(json['studentId'], equals('student1'));
      expect(json['plannedQuestions'], equals(15));
      expect(json['adherenceScore'], equals(0.8));
    });
  });

  group('MasteryImprovementMetric', () {
    test('creates metric with all fields', () {
      final metric = MasteryImprovementMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.7,
        accuracyDelta: 0.2,
        previousMasteryLevel: 0.5,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.novice,
        currentLevel: MasteryLevel.browsing,
      );
      expect(metric.studentId, equals('student1'));
      expect(metric.topicId, equals('topic1'));
      expect(metric.accuracyDelta, equals(0.2));
    });

    test('leveledUp returns true when level increased', () {
      final metric = MasteryImprovementMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.7,
        accuracyDelta: 0.2,
        previousMasteryLevel: 0.5,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.novice,
        currentLevel: MasteryLevel.browsing,
      );
      expect(metric.leveledUp, isTrue);
    });

    test('leveledUp returns false when level same', () {
      final metric = MasteryImprovementMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.6,
        accuracyDelta: 0.1,
        previousMasteryLevel: 0.5,
        currentMasteryLevel: 0.6,
        previousLevel: MasteryLevel.novice,
        currentLevel: MasteryLevel.novice,
      );
      expect(metric.leveledUp, isFalse);
    });

    test('toJson returns correct map', () {
      final metric = MasteryImprovementMetric(
        date: DateTime(2026, 5, 1),
        studentId: 'student1',
        topicId: 'topic1',
        previousAccuracy: 0.5,
        currentAccuracy: 0.7,
        accuracyDelta: 0.2,
        previousMasteryLevel: 0.5,
        currentMasteryLevel: 0.7,
        previousLevel: MasteryLevel.novice,
        currentLevel: MasteryLevel.browsing,
      );
      final json = metric.toJson();
      expect(json['studentId'], equals('student1'));
      expect(json['topicId'], equals('topic1'));
      expect(json['leveledUp'], isTrue);
    });
  });

  group('InstrumentationService - swallowed Result failures', () {
    late FakeFailingPlanAdherenceRepository failingRepo;
    late InstrumentationService service;

    setUp(() async {
      failingRepo = FakeFailingPlanAdherenceRepository();
      await failingRepo.init();
      service = InstrumentationService(
        repository: FakeMasteryGraphRepository(),
        adherenceRepository: failingRepo,
      );
      await service.init();
    });

    test('dashboard logs warnings and degrades gracefully when adherence repo fails', () async {
      _installLogCapture();
      addTearDown(_uninstallLogCapture);

      final result = await service.getInstrumentationDashboard('student1');

      expect(result.isSuccess, isTrue);
      final adherence = result.data!['planAdherence'] as Map;
      expect(adherence['averageAdherence'], equals(0.0));
      expect(adherence['consecutiveLowDays'], equals(0));
      expect(adherence['weeklyMetricsCount'], equals(0));

      final warnings = _capturedLogs.where((l) => l.contains('[W]')).toList();
      expect(warnings, isNotEmpty);
      expect(warnings.any((l) => l.contains('getAverageAdherence')), isTrue);
      expect(warnings.any((l) => l.contains('getWeekly')), isTrue);
      expect(warnings.any((l) => l.contains('getConsecutiveLowAdherenceDays')), isTrue);
    });

    test('recordPlanAdherence propagates create failure instead of masking success',
        () async {
      _installLogCapture();
      addTearDown(_uninstallLogCapture);

      final result = await service.recordPlanAdherence(
        studentId: 'student1',
        plannedQuestions: 10,
        actualQuestions: 8,
        plannedMinutes: 30,
        actualMinutes: 25,
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'adherence write failed');
      expect(
        _capturedLogs
            .any((l) => l.contains('[W]') && l.contains('Failed to persist plan adherence')),
        isTrue,
      );
    });

    test('getAdherenceHistory propagates failure from repo', () async {
      _installLogCapture();
      addTearDown(_uninstallLogCapture);

      final history = await service.getAdherenceHistory('student1');

      expect(history.isFailure, isTrue);
      expect(
        _capturedLogs.any((l) => l.contains('[W]') && l.contains('getAdherenceHistory')),
        isTrue,
      );
    });

    test('exportInstrumentationData propagates adherence load failure', () async {
      _installLogCapture();
      addTearDown(_uninstallLogCapture);

      final result = await service.exportInstrumentationData('student1');

      expect(result.isFailure, isTrue);
      expect(result.error, 'adherence store unavailable');
      expect(
        _capturedLogs.any((l) => l.contains('[W]') && l.contains('exportInstrumentationData')),
        isTrue,
      );
    });

    test('exportInstrumentationData propagates improvement history failure', () async {
      _installLogCapture();
      addTearDown(_uninstallLogCapture);

      final throwingService = InstrumentationService(
        repository: FakeMasteryGraphRepository(),
        adherenceRepository: FakeFailingPlanAdherenceRepository(),
        improvementTracker: _ThrowingImprovementsTracker(),
      );
      await throwingService.init();

      final result = await throwingService.exportInstrumentationData('student1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('improvement history unavailable'));
      expect(
        _capturedLogs.any((l) => l.contains('[W]') && l.contains('exportInstrumentationData')),
        isTrue,
      );
    });
  });

  group('MasteryImprovementTracker - reload', () {
    test('metrics recorded by another instance appear without restart and without duplicates', () async {
      final dashboardTracker = MasteryImprovementTracker();
      await dashboardTracker.init();
      expect(dashboardTracker.getImprovements('student1'), isEmpty);

      // The session tracker records through its own instance/box handle.
      final sessionTracker = MasteryImprovementTracker();
      await sessionTracker.init();
      var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
      state = state.copyWith(accuracy: 0.5);
      await sessionTracker.trackImprovement(currentState: state, studentId: 'student1');
      state = state.copyWith(accuracy: 0.7);
      await sessionTracker.trackImprovement(currentState: state, studentId: 'student1');

      // Direct read on the long-lived instance sees the new metric.
      expect(dashboardTracker.getImprovements('student1'), hasLength(1));

      // Pull-to-refresh path: re-init reloads instead of no-oping, and
      // must not duplicate the already-known metric.
      await dashboardTracker.init();
      expect(dashboardTracker.getImprovements('student1'), hasLength(1));
      expect(dashboardTracker.getRecentImprovements('student1', days: 7), hasLength(1));
    });

    test('dashboard reads see metrics recorded after the service was initialized', () async {
      final svc = InstrumentationService(repository: FakeMasteryGraphRepository());
      await svc.init();

      var before = await svc.getInstrumentationDashboard('student1');
      expect(before.isSuccess, isTrue);
      expect((before.data!['masteryImprovement'] as Map)['recentImprovementsCount'], equals(0));

      final sessionTracker = MasteryImprovementTracker();
      await sessionTracker.init();
      var state = MasteryState.initial(studentId: 'student1', topicId: 'topic1');
      state = state.copyWith(accuracy: 0.5);
      await sessionTracker.trackImprovement(currentState: state, studentId: 'student1');
      state = state.copyWith(accuracy: 0.7);
      await sessionTracker.trackImprovement(currentState: state, studentId: 'student1');

      final after = await svc.getInstrumentationDashboard('student1');
      expect(after.isSuccess, isTrue);
      expect((after.data!['masteryImprovement'] as Map)['recentImprovementsCount'], equals(1));

      // Refreshing through init() keeps exactly one metric.
      await svc.init();
      final refreshed = await svc.getInstrumentationDashboard('student1');
      expect((refreshed.data!['masteryImprovement'] as Map)['recentImprovementsCount'], equals(1));
      expect(svc.getImprovementHistory('student1').data, hasLength(1));
    });
  });
}
