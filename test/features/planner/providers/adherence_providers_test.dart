import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/adherence_day_aggregator.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';

class _FakePlannerService extends PlannerService {
  PersonalLearningPlan? _plan;
  List<PlanAdherenceModel> _adherenceRecords = [];
  Map<String, int> _metrics = {};
  final Map<String, PersonalLearningPlan?> _plansByStudent = {};
  final Map<String, List<PlanAdherenceModel>> _recordsByStudent = {};
  final Map<String, Map<String, int>> _metricsByStudent = {};
  final List<String> requestedStudentIds = [];
  bool _throwOnAdherence = false;
  bool _failOnAdherence = false;
  bool _throwOnPlan = false;
  bool _failOnPlan = false;
  bool _throwOnMetrics = false;
  bool _failOnMetrics = false;

  _FakePlannerService() : super(fixedStudentId: 'test-student');

  void setPlan(PersonalLearningPlan p) => _plan = p;
  void setPlanFor(String studentId, PersonalLearningPlan? p) =>
      _plansByStudent[studentId] = p;
  void setAdherenceRecords(List<PlanAdherenceModel> records) => _adherenceRecords = records;
  void setAdherenceRecordsFor(String studentId, List<PlanAdherenceModel> records) =>
      _recordsByStudent[studentId] = records;
  void setMetrics(Map<String, int> m) => _metrics = m;
  void setMetricsFor(String studentId, Map<String, int> m) =>
      _metricsByStudent[studentId] = m;
  void setThrowOnAdherence() => _throwOnAdherence = true;
  void setFailOnAdherence() => _failOnAdherence = true;
  void setThrowOnPlan() => _throwOnPlan = true;
  void setFailOnPlan() => _failOnPlan = true;
  void setThrowOnMetrics() => _throwOnMetrics = true;
  void setFailOnMetrics() => _failOnMetrics = true;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlanFor(String studentId) async {
    requestedStudentIds.add(studentId);
    if (_throwOnPlan) throw Exception('load plan error');
    if (_failOnPlan) return Result.failure('plan storage failed');
    return Result.success(
      _plansByStudent.containsKey(studentId) ? _plansByStudent[studentId] : _plan,
    );
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecordsFor(String studentId) async {
    requestedStudentIds.add(studentId);
    if (_throwOnAdherence) throw Exception('adherence error');
    if (_failOnAdherence) return Result.failure('adherence storage failed');
    return Result.success(_recordsByStudent[studentId] ?? _adherenceRecords);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetricsFor(String studentId) async {
    requestedStudentIds.add(studentId);
    if (_throwOnMetrics) throw Exception('metrics error');
    if (_failOnMetrics) return Result.failure('metrics storage failed');
    return Result.success(_metricsByStudent[studentId] ?? _metrics);
  }
}

class _FixedClock implements Clock {
  final DateTime _now;
  _FixedClock(this._now);

  @override
  DateTime now() => _now;
}

/// A five-day plan (yesterday-2 .. yesterday+2 relative to [restDay])
/// whose middle day is a rest day.
PersonalLearningPlan _planWithRestDay(DateTime restDay) {
  return PersonalLearningPlan(
    studentId: 'test-student',
    generatedAt: restDay.subtract(const Duration(days: 2)),
    dailyPlans: [
      for (var i = -2; i <= 2; i++)
        DailyPlan(
          date: DateTime(restDay.year, restDay.month, restDay.day + i),
          dayNumber: i + 3,
          priorityTopics: const [],
          reviewQuestionIds: const [],
          stretchGoalQuestionIds: const [],
          targetQuestions: i == 0 ? 0 : 15,
          targetMinutes: i == 0 ? 0 : 60,
          isRestDay: i == 0,
        ),
    ],
    summary: PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0,
      focusAreas: const [],
    ),
    recommendations: const [],
  );
}

PersonalLearningPlan _planForToday({
  required String studentId,
  required int targetMinutes,
  required int targetQuestions,
}) {
  final now = DateTime.now();
  return PersonalLearningPlan(
    studentId: studentId,
    generatedAt: now,
    dailyPlans: [
      DailyPlan(
        date: now, dayNumber: 1,
        priorityTopics: [],
        reviewQuestionIds: [], stretchGoalQuestionIds: [],
        targetQuestions: targetQuestions, targetMinutes: targetMinutes,
        focus: 'Study',
      ),
    ],
    summary: PlanSummary(
      totalQuestions: targetQuestions,
      totalMinutes: targetMinutes,
      newTopics: 1, reviewTopics: 0,
      estimatedCoverage: 0.5, focusAreas: [],
    ),
    recommendations: [],
  );
}

void main() {
  group('adherenceSummaryProvider', () {
    test('returns default data when no records exist', () async {
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(_FakePlannerService()),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.averageAdherence, 0.0);
      expect(data.totalDays, 0);
      expect(data.completedDays, 0);
      expect(data.lowAdherenceDays, 0);
      expect(data.currentStreak, 0);
      expect(data.bestStreak, 0);
      expect(data.weeklyTrend, isEmpty);
    });

    test('computes adherence summary correctly', () async {
      final now = DateTime.now();
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student', date: now.subtract(const Duration(days: 2)), plannedMinutes: 60, actualMinutes: 45, adherenceScore: 0.75),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student', date: now.subtract(const Duration(days: 1)), plannedMinutes: 60, actualMinutes: 50, adherenceScore: 0.83),
        PlanAdherenceModel(id: 'a3', studentId: 'test-student', date: now, plannedMinutes: 60, actualMinutes: 30, adherenceScore: 0.5),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.totalDays, 3);
      expect(data.completedDays, 3);
      expect(data.lowAdherenceDays, 0);
      expect(data.averageAdherence, closeTo(0.693, 0.01));
    });

    test('family key selects whose adherence records are read', () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      service.setAdherenceRecordsFor('student-a', [
        PlanAdherenceModel(id: 'a1', studentId: 'student-a',
            date: now, adherenceScore: 0.9),
      ]);
      service.setAdherenceRecordsFor('student-b', [
        PlanAdherenceModel(id: 'b1', studentId: 'student-b',
            date: now, adherenceScore: 0.2),
        PlanAdherenceModel(id: 'b2', studentId: 'student-b',
            date: now.subtract(const Duration(days: 1)), adherenceScore: 0.4),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final a = await container.read(adherenceSummaryProvider('student-a').future);
      final b = await container.read(adherenceSummaryProvider('student-b').future);

      expect(a.totalDays, 1);
      expect(a.averageAdherence, closeTo(0.9, 0.0001));
      expect(b.totalDays, 2);
      expect(b.averageAdherence, closeTo(0.3, 0.0001));
      expect(service.requestedStudentIds,
          containsAll(<String>['student-a', 'student-b']));
    });

    test('identifies low adherence days', () async {
      final now = DateTime.now();
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student', date: now.subtract(const Duration(days: 2)), plannedMinutes: 60, actualMinutes: 10, adherenceScore: 0.17),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student', date: now.subtract(const Duration(days: 1)), plannedMinutes: 60, actualMinutes: 50, adherenceScore: 0.83),
        PlanAdherenceModel(id: 'a3', studentId: 'test-student', date: now, plannedMinutes: 60, actualMinutes: 5, adherenceScore: 0.08),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.lowAdherenceDays, 2);
      expect(data.completedDays, 1);
    });

    test('handles exceptions gracefully', () async {
      final service = _FakePlannerService();
      service.setThrowOnAdherence();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      // A thrown read must surface as an async error, not an all-zero
      // summary indistinguishable from genuine inactivity (#679).
      await expectLater(
        container.read(adherenceSummaryProvider('test-student').future),
        throwsA(predicate((e) => e.toString().contains('adherence error'))),
      );
      final state = container.read(adherenceSummaryProvider('test-student'));
      expect(state.hasError, isTrue);
      expect(state.valueOrNull, isNull);
    });

    test('surfaces a failed adherence Result as an error, not 0%', () async {
      final service = _FakePlannerService();
      service.setFailOnAdherence();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(adherenceSummaryProvider('test-student').future),
        throwsA(predicate(
          (e) => e.toString().contains('adherence storage failed'),
        )),
      );
    });

    test('bestStreak is not inflated by the current streak', () async {
      final now = DateTime.now();
      final service = _FakePlannerService();
      // 4-day historical best (today-8..today-5), a low-adherence day
      // (today-4), then a 4-day current streak (today-3..today).
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student', date: now.subtract(const Duration(days: 8)), adherenceScore: 0.8),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student', date: now.subtract(const Duration(days: 7)), adherenceScore: 0.8),
        PlanAdherenceModel(id: 'a3', studentId: 'test-student', date: now.subtract(const Duration(days: 6)), adherenceScore: 0.8),
        PlanAdherenceModel(id: 'a4', studentId: 'test-student', date: now.subtract(const Duration(days: 5)), adherenceScore: 0.8),
        PlanAdherenceModel(id: 'a5', studentId: 'test-student', date: now.subtract(const Duration(days: 4)), adherenceScore: 0.2),
        PlanAdherenceModel(id: 'a6', studentId: 'test-student', date: now.subtract(const Duration(days: 3)), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a7', studentId: 'test-student', date: now.subtract(const Duration(days: 2)), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a8', studentId: 'test-student', date: now.subtract(const Duration(days: 1)), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a9', studentId: 'test-student', date: now, adherenceScore: 0.9),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.currentStreak, 4);
      expect(data.bestStreak, 4);
    });

    test('currentStreak counts consecutive days ending yesterday', () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      // 5 consecutive good days, no session recorded today yet.
      service.setAdherenceRecords([
        for (var i = 5; i >= 1; i--)
          PlanAdherenceModel(
            id: 'a$i',
            studentId: 'test-student',
            date: now.subtract(Duration(days: i)),
            adherenceScore: 0.9,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.currentStreak, 5);
    });

    test('currentStreak survives a low today and breaks once that day is over '
        '(#1589)', () async {
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student',
            date: DateTime(2026, 5, 10), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student',
            date: DateTime(2026, 5, 11), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a3', studentId: 'test-student',
            date: DateTime(2026, 5, 12), adherenceScore: 0.17),
      ]);

      for (final (now, streak) in [
        (DateTime(2026, 5, 12, 23, 59), 2),
        (DateTime(2026, 5, 13, 0, 1), 0),
      ]) {
        final container = ProviderContainer(
          overrides: [
            plannerServiceProvider.overrideWithValue(service),
            clockProvider.overrideWithValue(_FixedClock(now)),
          ],
        );
        addTearDown(container.dispose);

        final data = await container
            .read(adherenceSummaryProvider('test-student').future);
        expect(data.currentStreak, streak, reason: '$now');
      }
    });

    test('currentStreak counts a day once across several same-day records', () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      // Good yesterday, two sessions (two records) today.
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student',
            date: now.subtract(const Duration(days: 1)), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student',
            date: now, adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a3', studentId: 'test-student',
            date: now, adherenceScore: 0.8),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.currentStreak, 2);
      expect(data.totalDays, 2);
    });

    test('bestStreak counts days, not records', () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      // Two good sessions on a single day.
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student',
            date: now, adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student',
            date: now, adherenceScore: 0.9),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.bestStreak, 1);
      expect(data.totalDays, 1);
    });

    test('bestStreak breaks on gap days', () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      // Good day, inactive day, good day: best streak is 1 day.
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student',
            date: now.subtract(const Duration(days: 2)), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student',
            date: now, adherenceScore: 0.9),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.bestStreak, 1);
      expect(data.currentStreak, 1);
    });

    test('days at 40 % are low and unrecorded days are null (#4134, #4056)',
        () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        for (var i = 1; i <= 3; i++)
          PlanAdherenceModel(id: 'a$i', studentId: 'test-student',
              date: DateTime(now.year, now.month, now.day - i),
              adherenceScore: 0.4),
      ]);

      final container = ProviderContainer(
        overrides: [plannerServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      final data = await container
          .read(adherenceSummaryProvider('test-student').future);
      expect(data.lowAdherenceDays, 3);
      expect(data.currentStreak, 0);
      expect(data.weeklyTrend, [null, null, null, 0.4, 0.4, 0.4, null]);
    });

    test('averageAdherence weights each day once', () async {
      final now = DateTime.now().dateOnly;
      final service = _FakePlannerService();
      // Day 1: one record (0.9). Day 2: two records averaging 0.3.
      // Day-weighted mean: (0.9 + 0.3) / 2 = 0.6.
      service.setAdherenceRecords([
        PlanAdherenceModel(id: 'a1', studentId: 'test-student',
            date: now.subtract(const Duration(days: 1)), adherenceScore: 0.9),
        PlanAdherenceModel(id: 'a2', studentId: 'test-student',
            date: now, adherenceScore: 0.3),
        PlanAdherenceModel(id: 'a3', studentId: 'test-student',
            date: now, adherenceScore: 0.3),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.totalDays, 2);
      expect(data.averageAdherence, closeTo(0.6, 0.0001));
    });

    test('currentStreak and bestStreak survive a spring-forward transition',
        () async {
      // Europe/Berlin springs forward on 2026-03-29, so that
      // calendar day is only 23h long. Elapsed-time arithmetic
      // between the calendar midnights loses an hour and
      // truncates the day difference by one: the streak walk
      // broke after today and the best-streak run test failed
      // across the transition day.
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        for (final day in [28, 29, 30, 31])
          PlanAdherenceModel(
            id: 'a$day',
            studentId: 'test-student',
            date: DateTime(2026, 3, day, 10, 0),
            adherenceScore: 0.9,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(DateTime(2026, 3, 31, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.currentStreak, 4);
      expect(data.bestStreak, 4);
    });

    test('currentStreak ending yesterday survives a spring-forward transition',
        () async {
      // Good streak on Mar 28-30 spanning the 2026-03-29
      // spring-forward, no session recorded today (Mar 31).
      // The first accepted day is yesterday (one calendar day
      // back), which elapsed-time arithmetic miscounts as zero
      // days back and breaks the walk.
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        for (final day in [28, 29, 30])
          PlanAdherenceModel(
            id: 'a$day',
            studentId: 'test-student',
            date: DateTime(2026, 3, day, 10, 0),
            adherenceScore: 0.9,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(DateTime(2026, 3, 31, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.currentStreak, 3);
    });

    test('weeklyTrend shows every day across a spring-forward transition',
        () async {
      // `now.subtract(Duration(days: i))` spans an absolute
      // 24h×i, which lands on 23:00 of the target calendar day
      // for every i whose span contains the 2026-03-29 transition
      // and therefore matches no adherence record.
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        for (final day in [25, 26, 27, 28, 29, 30, 31])
          PlanAdherenceModel(
            id: 'a$day',
            studentId: 'test-student',
            date: DateTime(2026, 3, day, 10, 0),
            adherenceScore: 0.9,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(DateTime(2026, 3, 31, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.weeklyTrend, hasLength(7));
      for (final score in data.weeklyTrend) {
        expect(score, closeTo(0.9, 0.0001));
      }
    });

    test('weeklyTrend shows every day across a fall-back transition',
        () async {
      // Europe/Berlin falls back on 2026-10-25, so that calendar
      // day is 25h long and a 24h×i span lands on 01:00 of the
      // target calendar day, matching no adherence record.
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        for (final day in [20, 21, 22, 23, 24, 25, 26])
          PlanAdherenceModel(
            id: 'b$day',
            studentId: 'test-student',
            date: DateTime(2026, 10, day, 10, 0),
            adherenceScore: 0.8,
          ),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(DateTime(2026, 10, 26, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.weeklyTrend, hasLength(7));
      for (final score in data.weeklyTrend) {
        expect(score, closeTo(0.8, 0.0001));
      }
    });

    test('a rest day without a session does not break the streak', () async {
      // Issue #520: the day in the middle is a planned rest day, so its
      // missing record must not end the run (or resting would be
      // punished while studying on a rest day was rewarded).
      final today = DateTime(2026, 3, 12, 12);
      final service = _FakePlannerService();
      service.setPlan(_planWithRestDay(DateTime(2026, 3, 11)));
      service.setAdherenceRecords([
        PlanAdherenceModel(
            id: 'a1',
            studentId: 'test-student',
            date: DateTime(2026, 3, 10, 10),
            adherenceScore: 0.9),
        PlanAdherenceModel(
            id: 'a2',
            studentId: 'test-student',
            date: DateTime(2026, 3, 12, 10),
            adherenceScore: 0.9),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(today)),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.currentStreak, 2);
      expect(data.bestStreak, 2);
    });

    test('a rest-day record does not raise the average or streak', () async {
      // Issue #520: a legacy perfect record on a rest day must not count
      // as an adherence day.
      final today = DateTime(2026, 3, 12, 12);
      final service = _FakePlannerService();
      service.setPlan(_planWithRestDay(DateTime(2026, 3, 11)));
      service.setAdherenceRecords([
        PlanAdherenceModel(
            id: 'a1',
            studentId: 'test-student',
            date: DateTime(2026, 3, 10, 10),
            adherenceScore: 0.8),
        PlanAdherenceModel(
            id: 'a2',
            studentId: 'test-student',
            date: DateTime(2026, 3, 11, 10),
            adherenceScore: 1.0),
        PlanAdherenceModel(
            id: 'a3',
            studentId: 'test-student',
            date: DateTime(2026, 3, 12, 10),
            adherenceScore: 0.8),
      ]);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(today)),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);
      expect(data.totalDays, 2);
      expect(data.averageAdherence, closeTo(0.8, 0.0001));
      expect(data.currentStreak, 2);
      expect(data.bestStreak, 2);
    });

    test('average equals the canonical day aggregator (#521)', () async {
      // Same fixture through the summary provider and the core aggregator:
      // one single-session day, one three-session day and a record on a
      // plan rest day. Both must yield the day-weighted 0.55 (raw rows
      // would give 0.45) and the rest day must change neither average nor
      // streak inputs.
      final today = DateTime(2026, 3, 12, 12);
      final restDay = DateTime(2026, 3, 11);
      final plan = _planWithRestDay(restDay);
      final records = [
        PlanAdherenceModel(
            id: 'a1',
            studentId: 'test-student',
            date: DateTime(2026, 3, 10, 10),
            adherenceScore: 0.9),
        for (var i = 0; i < 3; i++)
          PlanAdherenceModel(
              id: 'b$i',
              studentId: 'test-student',
              date: DateTime(2026, 3, 12, 9 + i),
              adherenceScore: 0.2),
        PlanAdherenceModel(
            id: 'r1',
            studentId: 'test-student',
            date: DateTime(2026, 3, 11, 10),
            adherenceScore: 1.0),
      ];
      final service = _FakePlannerService();
      service.setPlan(plan);
      service.setAdherenceRecords(records);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(today)),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(adherenceSummaryProvider('test-student').future);

      final aggregator = AdherenceDayAggregator(clock: _FixedClock(today));
      final canonical = aggregator.averageScore(aggregator.aggregate(
        sessions: [
          for (final record in records)
            AdherenceSession(date: record.date, score: record.adherenceScore),
        ],
        planDays: [
          for (final day in plan.dailyPlans)
            AdherencePlanDay(
              date: day.date,
              targetQuestions: day.targetQuestions,
              targetMinutes: day.targetMinutes,
              isRestDay: day.isRestDay,
            ),
        ],
      ));

      expect(data.averageAdherence, closeTo(0.55, 0.0001));
      expect(data.averageAdherence, closeTo(canonical, 0.0001));
      expect(data.totalDays, 2);
    });

    test('surfaces a failed plan Result instead of recomputing without rest days',
        () async {
      // A failed read must not become "no rest days": the streak would
      // then silently fall back to rest-day-breaking behaviour exactly
      // when storage is unhealthy, with no error anywhere.
      final service = _FakePlannerService();
      service.setAdherenceRecords([
        PlanAdherenceModel(
            id: 'a1',
            studentId: 'test-student',
            date: DateTime(2026, 3, 12, 10),
            adherenceScore: 0.9),
      ]);
      service.setFailOnPlan();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(adherenceSummaryProvider('test-student').future),
        throwsA(predicate(
          (e) => e.toString().contains('plan storage failed'),
        )),
      );
    });

    test('rest days come from the requested student plan', () async {
      final today = DateTime(2026, 3, 12, 12);
      final service = _FakePlannerService();
      // Only student-a has a rest day between the two good days.
      service.setPlanFor('student-a', _planWithRestDay(DateTime(2026, 3, 11)));
      service.setPlanFor('student-b', null);
      final records = [
        PlanAdherenceModel(
            id: 'a1',
            studentId: 'x',
            date: DateTime(2026, 3, 10, 10),
            adherenceScore: 0.9),
        PlanAdherenceModel(
            id: 'a2',
            studentId: 'x',
            date: DateTime(2026, 3, 12, 10),
            adherenceScore: 0.9),
      ];
      service.setAdherenceRecordsFor('student-a', records);
      service.setAdherenceRecordsFor('student-b', records);

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(today)),
        ],
      );
      addTearDown(container.dispose);

      final a =
          await container.read(adherenceSummaryProvider('student-a').future);
      final b =
          await container.read(adherenceSummaryProvider('student-b').future);

      expect(a.currentStreak, 2, reason: 'student-a rest day is bridged');
      expect(a.bestStreak, 2);
      expect(b.currentStreak, 1, reason: 'student-b has no rest day');
      expect(b.bestStreak, 1);
      expect(service.requestedStudentIds,
          containsAll(<String>['student-a', 'student-b']));
    });
  });

  group('todayAdherenceProvider', () {
    test('returns default data when no plan or records exist', () async {
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(_FakePlannerService()),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(todayAdherenceProvider('test-student').future);
      expect(data.actualMinutes, 0);
      expect(data.actualQuestions, 0);
      expect(data.plannedMinutes, 0);
      expect(data.plannedQuestions, 0);
      expect(data.progress, 0.0);
    });

    test('computes today adherence from metrics and plan', () async {
      final now = DateTime.now();
      final plan = PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: now,
        dailyPlans: [
          DailyPlan(
            date: now, dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [], stretchGoalQuestionIds: [],
            targetQuestions: 15, targetMinutes: 60, focus: 'Study',
          ),
        ],
        summary: PlanSummary(totalQuestions: 15, totalMinutes: 60, newTopics: 1, reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
        recommendations: [],
      );

      final service = _FakePlannerService();
      service.setPlan(plan);
      service.setMetrics({'actualMinutesToday': 45, 'actualQuestionsToday': 10});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(todayAdherenceProvider('test-student').future);
      expect(data.actualMinutes, 45);
      expect(data.actualQuestions, 10);
      expect(data.plannedMinutes, 60);
      expect(data.plannedQuestions, 15);
      expect(data.progress, closeTo(0.75, 0.01));
    });

    test('returns actual-only data when no plan exists', () async {
      final service = _FakePlannerService();
      service.setMetrics({'actualMinutesToday': 30, 'actualQuestionsToday': 5});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final data = await container.read(todayAdherenceProvider('test-student').future);
      expect(data.actualMinutes, 30);
      expect(data.actualQuestions, 5);
      expect(data.plannedMinutes, 0);
      expect(data.plannedQuestions, 0);
    });

    test('family key selects whose metrics and plan are read', () async {
      final service = _FakePlannerService();
      service.setMetricsFor('student-a', {
        'actualMinutesToday': 30, 'actualQuestionsToday': 5,
      });
      service.setMetricsFor('student-b', {
        'actualMinutesToday': 10, 'actualQuestionsToday': 2,
      });
      service.setPlanFor('student-a', _planForToday(
          studentId: 'student-a', targetMinutes: 60, targetQuestions: 10));
      service.setPlanFor('student-b', _planForToday(
          studentId: 'student-b', targetMinutes: 20, targetQuestions: 4));

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final a = await container.read(todayAdherenceProvider('student-a').future);
      final b = await container.read(todayAdherenceProvider('student-b').future);

      expect(a.actualMinutes, 30);
      expect(a.plannedMinutes, 60);
      expect(a.progress, closeTo(0.5, 0.0001));
      expect(b.actualMinutes, 10);
      expect(b.plannedMinutes, 20);
      expect(b.progress, closeTo(0.5, 0.0001));
      expect(service.requestedStudentIds,
          containsAll(<String>['student-a', 'student-b']));
    });

    test('surfaces a thrown read as an error, not zero activity', () async {
      final service = _FakePlannerService();
      service.setThrowOnMetrics();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(todayAdherenceProvider('test-student').future),
        throwsA(predicate((e) => e.toString().contains('metrics error'))),
      );
      final state = container.read(todayAdherenceProvider('test-student'));
      expect(state.hasError, isTrue);
      expect(state.valueOrNull, isNull);
    });

    test('surfaces a failed metrics Result as an error, not zero activity',
        () async {
      final service = _FakePlannerService();
      service.setFailOnMetrics();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(todayAdherenceProvider('test-student').future),
        throwsA(predicate(
          (e) => e.toString().contains('metrics storage failed'),
        )),
      );
    });

    test('surfaces a failed plan Result as an error, not "no plan"', () async {
      final service = _FakePlannerService();
      service.setFailOnPlan();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(todayAdherenceProvider('test-student').future),
        throwsA(predicate(
          (e) => e.toString().contains('plan storage failed'),
        )),
      );
    });

    test('uses clockProvider for the today lookup across a DST boundary',
        () async {
      // Europe/Berlin spring-forward day (23h): the plan day lookup and
      // the summary anchor must both come from the injected clock, not
      // the wall clock.
      final pinned = DateTime(2026, 3, 29, 12);
      final service = _FakePlannerService();
      service.setMetrics({'actualMinutesToday': 30, 'actualQuestionsToday': 5});
      service.setAdherenceRecords([
        PlanAdherenceModel(
            id: 'a1', studentId: 'test-student',
            date: pinned, adherenceScore: 0.6),
      ]);
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: pinned,
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 3, 29), dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [], stretchGoalQuestionIds: [],
            targetQuestions: 20, targetMinutes: 90, focus: 'Study',
          ),
        ],
        summary: PlanSummary(
            totalQuestions: 20, totalMinutes: 90, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.5, focusAreas: []),
        recommendations: [],
      ));

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(pinned)),
        ],
      );
      addTearDown(container.dispose);

      final today =
          await container.read(todayAdherenceProvider('test-student').future);
      final summary =
          await container.read(adherenceSummaryProvider('test-student').future);

      // The pinned day's plan is resolved (the wall clock would find none).
      expect(today.plannedMinutes, 90);
      expect(today.plannedQuestions, 20);
      expect(today.progress, closeTo(30 / 90, 0.0001));
      // Both providers agree on the same 'today' anchor.
      expect(summary.totalDays, 1);
      expect(summary.currentStreak, 1);
    });
  });
}
