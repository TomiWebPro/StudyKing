import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/providers/day_boundary_providers.dart';
import 'package:studyking/features/planner/providers/plan_providers.dart'
    show PlanProgressException;
import 'package:studyking/features/planner/services/planner_service.dart';

class _FakePlannerService extends PlannerService {
  PersonalLearningPlan? _plan;
  List<PlanAdherenceModel> _adherenceRecords = [];
  Map<String, int> _metrics = {};
  bool _failLoadPlan = false;
  bool _failMetrics = false;
  bool _failAdherenceRecords = false;

  _FakePlannerService() : super(lessonAgentService: null, localeName: 'en');

  void setPlan(PersonalLearningPlan p) => _plan = p;
  void setAdherenceRecords(List<PlanAdherenceModel> records) =>
      _adherenceRecords = records;
  void setMetrics(Map<String, int> m) => _metrics = m;
  void setFailLoadPlan() => _failLoadPlan = true;
  void setFailMetrics() => _failMetrics = true;
  void setFailAdherenceRecords() => _failAdherenceRecords = true;

  @override
  Future<Result<PersonalLearningPlan?>> loadExistingPlan() async {
    if (_failLoadPlan) return Result.failure('plan read failed');
    return Result.success(_plan);
  }

  @override
  Future<Result<List<RoadmapModel>>> loadRoadmaps() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<PendingActionModel>>> loadPendingActions() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Session>>> getMissedLessons() async {
    return Result.success([]);
  }

  @override
  Future<Result<Map<String, int>>> getAdherenceMetrics() async {
    if (_failMetrics) return Result.failure('metrics read failed');
    return Result.success(_metrics);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getAdherenceRecords() async {
    if (_failAdherenceRecords) {
      return Result.failure('adherence records read failed');
    }
    return Result.success(_adherenceRecords);
  }
}

class _FixedClock implements Clock {
  final DateTime _now;
  _FixedClock(this._now);

  @override
  DateTime now() => _now;
}

/// Clock whose value the test can move, standing in for wall time passing.
class _MutableClock implements Clock {
  DateTime current;
  _MutableClock(this.current);

  @override
  DateTime now() => current;
}

void main() {
  group('PlanProgressData', () {
    test('has correct default values', () {
      final data = PlanProgressData();
      expect(data.plannedMinutesToday, 0);
      expect(data.actualMinutesToday, 0);
      expect(data.plannedQuestionsToday, 0);
      expect(data.actualQuestionsToday, 0);
      expect(data.todayProgress, 0.0);
      expect(data.totalPlanDays, 0);
      expect(data.completedDays, 0);
      expect(data.cumulativeProgress, 0.0);
      expect(data.weeklyProgress, isEmpty);
    });

    test('can be created with custom values', () {
      final data = PlanProgressData(
        plannedMinutesToday: 60,
        actualMinutesToday: 45,
        plannedQuestionsToday: 15,
        actualQuestionsToday: 10,
        todayProgress: 0.75,
        totalPlanDays: 30,
        completedDays: 20,
        cumulativeProgress: 0.67,
        weeklyProgress: [
          DailyProgress(date: DateTime(2026, 1, 1), plannedMinutes: 30, actualMinutes: 25),
        ],
      );
      expect(data.plannedMinutesToday, 60);
      expect(data.actualMinutesToday, 45);
      expect(data.cumulativeProgress, 0.67);
    });

    test('weeklyProgress can hold multiple DailyProgress entries', () {
      final data = PlanProgressData(
        weeklyProgress: [
          DailyProgress(date: DateTime(2026, 1, 1)),
          DailyProgress(date: DateTime(2026, 1, 2)),
          DailyProgress(date: DateTime(2026, 1, 3)),
        ],
      );
      expect(data.weeklyProgress, hasLength(3));
    });
  });

  group('DailyProgress', () {
    test('has correct default values', () {
      final dp = DailyProgress(date: DateTime(2026, 1, 1));
      expect(dp.date, DateTime(2026, 1, 1));
      expect(dp.plannedMinutes, 0);
      expect(dp.actualMinutes, 0);
    });

    test('can be created with custom values', () {
      final dp = DailyProgress(
        date: DateTime(2026, 6, 15),
        plannedMinutes: 60,
        actualMinutes: 45,
      );
      expect(dp.plannedMinutes, 60);
      expect(dp.actualMinutes, 45);
    });

    test('supports different dates', () {
      final dp1 = DailyProgress(date: DateTime(2026, 1, 1));
      final dp2 = DailyProgress(date: DateTime(2026, 6, 15));
      expect(dp1.date.isBefore(dp2.date), true);
    });
  });

  group('planProgressProvider', () {
    test('returns default PlanProgressData when no plan exists', () async {
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(_FakePlannerService()),
        ],
      );
      addTearDown(container.dispose);

      final progress = await container.read(planProgressProvider.future);
      expect(progress.plannedMinutesToday, 0);
      expect(progress.actualMinutesToday, 0);
      expect(progress.todayProgress, 0.0);
      expect(progress.totalPlanDays, 0);
      expect(progress.completedDays, 0);
      expect(progress.cumulativeProgress, 0.0);
      expect(progress.weeklyProgress, isEmpty);
    });

    test('recomputes after a plan revision bump instead of serving the cached value',
        () async {
      final service = _FakePlannerService();
      final now = DateTime(2026, 5, 10, 12);
      PersonalLearningPlan planWithTarget(int minutes) => PersonalLearningPlan(
            studentId: 'test-student',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: DateTime(2026, 5, 10, 8),
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: minutes,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: minutes,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.5,
              focusAreas: [],
            ),
            recommendations: [],
            targetMinutesPerDay: minutes.toDouble(),
          );
      service.setPlan(planWithTarget(60));
      service.setMetrics({'actualMinutesToday': 0, 'actualQuestionsToday': 0});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider
              .overrideWithValue(_FixedClock(now)),
        ],
      );
      addTearDown(container.dispose);

      final first = await container.read(planProgressProvider.future);
      expect(first.plannedMinutesToday, 60);

      // The plan changes underneath, but nothing has told the provider.
      service.setPlan(planWithTarget(90));
      final cached = await container.read(planProgressProvider.future);
      expect(cached.plannedMinutesToday, 60);

      // A revision bump is the invalidation every plan writer performs.
      container.read(planRevisionProvider.notifier).state++;
      final refreshed = await container.read(planProgressProvider.future);
      expect(refreshed.plannedMinutesToday, 90);
    });

    test('failed plan read surfaces AsyncError, not the empty card', () async {
      final service = _FakePlannerService()..setFailLoadPlan();
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      // Behavioral: the failure propagates instead of degrading to a
      // zeroed PlanProgressData that renders "No data uploaded".
      await expectLater(
        container.read(planProgressProvider.future),
        throwsA(
          predicate((e) => e.toString().contains('plan read failed')),
        ),
      );
      final state = container.read(planProgressProvider);
      expect(state.hasError, isTrue);
      expect(state.valueOrNull, isNull);
    });

    test('successful metrics with no actuals still render planned values',
        () async {
      PersonalLearningPlan planForToday() => PersonalLearningPlan(
            studentId: 'test-student',
            generatedAt: DateTime(2026, 3, 30, 12, 0),
            dailyPlans: [
              DailyPlan(
                date: DateTime(2026, 3, 30, 10, 0),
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
              totalQuestions: 15,
              totalMinutes: 60,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.5,
              focusAreas: [],
            ),
            recommendations: [],
          );

      final service = _FakePlannerService()..setPlan(planForToday());
      // The real service always returns both keys on success; "no actuals"
      // means zero values, not a map missing the contract keys (which the
      // provider deliberately rejects).
      service.setMetrics({'actualMinutesToday': 0, 'actualQuestionsToday': 0});
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(
            _FixedClock(DateTime(2026, 3, 30, 12, 0)),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Successful metrics with no actuals: planned values survive and
      // actuals are 0. A *failed* metrics read is different and must
      // surface as AsyncError (see the #1342 test below).
      final progress = await container.read(planProgressProvider.future);
      expect(progress.plannedMinutesToday, 60);
      expect(progress.plannedQuestionsToday, 15);
      expect(progress.actualMinutesToday, 0);
      expect(progress.actualQuestionsToday, 0);
      expect(progress.todayProgress, 0.0);
    });

    test('failed adherence records read surfaces AsyncError, not an empty week',
        () async {
      final service = _FakePlannerService()
        ..setPlan(PersonalLearningPlan(
          studentId: 'test-student',
          generatedAt: DateTime(2026, 3, 30, 12, 0),
          dailyPlans: [
            DailyPlan(
              date: DateTime(2026, 3, 30, 10, 0),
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
            totalQuestions: 15,
            totalMinutes: 60,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.5,
            focusAreas: [],
          ),
          recommendations: [],
        ))
        ..setMetrics({'actualMinutesToday': 10, 'actualQuestionsToday': 2})
        ..setFailAdherenceRecords();
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(
            _FixedClock(DateTime(2026, 3, 30, 12, 0)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(planProgressProvider.future),
        throwsA(isA<PlanProgressException>()),
      );
      expect(container.read(planProgressProvider).hasError, isTrue);
    });

    test('weeklyProgress carries planned and actual minutes across a spring-forward transition',
        () async {
      // Europe/Berlin springs forward on 2026-03-29, so that
      // calendar day is only 23h long. Elapsed-time arithmetic
      // (`todayStart.subtract(Duration(days: i))`) spans an
      // absolute 24h×i and lands on 23:00 of the previous
      // calendar day for every i whose span contains the
      // transition, so it never equals the calendar midnights
      // plan days and adherence records are keyed by: the six
      // days before "today" were emitted with zero minutes.
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 3, 30, 12, 0),
        dailyPlans: [
          for (var i = 0; i < 7; i++)
            DailyPlan(
              date: DateTime(2026, 3, 24 + i, 10, 0),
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
          totalQuestions: 105,
          totalMinutes: 420,
          newTopics: 7,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
      ));
      // Sessions recorded on every day of the previous week
      // (Mar 23-29), with distinct minute counts so a day that
      // fails to match its record cannot borrow another day's.
      service.setAdherenceRecords([
        for (final day in [23, 24, 25, 26, 27, 28, 29])
          PlanAdherenceModel(
            id: 'a$day',
            studentId: 'test-student',
            date: DateTime(2026, 3, day, 10, 0),
            plannedMinutes: 60,
            actualMinutes: day,
            adherenceScore: 0.9,
          ),
      ]);
      service.setMetrics({'actualMinutesToday': 30, 'actualQuestionsToday': 5});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(DateTime(2026, 3, 30, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final progress = await container.read(planProgressProvider.future);
      expect(progress.weeklyProgress, hasLength(7));
      // Mar 24-29: each day carries the plan's target minutes
      // and that day's own recorded actual minutes.
      for (var i = 0; i < 6; i++) {
        final entry = progress.weeklyProgress[i];
        expect(entry.plannedMinutes, 60, reason: 'Mar ${24 + i}');
        expect(entry.actualMinutes, 24 + i, reason: 'Mar ${24 + i}');
      }
      // Today (Mar 30) carries the plan target; no session
      // recorded yet, so actual minutes are zero.
      expect(progress.weeklyProgress[6].plannedMinutes, 60);
      expect(progress.weeklyProgress[6].actualMinutes, 0);
      // Every emitted day key is a calendar midnight.
      for (final entry in progress.weeklyProgress) {
        expect(entry.date.hour, 0);
        expect(entry.date.minute, 0);
      }
    });

    test('weeklyProgress carries planned and actual minutes across a fall-back transition',
        () async {
      // Europe/Berlin falls back on 2026-10-25, so that calendar
      // day is 25h long and a 24h×i span lands on 01:00 of the
      // target calendar day, matching no plan day or adherence
      // record: the six days before "today" were zeroed.
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 10, 26, 12, 0),
        dailyPlans: [
          for (var i = 0; i < 7; i++)
            DailyPlan(
              date: DateTime(2026, 10, 20 + i, 10, 0),
              dayNumber: i + 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 15,
              targetMinutes: 45,
              focus: 'Study',
            ),
        ],
        summary: PlanSummary(
          totalQuestions: 105,
          totalMinutes: 315,
          newTopics: 7,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
      ));
      service.setAdherenceRecords([
        for (final day in [20, 21, 22, 23, 24, 25])
          PlanAdherenceModel(
            id: 'b$day',
            studentId: 'test-student',
            date: DateTime(2026, 10, day, 10, 0),
            plannedMinutes: 45,
            actualMinutes: day,
            adherenceScore: 0.9,
          ),
      ]);
      service.setMetrics({'actualMinutesToday': 20, 'actualQuestionsToday': 5});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(_FixedClock(DateTime(2026, 10, 26, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final progress = await container.read(planProgressProvider.future);
      expect(progress.weeklyProgress, hasLength(7));
      // Oct 20-25: each day carries the plan's target minutes
      // and that day's own recorded actual minutes.
      for (var i = 0; i < 6; i++) {
        final entry = progress.weeklyProgress[i];
        expect(entry.plannedMinutes, 45, reason: 'Oct ${20 + i}');
        expect(entry.actualMinutes, 20 + i, reason: 'Oct ${20 + i}');
      }
      // Today (Oct 26) carries the plan target; no session
      // recorded yet, so actual minutes are zero.
      expect(progress.weeklyProgress[6].plannedMinutes, 45);
      expect(progress.weeklyProgress[6].actualMinutes, 0);
      for (final entry in progress.weeklyProgress) {
        expect(entry.date.hour, 0);
        expect(entry.date.minute, 0);
      }
    });

    test('a single >=0.5 record does not complete a low-mean day (#966)',
        () async {
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 3, 30, 12, 0),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 3, 28, 10, 0),
            dayNumber: 1,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 15,
            targetMinutes: 60,
          ),
          DailyPlan(
            date: DateTime(2026, 3, 29, 10, 0),
            dayNumber: 2,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 15,
            targetMinutes: 60,
          ),
          DailyPlan(
            date: DateTime(2026, 3, 30, 10, 0),
            dayNumber: 3,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 15,
            targetMinutes: 60,
            isRestDay: true,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 45,
          totalMinutes: 180,
          newTopics: 3,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: const [],
        ),
        recommendations: const [],
      ));
      PlanAdherenceModel record(String id, int day, double score) =>
          PlanAdherenceModel(
            id: id,
            studentId: 'test-student',
            date: DateTime(2026, 3, day, 10, 0),
            plannedMinutes: 60,
            actualMinutes: 10,
            adherenceScore: score,
          );
      service.setAdherenceRecords([
        // Mar 28 mean = (0.9+0.1+0.1+0.1)/4 = 0.30 -> not complete.
        record('m1', 28, 0.9),
        record('m2', 28, 0.1),
        record('m3', 28, 0.1),
        record('m4', 28, 0.1),
        // Mar 29 mean = (0.8+0.6)/2 = 0.70 -> complete.
        record('g1', 29, 0.8),
        record('g2', 29, 0.6),
      ]);
      service.setMetrics({'actualMinutesToday': 0, 'actualQuestionsToday': 0});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(
              _FixedClock(DateTime(2026, 3, 30, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final progress = await container.read(planProgressProvider.future);
      // Only Mar 29 (mean >= 0.5) and the rest day count as completed.
      expect(progress.completedDays, 2);
      expect(progress.totalPlanDays, 3);
      expect(progress.cumulativeProgress, closeTo(2 / 3, 0.001));
    });

    test('future rest days do not count as completed (#670)', () async {
      // offset 0 = Mar 28; the fixed clock below sits on Mar 29 (offset 1).
      DailyPlan day(int offset, {bool rest = false}) => DailyPlan(
            date: DateTime(2026, 3, 28 + offset, 10, 0),
            dayNumber: offset + 1,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 15,
            targetMinutes: 60,
            isRestDay: rest,
          );
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 3, 28, 12, 0),
        dailyPlans: [
          day(0, rest: true), // past rest day -> counts
          day(1), // today, nothing studied yet
          day(2, rest: true), // future rest day -> must not count
          day(3),
          day(4, rest: true), // future rest day -> must not count
        ],
        summary: PlanSummary(
          totalQuestions: 30,
          totalMinutes: 120,
          newTopics: 2,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: const [],
        ),
        recommendations: const [],
      ));
      service.setAdherenceRecords(const []);
      service.setMetrics({'actualMinutesToday': 0, 'actualQuestionsToday': 0});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(
              _FixedClock(DateTime(2026, 3, 29, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final progress = await container.read(planProgressProvider.future);
      expect(progress.totalPlanDays, 5);
      expect(progress.completedDays, 1);
      expect(progress.cumulativeProgress, closeTo(1 / 5, 0.001));
    });

    test('recomputes today after the clock crosses midnight (#1945)', () async {
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 12, 16, 10),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 12, 16),
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 60,
            focus: 'Study',
          ),
          DailyPlan(
            date: DateTime(2026, 12, 17),
            dayNumber: 2,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 90,
            focus: 'Study',
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 30,
          totalMinutes: 150,
          newTopics: 2,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: [],
        ),
        recommendations: [],
      ));
      service.setMetrics({'actualMinutesToday': 0, 'actualQuestionsToday': 0});
      final clock = _MutableClock(DateTime(2026, 12, 16, 22));
      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(clock),
        ],
      );
      addTearDown(container.dispose);

      final before = await container.read(planProgressProvider.future);
      expect(before.plannedMinutesToday, 60);

      // The process survives midnight: the day boundary moves on, so
      // planProgress must recompute against the new day, not yesterday.
      clock.current = DateTime(2026, 12, 17, 0, 5);
      container.read(dayBoundaryProvider.notifier).refresh();

      final after = await container.read(planProgressProvider.future);
      expect(after.plannedMinutesToday, 90);
    });

    test('a failed metrics read surfaces an error state, not zero progress (#1342)',
        () async {
      // Architect REDIRECT (fabricated-metrics-default): defaulting the
      // failed read to 0 made the progress ring look healthy and never
      // retried. The provider must fail explicitly instead.
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 3, 30, 12, 0),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 3, 30, 10, 0),
            dayNumber: 1,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 15,
            targetMinutes: 60,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 15,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: const [],
        ),
        recommendations: const [],
      ));
      service.setFailMetrics();

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(
              _FixedClock(DateTime(2026, 3, 30, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(planProgressProvider.future),
        throwsA(isA<PlanProgressException>()),
      );
    });

    test('a successful metrics read carries today actuals into progress data',
        () async {
      final service = _FakePlannerService();
      service.setPlan(PersonalLearningPlan(
        studentId: 'test-student',
        generatedAt: DateTime(2026, 3, 30, 12, 0),
        dailyPlans: [
          DailyPlan(
            date: DateTime(2026, 3, 30, 10, 0),
            dayNumber: 1,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 15,
            targetMinutes: 60,
          ),
        ],
        summary: PlanSummary(
          totalQuestions: 15,
          totalMinutes: 60,
          newTopics: 1,
          reviewTopics: 0,
          estimatedCoverage: 0.5,
          focusAreas: const [],
        ),
        recommendations: const [],
      ));
      service.setMetrics({'actualMinutesToday': 45, 'actualQuestionsToday': 10});

      final container = ProviderContainer(
        overrides: [
          plannerServiceProvider.overrideWithValue(service),
          clockProvider.overrideWithValue(
              _FixedClock(DateTime(2026, 3, 30, 12, 0))),
        ],
      );
      addTearDown(container.dispose);

      final progress = await container.read(planProgressProvider.future);
      expect(progress.actualMinutesToday, 45);
      expect(progress.actualQuestionsToday, 10);
      expect(progress.plannedMinutesToday, 60);
      expect(progress.todayProgress, closeTo(0.75, 0.001));
    });
  });
}
