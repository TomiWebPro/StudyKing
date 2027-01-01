import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/study_streak.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/adapters.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';
import 'package:studyking/features/planner/services/personal_learning_plan_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FakePlanAdherenceRepository extends PlanAdherenceRepository {
  final List<PlanAdherenceModel> _storage = [];
  int averageAdherenceCallCount = 0;
  bool failOnInit = false;
  bool failOnGetAverage = false;
  bool failOnLowDays = false;
  bool failOnGetByStudent = false;
  bool failOnGetWeekly = false;

  @override
  Future<Result<void>> init() async {
    if (failOnInit) throw Exception('Init failed');
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(PlanAdherenceModel model) async {
    _storage.add(model);
    return Result.success(null);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(
    String studentId,
  ) async {
    if (failOnGetByStudent) {
      return Result.failure('adherence read failed');
    }
    return Result.success(
      _storage.where((m) => m.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByPlan(
    String studentId,
    String planId,
  ) async {
    if (failOnGetByStudent) {
      return Result.failure('adherence read failed');
    }
    return Result.success(
      _storage
          .where(
            (m) =>
                m.studentId == studentId &&
                PlanAdherenceRepository.matchesPlan(m, planId),
          )
          .toList(),
    );
  }

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async {
    averageAdherenceCallCount++;
    if (failOnGetAverage) return Result.failure('adherence avg read failed');
    final metrics = _storage.where((m) => m.studentId == studentId).toList();
    if (metrics.isEmpty) return Result.success(0.0);
    // Mirror of the real implementation: one mean per calendar day, then
    // the day-weighted average (#521).
    final dayTotals = <DateTime, double>{};
    final dayCounts = <DateTime, int>{};
    for (final metric in metrics) {
      final day = metric.date.dateOnly;
      dayTotals[day] = (dayTotals[day] ?? 0.0) + metric.adherenceScore;
      dayCounts[day] = (dayCounts[day] ?? 0) + 1;
    }
    final dayScores = [
      for (final day in dayTotals.keys) dayTotals[day]! / dayCounts[day]!,
    ];
    return Result.success(
      dayScores.fold<double>(0.0, (s, v) => s + v) / dayScores.length,
    );
  }

  @override
  Future<Result<double>> getAverageAdherenceForPlan(
    String studentId,
    String planId,
  ) async {
    if (failOnGetAverage) return Result.failure('adherence avg read failed');
    final metrics = _storage
        .where(
          (m) =>
              m.studentId == studentId &&
              PlanAdherenceRepository.matchesPlan(m, planId),
        )
        .toList();
    if (metrics.isEmpty) return Result.success(0.0);
    return Result.success(
      metrics.fold<double>(0.0, (s, m) => s + m.adherenceScore) /
          metrics.length,
    );
  }

  DateTime Function() now = DateTime.now;

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDaysForPlan(
    String studentId,
    String planId, {
    double threshold = lowAdherenceThreshold,
    Set<DateTime> restDays = const {},
  }) async {
    final metrics = _storage
        .where(
          (m) =>
              m.studentId == studentId &&
              PlanAdherenceRepository.matchesPlan(m, planId),
        )
        .toList();
    final rest = restDays.map((d) => d.dateOnly).toSet();
    // Mirror of the real implementation: complete-day shared walk
    // (#2303) - a partial today never extends the low run.
    final dayScores = meanScoreByDay(metrics
        .where((m) => !rest.contains(m.date.dateOnly))
        .map((m) => (date: m.date, score: m.adherenceScore)));
    return Result.success(
      lowAdherenceStreakDays(
        dayScores,
        now(),
        threshold: threshold,
        restDays: rest,
      ).length,
    );
  }

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(
    String studentId, {
    double threshold = lowAdherenceThreshold,
    Set<DateTime> restDays = const {},
  }) async {
    if (failOnLowDays) return Result.failure('low days read failed');
    final metrics = _storage.where((m) => m.studentId == studentId).toList();
    if (metrics.isEmpty) return Result.success(0);
    final rest = restDays.map((d) => d.dateOnly).toSet();
    // Mirror of the real implementation: one mean score per calendar
    // day (rest-day records dropped), then the canonical #351
    // today-or-yesterday walk with every recorded day evaluated and
    // rest days neutral (#3372).
    final dayTotals = <DateTime, double>{};
    final dayCounts = <DateTime, int>{};
    for (final metric in metrics) {
      final day = metric.date.dateOnly;
      if (rest.contains(day)) continue;
      dayTotals[day] = (dayTotals[day] ?? 0.0) + metric.adherenceScore;
      dayCounts[day] = (dayCounts[day] ?? 0) + 1;
    }
    final dayScores = <DateTime, double>{
      for (final day in dayTotals.keys) day: dayTotals[day]! / dayCounts[day]!,
    };
    final lowDays = dayScores.entries
        .where((e) => e.value < threshold)
        .map((e) => e.key)
        .toSet();
    return Result.success(
      currentStreakLength(
        lowDays,
        now(),
        evaluatedDays: dayScores.keys.toSet(),
        restDays: rest,
      ),
    );
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    if (failOnGetWeekly) {
      return Result.failure('weekly adherence read failed');
    }
    return Result.success(
      _storage.where((m) => m.studentId == studentId).toList(),
    );
  }

  @override
  Future<Result<PlanAdherenceModel?>> getToday(String studentId) async {
    return Result.success(null);
  }
}

class _FakePlanRepository extends PlanRepository {
  PersonalLearningPlan? storedPlan;
  bool failOnInit = false;
  bool failOnLoadPlan = false;
  bool throwOnLoadPlan = false;
  int initCallCount = 0;

  @override
  Future<Result<void>> init() async {
    initCallCount++;
    if (failOnInit) throw Exception('plan box cannot open');
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    if (throwOnLoadPlan) throw Exception('plan load exploded');
    if (failOnLoadPlan) return Result.failure('plan load failed');
    return Result.success(storedPlan);
  }

  @override
  Future<Result<void>> savePlan(PersonalLearningPlan plan) async {
    storedPlan = plan;
    return Result.success(null);
  }
}

class _FakePlanService extends PersonalLearningPlanService {
  final _FakePlanAdherenceRepository adherenceRepo;

  _FakePlanService({required this.adherenceRepo})
    : super(adherenceRepository: adherenceRepo);

  @override
  Future<Result<void>> recordDailyAdherence({
    required String studentId,
    required int actualQuestions,
    required int actualMinutes,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async {
    final model = PlanAdherenceModel(
      id: 'test_${DateTime.now().millisecondsSinceEpoch}',
      studentId: studentId,
      date: DateTime.now(),
      plannedQuestions: 0,
      actualQuestions: actualQuestions,
      plannedMinutes: 0,
      actualMinutes: actualMinutes,
      adherenceScore: actualQuestions > 0 || actualMinutes > 0 ? 0.8 : 0.0,
      planId: planId,
    );
    await adherenceRepo.create(model);
    return Result.success(null);
  }
}

class _FixedClock implements Clock {
  _FixedClock(this._now);
  final DateTime _now;

  @override
  DateTime now() => _now;
}

void main() {
  group('PlanAdherenceOrchestrator', () {
    late _FakePlanAdherenceRepository adherenceRepo;
    late _FakePlanRepository planRepo;
    late PlanAdherenceOrchestrator adapter;

    setUp(() {
      Hive.init(Directory.systemTemp.createTempSync('plan_adapter_test_').path);
      registerPlannerAdapters();
      adherenceRepo = _FakePlanAdherenceRepository();
      planRepo = _FakePlanRepository();
      adapter = PlanAdherenceOrchestrator(
        adherenceRepository: adherenceRepo,
        planRepository: planRepo,
        planService: _FakePlanService(adherenceRepo: adherenceRepo),
      );
    });

    group('checkAdherence', () {
      test('returns no deviation when no adherence data exists', () async {
        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.requiresRegeneration, false);
        expect(result.data!.requiresEscalation, false);
        expect(result.data!.message, '');
      });

      test('returns no deviation when adherence is high', () async {
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_1',
            studentId: 'student-1',
            date: DateTime.now(),
            adherenceScore: 0.9,
          ),
        );
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_2',
            studentId: 'student-1',
            date: DateTime.now().subtract(const Duration(days: 1)),
            adherenceScore: 0.8,
          ),
        );

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.requiresRegeneration, false);
      });

      test(
        'returns regeneration suggestion after 3+ low adherence days',
        () async {
          for (var i = 0; i < 3; i++) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_low_$i',
                studentId: 'student-1',
                date: DateTime.now().subtract(Duration(days: i + 1)),
                adherenceScore: 0.3,
              ),
            );
          }

          final result = await adapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(result.data!.consecutiveLowDays, 3);
          expect(result.data!.requiresRegeneration, true);
          expect(result.data!.requiresEscalation, false);
        },
      );

      test('returns escalation after 7+ low adherence days', () async {
        for (var i = 0; i < 7; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_vlow_$i',
              studentId: 'student-1',
              date: DateTime.now().subtract(Duration(days: i + 1)),
              adherenceScore: 0.2,
            ),
          );
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 7);
        expect(result.data!.requiresRegeneration, true);
        expect(result.data!.requiresEscalation, true);
      });

      test('checkAdherence ignores another plan low days (#1800)', () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          planId: 'plan-a',
          generatedAt: DateTime.now(),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: const [],
        );
        // Abandoned plan: three low days that would force regeneration
        // if blended into the active plan's streak/average.
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'old_low_$i',
              studentId: 'student-1',
              planId: 'plan-b',
              date: DateTime.now().subtract(Duration(days: i)),
              adherenceScore: 0.2,
            ),
          );
        }
        // Active plan: two good days.
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'new_1',
            studentId: 'student-1',
            planId: 'plan-a',
            date: DateTime.now(),
            adherenceScore: 0.9,
          ),
        );
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'new_2',
            studentId: 'student-1',
            planId: 'plan-a',
            date: DateTime.now().subtract(const Duration(days: 1)),
            adherenceScore: 0.8,
          ),
        );

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.averageAdherence, closeTo(0.85, 0.001));
        expect(result.data!.missedMinutes, 0);
        expect(result.data!.requiresRegeneration, false);
      });

      test(
        'missedMinutes is the actual shortfall for partial adherence '
        '(55/60 over 3 low days = 15, not the 60-min daily target)',
        () async {
          for (var i = 0; i < 3; i++) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_partial_$i',
                studentId: 'student-1',
                date: DateTime.now().subtract(Duration(days: i + 1)),
                plannedMinutes: 60,
                actualMinutes: 55,
                adherenceScore: 0.3,
              ),
            );
          }

          final result = await adapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(result.data!.consecutiveLowDays, 3);
          expect(result.data!.missedMinutes, 15);
        },
      );

      test('missedMinutes sums every zero-adherence day (0/60 over 3 days '
          '= 180)', () async {
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_zero_$i',
              studentId: 'student-1',
              date: DateTime.now().subtract(Duration(days: i + 1)),
              plannedMinutes: 60,
              actualMinutes: 0,
              adherenceScore: 0.0,
            ),
          );
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 180);
      });

      test('missedMinutes sums a low streak ending yesterday '
          '(#351 canonical anchor, no record today)', () async {
        for (var i = 1; i <= 2; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_yday_$i',
              studentId: 'student-1',
              date: DateTime.now().subtract(Duration(days: i)),
              plannedMinutes: 60,
              actualMinutes: 50,
              adherenceScore: 0.3,
            ),
          );
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 20);
      });

      test('missedMinutes follows the injected clock (#1736)',
          () async {
        // Pinned far from the wall clock, on both sides of midnight and
        // across the late-March DST change.
        for (final (id, day) in [('a', 28), ('b', 29)]) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: id,
              studentId: 'student-1',
              date: DateTime(2020, 3, day),
              plannedMinutes: 60,
              actualMinutes: 50,
              adherenceScore: 0.3,
            ),
          );
        }
        for (final (now, missed) in [
          (DateTime(2020, 3, 29, 23, 59), 10),
          (DateTime(2020, 3, 30, 0, 1), 20),
        ]) {
          adherenceRepo.now = () => now;
          final pinned = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FakePlanService(adherenceRepo: adherenceRepo),
            clock: _FixedClock(now),
          );
          final result = await pinned.checkAdherence('student-1');
          expect(result.data!.missedMinutes, missed, reason: '$now');
        }
      });

      test('missedMinutes uses each affected day\'s own target, including '
          'rest days at zero', () async {
        // (planned, actual) per day going back: 60/55, 0/0, 30/10.
        // The 0/0 day is still a low day for the walk but contributes no
        // shortfall; missed must include only 5 + 0 + 20.
        const days = [(60, 55), (0, 0), (30, 10)];
        for (var i = 0; i < days.length; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_varied_$i',
              studentId: 'student-1',
              date: DateTime.now().subtract(Duration(days: i + 1)),
              plannedMinutes: days[i].$1,
              actualMinutes: days[i].$2,
              adherenceScore: 0.3,
            ),
          );
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 25);
      });

      test(
        'a rest day bridges the low run and its missed minutes (#3372)',
        () async {
          final now = DateTime.now();
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now.subtract(const Duration(days: 2)),
                dayNumber: 2,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 0,
                targetMinutes: 0,
                isRestDay: true,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 0,
              totalMinutes: 0,
              newTopics: 0,
              reviewTopics: 0,
              estimatedCoverage: 0.0,
              focusAreas: [],
            ),
            recommendations: [],
          );
          // Low yesterday and three days ago; the rest day in between has
          // no record, so without rest data the run stops at one day. Today
          for (final offset in [1, 3]) {
          // is still accumulating sessions and never counts (#2303).
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_rest_bridge_$offset',
                studentId: 'student-1',
                date: now.subtract(Duration(days: offset)),
                plannedMinutes: 60,
                actualMinutes: 50,
                adherenceScore: 0.3,
              ),
            );
          }

          final result = await adapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(result.data!.consecutiveLowDays, 2);
          expect(
            result.data!.missedMinutes,
            20,
            reason: 'both low days are summed across the rest day',
          );
        },
      );

      test(
        'a partial low today neither extends the low run nor regenerates '
        '(#2303)',
        () async {
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: now,
            dailyPlans: const [],
            summary: PlanSummary(
              totalQuestions: 0,
              totalMinutes: 0,
              newTopics: 0,
              reviewTopics: 0,
              estimatedCoverage: 0.0,
              focusAreas: [],
            ),
            recommendations: [],
          );
          // Two finished low days plus one partial low session today.
          for (var offset = 1; offset <= 2; offset++) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_finished_$offset',
                studentId: 'student-1',
                date: today.subtract(Duration(days: offset)),
                plannedMinutes: 60,
                actualMinutes: 10,
                adherenceScore: 0.2,
              ),
            );
          }
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_partial_today',
              studentId: 'student-1',
              date: today,
              plannedMinutes: 60,
              actualMinutes: 5,
              adherenceScore: 0.2,
            ),
          );

          final result = await adapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(
            result.data!.consecutiveLowDays,
            2,
            reason: 'the partial today never extends the run',
          );
          expect(
            result.data!.requiresRegeneration,
            false,
            reason: 'two finished low days stay below the 3-day threshold',
          );
          expect(
            result.data!.missedMinutes,
            100,
            reason: 'both finished low days sum their own shortfall; the '
                'partial today is outside the window',
          );
        },
      );

      test('missedMinutes falls back to per-day plan targets when records '
          'carry no planned minutes', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            for (var i = 0; i < 3; i++)
              DailyPlan(
                date: now.subtract(Duration(days: i + 1)),
                dayNumber: i + 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: 60,
              ),
          ],
          summary: PlanSummary(
            totalQuestions: 30,
            totalMinutes: 180,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        );
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_plan_$i',
              studentId: 'student-1',
              date: now.subtract(Duration(days: i + 1)),
              plannedMinutes: 0,
              actualMinutes: 55,
              adherenceScore: 0.3,
            ),
          );
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 15);
      });

      test('missedMinutes counts only complete days, not a partial today '
          '(#2303)', () async {
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_partial_today',
            studentId: 'student-1',
            date: DateTime.now(),
            plannedMinutes: 60,
            actualMinutes: 10,
            adherenceScore: 0.2,
          ),
        );
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_partial_yesterday',
            studentId: 'student-1',
            date: DateTime.now().subtract(const Duration(days: 1)),
            plannedMinutes: 60,
            actualMinutes: 50,
            adherenceScore: 0.2,
          ),
        );

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        // The fake streak counter counts raw low rows (2), but the missed
        // window must mirror the complete-day walk: only yesterday is over.
        expect(result.data!.consecutiveLowDays, 2);
        expect(result.data!.missedMinutes, 10);
      });

      test('returns failure when adherence repository init fails', () async {
        adherenceRepo.failOnInit = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isFailure, true);
      });

      test('propagates failure when consecutive low-days read fails '
          '(#979 failure-as-empty)', () async {
        adherenceRepo.failOnLowDays = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isFailure, true);
        expect(result.error, 'low days read failed');
      });

      test('propagates failure when average adherence read fails '
          '(#979 failure-as-empty)', () async {
        adherenceRepo.failOnGetAverage = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isFailure, true);
        expect(result.error, 'adherence avg read failed');
      });

      test('propagates failure when missed-minutes record read fails '
          '(#979 failure-as-empty)', () async {
        final now = DateTime.now();
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_rec_$i',
              studentId: 'student-1',
              date: DateTime(now.year, now.month, now.day - i, 12),
              plannedMinutes: 60,
              actualMinutes: 55,
              adherenceScore: 0.3,
            ),
          );
        }
        adherenceRepo.failOnGetByStudent = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isFailure, true);
        expect(result.error, 'adherence read failed');
      });

      test('succeeds on recorded targets when auxiliary plan load '
          'fails (#964 spirit)', () async {
        final now = DateTime.now();
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_aux_$i',
              studentId: 'student-1',
              date: DateTime(now.year, now.month, now.day - i - 1, 12),
              plannedMinutes: 60,
              actualMinutes: 55,
              adherenceScore: 0.3,
            ),
          );
        }
        planRepo.failOnLoadPlan = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 15);
      });

      test('propagates failure when missed-minutes computation throws '
          '(#979 failure-as-empty)', () async {
        final now = DateTime.now();
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_throw_$i',
              studentId: 'student-1',
              date: DateTime(now.year, now.month, now.day - i, 12),
              plannedMinutes: 60,
              actualMinutes: 55,
              adherenceScore: 0.3,
            ),
          );
        }
        planRepo.throwOnLoadPlan = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isFailure, true);
        expect(result.error, contains('plan load exploded'));
      });

      test('succeeds when unused plan repository cannot open (#964)', () async {
        planRepo.failOnInit = true;
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_964',
            studentId: 'student-1',
            date: DateTime.now(),
            adherenceScore: 0.9,
          ),
        );

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 0);
        expect(planRepo.initCallCount, 0);
      });

      test('AbsenceDeviation reports unknown adherence, never 0% or 100% (#1057/#3774)', () {
        const absence = AbsenceDeviation(daysSinceLastActivity: 5);

        expect(absence.averageAdherence, isNull);
        expect(absence.consecutiveLowDays, 0);
        expect(absence.daysSinceLastActivity, 5);
      });

      test('breaks consecutive count on high adherence day', () async {
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_high',
            studentId: 'student-1',
            date: DateTime.now(),
            adherenceScore: 0.9,
          ),
        );
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_low',
            studentId: 'student-1',
            date: DateTime.now().subtract(const Duration(days: 1)),
            adherenceScore: 0.3,
          ),
        );

        final result = await adapter.checkAdherence('student-1');

        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.requiresRegeneration, false);
      });

      test(
        'returns localized Spanish regenerate message when es l10n is supplied',
        () async {
          final esL10n = lookupAppLocalizations(const Locale('es'));
          final localizedAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FakePlanService(adherenceRepo: adherenceRepo),
            l10n: esL10n,
          );
          for (var i = 0; i < 3; i++) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_es_low_$i',
                studentId: 'student-1',
                date: DateTime.now().subtract(Duration(days: i + 1)),
                adherenceScore: 0.3,
              ),
            );
          }

          final result = await localizedAdapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(result.data!.message, esL10n.adherenceLowDaysRegenerate(3));
          expect(result.data!.message, contains('días consecutivos'));
        },
      );

      test(
        'returns localized Spanish escalation message when es l10n is supplied',
        () async {
          final esL10n = lookupAppLocalizations(const Locale('es'));
          final localizedAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FakePlanService(adherenceRepo: adherenceRepo),
            l10n: esL10n,
          );
          for (var i = 0; i < 7; i++) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_es_vlow_$i',
                studentId: 'student-1',
                date: DateTime.now().subtract(Duration(days: i + 1)),
                adherenceScore: 0.2,
              ),
            );
          }

          final result = await localizedAdapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(result.data!.message, esL10n.adherenceLowDaysAdjust(7));
          expect(result.data!.message, contains('días consecutivos'));
        },
      );

      test(
        'updateLocalization switches subsequent messages to the new locale',
        () async {
          for (var i = 0; i < 3; i++) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: 'adh_switch_$i',
                studentId: 'student-1',
                date: DateTime.now().subtract(Duration(days: i + 1)),
                adherenceScore: 0.3,
              ),
            );
          }

          final before = await adapter.checkAdherence('student-1');
          expect(
            before.data!.message,
            contains('consecutive days of low adherence'),
          );

          adapter.updateLocalization(
            lookupAppLocalizations(const Locale('es')),
          );

          final after = await adapter.checkAdherence('student-1');
          expect(
            after.data!.message,
            lookupAppLocalizations(const Locale('es'))
                .adherenceLowDaysRegenerate(3),
          );
          expect(after.data!.message, contains('días consecutivos'));
        },
      );

      test(
        'returns AbsenceDeviation when last activity was 10 days ago',
        () async {
          final box = await Hive.openBox(HiveBoxNames.studentId);
          addTearDown(() => box.delete('lastActivityAt'));
          await box.put(
            'lastActivityAt',
            DateTime.now().subtract(const Duration(days: 10)).toIso8601String(),
          );
          // High adherence records exist, but the absence branch must not read
          // them: its adherence value is unknown, never a measured 0% (#3774).
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_high',
              studentId: 'student-1',
              date: DateTime.now().subtract(const Duration(days: 11)),
              adherenceScore: 0.9,
            ),
          );

          final studentIdService = StudentIdService();
          final absenceAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FakePlanService(adherenceRepo: adherenceRepo),
            studentIdService: studentIdService,
          );

          final result = await absenceAdapter.checkAdherence('student-1');

          expect(result.isSuccess, true);
          expect(result.data, isA<AbsenceDeviation>());
          final absence = result.data! as AbsenceDeviation;
          expect(absence.daysSinceLastActivity, 10);
          expect(absence.averageAdherence, isNull);
          expect(adherenceRepo.averageAdherenceCallCount, 0);
          expect(absence.consecutiveLowDays, 0);
          expect(absence.requiresRegeneration, true);
          expect(absence.requiresEscalation, true);
          expect(absence.message, contains('10 days'));
        },
      );

      test('does not report absence when last activity is today', () async {
        final box = await Hive.openBox(HiveBoxNames.studentId);
        addTearDown(() => box.delete('lastActivityAt'));
        await box.put('lastActivityAt', DateTime.now().toIso8601String());

        final studentIdService = StudentIdService();
        final absenceAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: _FakePlanService(adherenceRepo: adherenceRepo),
          studentIdService: studentIdService,
        );

        final result = await absenceAdapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data, isNot(isA<AbsenceDeviation>()));
        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.requiresRegeneration, false);
      });
    });

    group('recordActivity', () {
      test('records activity with minutes only (focus/tutor style)', () async {
        await adapter.recordActivity(studentId: 'student-1', actualMinutes: 25);

        final all = await adherenceRepo.getByStudent('student-1');
        expect(all.data, hasLength(1));
        expect(all.data!.first.actualMinutes, 25);
        expect(all.data!.first.actualQuestions, 0);
      });

      test('records activity with questions (practice style)', () async {
        await adapter.recordActivity(
          studentId: 'student-1',
          actualQuestions: 15,
          actualMinutes: 45,
        );

        final all = await adherenceRepo.getByStudent('student-1');
        expect(all.data, hasLength(1));
        expect(all.data!.first.actualQuestions, 15);
        expect(all.data!.first.actualMinutes, 45);
      });

      test('records zero questions by default', () async {
        await adapter.recordActivity(studentId: 'student-1', actualMinutes: 30);

        final all = await adherenceRepo.getByStudent('student-1');
        expect(all.data!.first.actualQuestions, 0);
      });

      test(
        'propagates failure when plan service recordDailyAdherence fails',
        () async {
          final failingAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FailingPlanService(),
          );

          final result = await failingAdapter.recordActivity(
            studentId: 'student-1',
            actualMinutes: 25,
          );

          expect(result.isFailure, true);
          expect(result.error, 'adherence write failed');
        },
      );

      test(
        'does not persist adherence row when recordDailyAdherence fails',
        () async {
          final failingAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FailingPlanService(),
          );
          await failingAdapter.recordActivity(
            studentId: 'student-1',
            actualMinutes: 25,
          );

          final all = await adherenceRepo.getByStudent('student-1');
          expect(all.data, isEmpty);
        },
      );
    });

    group('suggestRegeneration', () {
      // Records [scores] on consecutive finished days and returns the
      // daily target the plan service actually generated with, so the
      // adjustment factor chosen from the average is observable.
      Future<double?> adjustedMinutesForScores(List<double> scores) async {
        final repo = _FakePlanAdherenceRepository();
        for (var i = 0; i < scores.length; i++) {
          await repo.create(
            PlanAdherenceModel(
              id: 'adj_$i',
              studentId: 'student-1',
              date: DateTime.now().subtract(Duration(days: i + 1)),
              adherenceScore: scores[i],
            ),
          );
        }
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.5,
            focusAreas: const [],
          ),
          recommendations: const [],
          planDurationDays: 7,
          targetMinutesPerDay: 60.0,
          targetQuestionsPerDay: 15,
        );
        final recordingService = _RecordingPlanService();
        final recordingAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: repo,
          planRepository: planRepo,
          planService: recordingService,
        );
        final result = await recordingAdapter.suggestRegeneration(
          studentId: 'student-1',
        );
        expect(result.isSuccess, isTrue);
        return recordingService.minutesAtGenerate;
      }

      test(
        'returns failure when no mastery data exists for plan generation',
        () async {
          final result = await adapter.suggestRegeneration(
            studentId: 'student-1',
          );
          expect(result.isFailure, true);
        },
      );

      test('returns failure even when existing plan exists due to empty mastery data', () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.5,
            focusAreas: [],
          ),
          recommendations: [],
          planDurationDays: 7,
          targetMinutesPerDay: 60.0,
          targetQuestionsPerDay: 15,
        );

        final result = await adapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 0.8,
        );
        expect(result.isFailure, true);
      });

      test('aborts when plan read fails, without generating (#1054)', () async {
        final recordingService = _RecordingPlanService();
        final failingAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: _FailingPlanRepository(),
          planService: recordingService,
        );

        final result = await failingAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 0.8,
        );

        expect(result.isFailure, true);
        expect(result.error, 'plan load failed');
        expect(recordingService.generateCallCount, 0);
      });

      test(
        'average adherence read failure keeps plan targets unchanged (#521)',
        () async {
          // A record is required for the average read to be reached: with
          // no records the factor is neutral (see #2395 tests below).
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_avg_fail',
              studentId: 'student-1',
              date: DateTime.now(),
              adherenceScore: 0.4,
            ),
          );
          adherenceRepo.failOnGetAverage = true;
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: DateTime.now(),
            dailyPlans: const [],
            summary: PlanSummary(
              totalQuestions: 50,
              totalMinutes: 300,
              newTopics: 5,
              reviewTopics: 3,
              estimatedCoverage: 0.5,
              focusAreas: const [],
            ),
            recommendations: const [],
            planDurationDays: 7,
            targetMinutesPerDay: 60.0,
            targetQuestionsPerDay: 15,
          );
          final recordingService = _RecordingPlanService();
          final adapterWithFailingAverage = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: recordingService,
          );

          final result = await adapterWithFailingAverage.suggestRegeneration(
            studentId: 'student-1',
          );

          // Unknown adherence is not zero adherence: no adjustment (1.0)
          // instead of the 0.7 low-adherence floor, so targets do not shrink.
          expect(result.isSuccess, true);
          expect(recordingService.generateCallCount, 1);
          expect(recordingService.minutesAtGenerate, 60.0);
          expect(recordingService.questionsAtGenerate, 15);
        },
      );

      test('zero adherence gets the strongest cut, never a milder one '
          'than near-zero adherence (#2395)', () async {
        // (0.0 + 0.3) and (0.1 + 0.3) both clamp to the 0.5 floor:
        // 0.5 * 60 = 30, not the old 0.7 outlier (42) for exactly 0.
        expect(await adjustedMinutesForScores([0.0]), 30.0);
        expect(await adjustedMinutesForScores([0.1]), 30.0);
      });

      test('no adherence data is neutral instead of a cut (#2395)', () async {
        // No records is not zero adherence: keep the plan as-is.
        expect(await adjustedMinutesForScores([]), 60.0);
      });

      test('adjustment factor stays monotonic across the score range '
          '(#2395)', () async {
        expect(await adjustedMinutesForScores([0.5]), 48.0); // 0.8 * 60
        expect(await adjustedMinutesForScores([1.0]), 60.0); // clamped to 1.0
      });

      test('aborts when adherence records read fails (#2395)', () async {
        adherenceRepo.failOnGetByStudent = true;
        final recordingService = _RecordingPlanService();
        final failingAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: recordingService,
        );

        final result = await failingAdapter.suggestRegeneration(
          studentId: 'student-1',
        );

        expect(result.isFailure, true);
        expect(result.error, 'adherence read failed');
        expect(recordingService.generateCallCount, 0);
      });

      test(
        'restores service config after successful generation (#1054)',
        () async {
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: DateTime.now(),
            dailyPlans: const [],
            summary: PlanSummary(
              totalQuestions: 50,
              totalMinutes: 300,
              newTopics: 5,
              reviewTopics: 3,
              estimatedCoverage: 0.5,
              focusAreas: const [],
            ),
            recommendations: const [],
            planDurationDays: 7,
            targetMinutesPerDay: 60.0,
            targetQuestionsPerDay: 15,
          );
          final recordingService = _RecordingPlanService();
          final previousConfig = recordingService.config;
          final recordingAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: recordingService,
          );

          final result = await recordingAdapter.suggestRegeneration(
            studentId: 'student-1',
            adjustmentFactor: 0.5,
          );

          expect(result.isSuccess, true);
          // Adjusted config (60 * 0.5) was used during generation...
          expect(recordingService.minutesAtGenerate, 30.0);
          // ...but the service config is restored afterwards.
          expect(identical(recordingService.config, previousConfig), isTrue);
          expect(
            recordingService.config.targetMinutesPerDay,
            previousConfig.targetMinutesPerDay,
          );
          expect(planRepo.initCallCount, greaterThan(0));
        },
      );

      test('restores service config after failed generation (#1054)', () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 50,
            totalMinutes: 300,
            newTopics: 5,
            reviewTopics: 3,
            estimatedCoverage: 0.5,
            focusAreas: const [],
          ),
          recommendations: const [],
          planDurationDays: 7,
          targetMinutesPerDay: 60.0,
          targetQuestionsPerDay: 15,
        );
        final recordingService = _RecordingPlanService()..failGenerate = true;
        final previousConfig = recordingService.config;
        final recordingAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: recordingService,
        );

        final result = await recordingAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 0.5,
        );

        expect(result.isFailure, true);
        expect(recordingService.minutesAtGenerate, 30.0);
        expect(identical(recordingService.config, previousConfig), isTrue);
      });

      test('regeneration preserves syllabus goals, name, end date and rest '
          'days (#2548)', () async {
        final today = DateTime.now().dateOnly;
        final start = DateTime(today.year, today.month, today.day - 9);
        final end = DateTime(today.year, today.month, today.day + 20);
        const goal = SyllabusGoal(
          subjectId: 'subject-1',
          subjectTitle: 'Algebra',
          targetDays: 30,
          targetHoursPerDay: 1,
        );
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          name: 'Algebra mastery',
          generatedAt: start,
          dailyPlans: [
            for (var i = 0; i < 30; i++)
              _planDay(
                addCalendarDays(start, i),
                i + 1,
                isRestDay: (i + 1) % 7 == 0,
              ),
          ],
          summary: _summary(),
          recommendations: const [],
          planDurationDays: 30,
          targetMinutesPerDay: 60.0,
          targetQuestionsPerDay: 15,
          metadata: {
            'syllabus_goals': [goal.toJson()],
            'lastRedistributionDate': '2026-12-01T00:00:00.000',
          },
        );
        final service = _RegenerationPlanService();
        final regenerationAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: service,
        );

        final result = await regenerationAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 1.0,
        );

        expect(result.isSuccess, true);
        expect(service.syllabusGenerateCallCount, 1);
        expect(service.generateCallCount, 0);
        expect(service.goalsAtGenerate!.single.subjectId, 'subject-1');
        // 21 days remain: today through the original end date.
        expect(service.configAtGenerate!.planDurationDays, 21);
        expect(result.data!.planId, 'student-1');
        expect(result.data!.name, 'Algebra mastery');
        expect(result.data!.syllabusGoals, hasLength(1));
        expect(result.data!.dailyPlans.last.date.dateOnly, end,
            reason: 'regeneration must not move the plan end date');
        expect(
          result.data!.dailyPlans
              .where((d) => d.isRestDay)
              .map((d) => d.dayNumber),
          [7, 14, 21],
        );
        expect(
          result.data!.metadata!['lastRedistributionDate'],
          '2026-12-01T00:00:00.000',
        );
      });

      test('regeneration keeps a plan without rest days rest-free (#2548)',
          () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: [
            for (var i = 0; i < 7; i++)
              _planDay(addCalendarDays(DateTime.now(), i), i + 1),
          ],
          summary: _summary(),
          recommendations: const [],
          planDurationDays: 7,
          targetMinutesPerDay: 30.0,
          targetQuestionsPerDay: 5,
        );
        final service = _RegenerationPlanService();
        final regenerationAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: service,
        );

        final result = await regenerationAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 1.0,
        );

        expect(result.isSuccess, true);
        expect(service.generateCallCount, 1);
        expect(service.configAtGenerate!.includeRestDays, isFalse);
        expect(result.data!.dailyPlans.where((d) => d.isRestDay), isEmpty);
        expect(result.data!.planId, 'student-1');
      });

      test('regeneration reuses rest-day settings stored in metadata (#2548)',
          () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: [
            for (var i = 0; i < 7; i++)
              _planDay(addCalendarDays(DateTime.now(), i), i + 1),
          ],
          summary: _summary(),
          recommendations: const [],
          planDurationDays: 7,
          targetMinutesPerDay: 30.0,
          targetQuestionsPerDay: 5,
          metadata: {
            'include_rest_days': true,
            'rest_day_frequency': 3,
          },
        );
        final service = _RegenerationPlanService();
        final regenerationAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: service,
        );

        await regenerationAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 1.0,
        );

        expect(service.configAtGenerate!.includeRestDays, isTrue);
        expect(service.configAtGenerate!.restDayFrequency, 3);
      });
      test('overlapping regenerations each use their own config (#2305)',
          () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: const [],
          summary: PlanSummary(
            totalQuestions: 50, totalMinutes: 300, newTopics: 5,
            reviewTopics: 3, estimatedCoverage: 0.5, focusAreas: const [],
          ),
          recommendations: const [],
          planDurationDays: 7,
          targetMinutesPerDay: 60.0,
          targetQuestionsPerDay: 15,
        );
        final gatedService = _GatedPlanService();
        final originalConfig = gatedService.config;
        final gatedAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: gatedService,
        );

        final first = gatedAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 0.5,
        );
        await _pumpUntil(() => gatedService.gates.length == 1);
        final second = gatedAdapter.suggestRegeneration(
          studentId: 'student-1',
          adjustmentFactor: 0.8,
        );
        await _pumpUntil(() => gatedService.gates.length >= 2);
        expect(gatedService.gates.length, 1,
            reason: 'the second regeneration must wait for the first, '
                'because both share one service config');

        gatedService.gates[0].complete();
        await first;
        await _pumpUntil(() => gatedService.gates.length == 2);
        gatedService.gates[1].complete();
        await second;

        // Each run read its own adjusted target (60*0.5, then 60*0.8),
        // never the other run's value.
        expect(gatedService.minutesAtGate, [30.0, 48.0]);
        expect(gatedService.config, same(originalConfig));
      });
    });

    group('getAdherenceReport', () {
      test('returns empty report when no data exists', () async {
        final result = await adapter.getAdherenceReport('student-1');

        expect(result.isSuccess, true);
        expect(result.data!['totalDays'], 0);
        expect(result.data!['averageAdherence'], 0.0);
        expect(result.data!['lowAdherenceDays'], 0);
      });

      test('returns accurate report from stored data', () async {
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_r1',
            studentId: 'student-1',
            date: DateTime.now(),
            adherenceScore: 0.8,
          ),
        );
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_r2',
            studentId: 'student-1',
            date: DateTime.now().subtract(const Duration(days: 1)),
            adherenceScore: 0.3,
          ),
        );

        final result = await adapter.getAdherenceReport('student-1');

        expect(result.isSuccess, true);
        expect(result.data!['totalDays'], 2);
        expect(result.data!['lowAdherenceDays'], 1);
        expect(
          (result.data!['averageAdherence'] as double),
          closeTo(0.55, 0.01),
        );
      });

      test(
        'counts several sessions on one calendar day once (#1338)',
        () async {
          final today = DateTime.now();
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_s1',
              studentId: 'student-1',
              date: today,
              adherenceScore: 0.2,
            ),
          );
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_s2',
              studentId: 'student-1',
              date: today,
              adherenceScore: 0.4,
            ),
          );
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'adh_s3',
              studentId: 'student-1',
              date: DateTime.now().subtract(const Duration(days: 1)),
              adherenceScore: 0.8,
            ),
          );

          final result = await adapter.getAdherenceReport('student-1');

          expect(result.isSuccess, true);
          // Two records today (mean 0.3) and one yesterday (0.8): two days.
          expect(result.data!['totalDays'], 2);
          expect(
            result.data!['lowAdherenceDays'],
            1,
            reason: 'the two low sessions today are one low day',
          );
          expect(
            (result.data!['averageAdherence'] as double),
            closeTo((0.3 + 0.8) / 2, 0.001),
          );
        },
      );

      test(
        'agrees with getConsecutiveLowAdherenceDays on the same fixture',
        () async {
          final today = DateTime.now();
          for (final (id, dayOffset, score) in [
            ('a1', 0, 0.1),
            ('a2', 0, 0.3),
            ('b1', 1, 0.2),
            ('b2', 1, 0.4),
          ]) {
            await adherenceRepo.create(
              PlanAdherenceModel(
                id: id,
                studentId: 'student-1',
                date: today.subtract(Duration(days: dayOffset)),
                adherenceScore: score,
              ),
            );
          }

          final report = await adapter.getAdherenceReport('student-1');
          final streak = await adherenceRepo.getConsecutiveLowAdherenceDays(
            'student-1',
          );

          expect(report.isSuccess, true);
          expect(streak.isSuccess, true);
          expect(report.data!['totalDays'], 2);
          expect(report.data!['lowAdherenceDays'], 2);
          expect(
            streak.data,
            2,
            reason: 'both days are low, and each day counts once',
          );
        },
      );

      test('returns failure when the adherence read fails (#1338)', () async {
        adherenceRepo.failOnGetByStudent = true;

        final result = await adapter.getAdherenceReport('student-1');

        expect(result.isFailure, true);
        expect(result.error, 'adherence read failed');
      });

      test('returns failure when the weekly read fails (#1338)', () async {
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'adh_w1',
            studentId: 'student-1',
            date: DateTime.now(),
            adherenceScore: 0.8,
          ),
        );
        adherenceRepo.failOnGetWeekly = true;

        final result = await adapter.getAdherenceReport('student-1');

        expect(result.isFailure, true);
        expect(result.error, 'weekly adherence read failed');
      });
    });

    group('getDailyAdherenceFeedback', () {
      test('returns null when no plan exists', () async {
        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('returns null when plan has no daily plans for today', () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 0,
            newTopics: 0,
            reviewTopics: 0,
            estimatedCoverage: 0.0,
            focusAreas: [],
          ),
          recommendations: [],
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test(
        'returns null when planned minutes and questions are both zero',
        () async {
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: DateTime.now(),
            dailyPlans: [
              DailyPlan(
                date: DateTime.now(),
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 0,
                targetMinutes: 0,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 0,
              totalMinutes: 0,
              newTopics: 0,
              reviewTopics: 0,
              estimatedCoverage: 0.0,
              focusAreas: [],
            ),
            recommendations: [],
          );

          final result = await adapter.getDailyAdherenceFeedback('student-1');
          expect(result.isSuccess, isTrue);
          expect(result.data, isNull);
        },
      );

      test(
        'minutes-only target day with no activity classifies as low',
        () async {
          final now = DateTime.now();
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 0,
                targetMinutes: 45,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 0,
              totalMinutes: 45,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.1,
              focusAreas: [],
            ),
            recommendations: [],
          );

          final result = await adapter.getDailyAdherenceFeedback('student-1');
          expect(result.isSuccess, isTrue);
          expect(result.data, isNotNull);
          expect(result.data, contains('redistributing'));
        },
      );

      test(
        'questions-only target day with no activity classifies as low',
        () async {
          final now = DateTime.now();
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: 0,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: 0,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.1,
              focusAreas: [],
            ),
            recommendations: [],
          );

          final result = await adapter.getDailyAdherenceFeedback('student-1');
          expect(result.isSuccess, isTrue);
          expect(result.data, isNotNull);
          expect(result.data, contains('redistributing'));
        },
      );

      test('minutes-only target renormalizes the ratio instead of assuming full questions credit', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: now,
              dayNumber: 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 0,
              targetMinutes: 45,
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 0,
            totalMinutes: 45,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        );
        // 30/45 = 0.667 -> partial; the old 60/40 blend scored 0.8 and
        // returned null because the unplanned questions dimension counted 1.0.
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'fb_minutes_only',
            studentId: 'student-1',
            date: now.dateOnly,
            plannedMinutes: 45,
            actualMinutes: 30,
            plannedQuestions: 0,
            actualQuestions: 0,
            adherenceScore: 0.667,
          ),
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('catch up'));
      });

      test('returns low adherence feedback when ratio < 0.3', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: now,
              dayNumber: 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 60,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 10 min -> raio = 10/60 = 0.167 < 0.3
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'fb_low',
            studentId: 'student-1',
            date: now.dateOnly,
            plannedMinutes: 60,
            actualMinutes: 10,
            plannedQuestions: 10,
            actualQuestions: 2,
            adherenceScore: 0.17,
          ),
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('10 min today vs 60 min planned'));
        expect(result.data, contains('redistributing'));
      });

      test(
        'returns localized Spanish feedback when es l10n is supplied',
        () async {
          final esL10n = lookupAppLocalizations(const Locale('es'));
          final localizedAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: adherenceRepo,
            planRepository: planRepo,
            planService: _FakePlanService(adherenceRepo: adherenceRepo),
            l10n: esL10n,
          );
          final now = DateTime.now();
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: 60,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: 60,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.1,
              focusAreas: [],
            ),
            recommendations: [],
          );
          // actual = 10 min -> ratio = 10/60 = 0.167 < 0.3
          await adherenceRepo.create(
            PlanAdherenceModel(
              id: 'fb_es_low',
              studentId: 'student-1',
              date: now.dateOnly,
              plannedMinutes: 60,
              actualMinutes: 10,
              plannedQuestions: 10,
              actualQuestions: 2,
              adherenceScore: 0.17,
            ),
          );

          final result = await localizedAdapter.getDailyAdherenceFeedback(
            'student-1',
          );

          expect(result.isSuccess, isTrue);
          expect(result.data, esL10n.adherenceLowToday(10, 60));
        },
      );

      test('returns partial adherence feedback when ratio < 0.7', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: now,
              dayNumber: 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 60,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 30 min -> ratio = 30/60 = 0.5 < 0.7
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'fb_part',
            studentId: 'student-1',
            date: now.dateOnly,
            plannedMinutes: 60,
            actualMinutes: 30,
            plannedQuestions: 10,
            actualQuestions: 5,
            adherenceScore: 0.5,
          ),
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('30 min today vs 60 min planned'));
        expect(result.data, contains('catch up'));
      });

      test('returns exceeded feedback when ratio > 1.2', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: now,
              dayNumber: 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 60,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 90 min -> ratio = 90/60 = 1.5 > 1.2
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'fb_exc',
            studentId: 'student-1',
            date: now.dateOnly,
            plannedMinutes: 60,
            actualMinutes: 90,
            plannedQuestions: 10,
            actualQuestions: 15,
            adherenceScore: 1.5,
          ),
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('Great work'));
        expect(result.data, contains('90 min vs 60 min'));
      });

      test('returns null when ratio is within normal range', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            DailyPlan(
              date: now,
              dayNumber: 1,
              priorityTopics: [],
              reviewQuestionIds: [],
              stretchGoalQuestionIds: [],
              targetQuestions: 10,
              targetMinutes: 60,
            ),
          ],
          summary: PlanSummary(
            totalQuestions: 10,
            totalMinutes: 60,
            newTopics: 1,
            reviewTopics: 0,
            estimatedCoverage: 0.1,
            focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 45 min -> ratio = 45/60 = 0.75 which is between 0.7 and 1.2
        await adherenceRepo.create(
          PlanAdherenceModel(
            id: 'fb_norm',
            studentId: 'student-1',
            date: now.dateOnly,
            plannedMinutes: 60,
            actualMinutes: 45,
            plannedQuestions: 10,
            actualQuestions: 8,
            adherenceScore: 0.75,
          ),
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('propagates failure when planRepository loadPlan fails', () async {
        final failingPlanRepo = _FailingPlanRepository();
        final failingAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: failingPlanRepo,
          planService: _FakePlanService(adherenceRepo: adherenceRepo),
        );
        final result = await failingAdapter.getDailyAdherenceFeedback(
          'student-1',
        );
        expect(result.isFailure, isTrue);
      });

      test(
        'propagates failure when adherenceRepository getByStudent fails',
        () async {
          final failingAdherenceRepo = _FailingAdherenceRepository();
          final now = DateTime.now();
          final planRepoWithPlan = _FakePlanRepository()
            ..storedPlan = PersonalLearningPlan(
              studentId: 'student-1',
              generatedAt: now,
              dailyPlans: [
                DailyPlan(
                  date: now,
                  dayNumber: 1,
                  priorityTopics: [],
                  reviewQuestionIds: [],
                  stretchGoalQuestionIds: [],
                  targetQuestions: 10,
                  targetMinutes: 60,
                ),
              ],
              summary: PlanSummary(
                totalQuestions: 10,
                totalMinutes: 60,
                newTopics: 1,
                reviewTopics: 0,
                estimatedCoverage: 0.1,
                focusAreas: [],
              ),
              recommendations: [],
            );
          final failingAdapter = PlanAdherenceOrchestrator(
            adherenceRepository: failingAdherenceRepo,
            planRepository: planRepoWithPlan,
            planService: _FakePlanService(
              adherenceRepo: _FakePlanAdherenceRepository(),
            ),
          );
          final result = await failingAdapter.getDailyAdherenceFeedback(
            'student-1',
          );
          expect(result.isFailure, isTrue);
        },
      );

      test(
        'succeeds with null when plan exists but no adherence data',
        () async {
          final now = DateTime.now();
          planRepo.storedPlan = PersonalLearningPlan(
            studentId: 'student-1',
            generatedAt: now,
            dailyPlans: [
              DailyPlan(
                date: now,
                dayNumber: 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: 60,
              ),
            ],
            summary: PlanSummary(
              totalQuestions: 10,
              totalMinutes: 60,
              newTopics: 1,
              reviewTopics: 0,
              estimatedCoverage: 0.1,
              focusAreas: [],
            ),
            recommendations: [],
          );
          final result = await adapter.getDailyAdherenceFeedback('student-1');
          expect(result.isSuccess, isTrue);
        },
      );
    });
  });
}

class _FailingPlanRepository extends PlanRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
    return Result.failure('plan load failed');
  }
}

class _FailingAdherenceRepository extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(
    String studentId,
  ) async {
    return Result.failure('adherence fetch failed');
  }
}

class _RecordingPlanService extends PersonalLearningPlanService {
  _RecordingPlanService()
    : super(adherenceRepository: _FakePlanAdherenceRepository());

  int generateCallCount = 0;
  double? minutesAtGenerate;
  int? questionsAtGenerate;
  bool failGenerate = false;

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    generateCallCount++;
    minutesAtGenerate = config.targetMinutesPerDay;
    questionsAtGenerate = config.targetQuestionsPerDay;
    if (failGenerate) return Result.failure('generation failed');
    return Result.success(
      PersonalLearningPlan(
        studentId: studentId,
        generatedAt: DateTime.now(),
        dailyPlans: const [],
        summary: PlanSummary(
          totalQuestions: 0,
          totalMinutes: 0,
          newTopics: 0,
          reviewTopics: 0,
          estimatedCoverage: 0.0,
          focusAreas: const [],
        ),
        recommendations: const [],
      ),
    );
  }
}

class _GatedPlanService extends PersonalLearningPlanService {
  _GatedPlanService()
      : super(adherenceRepository: _FakePlanAdherenceRepository());

  final List<Completer<void>> gates = [];
  final List<double> minutesAtGate = [];

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    final gate = Completer<void>();
    gates.add(gate);
    await gate.future;
    // Read the shared config only after the await, like _buildPlan does.
    minutesAtGate.add(config.targetMinutesPerDay);
    return Result.success(PersonalLearningPlan(
      studentId: studentId,
      generatedAt: DateTime.now(),
      dailyPlans: const [],
      summary: PlanSummary(
        totalQuestions: 0,
        totalMinutes: 0,
        newTopics: 0,
        reviewTopics: 0,
        estimatedCoverage: 0.0,
        focusAreas: const [],
      ),
      recommendations: const [],
    ));
  }
}

/// Yields to the event loop up to [turns] times, stopping early when
/// [done] is true.
Future<void> _pumpUntil(bool Function() done, {int turns = 20}) async {
  for (var i = 0; i < turns && !done(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _FailingPlanService extends PersonalLearningPlanService {
  _FailingPlanService()
    : super(adherenceRepository: _FakePlanAdherenceRepository());

  @override
  Future<Result<void>> recordDailyAdherence({
    required String studentId,
    required int actualQuestions,
    required int actualMinutes,
    String? planId,
  
  Set<AdherenceDimension>? reportedDimensions,
    }) async {
    return Result.failure('adherence write failed');
  }
}

PlanSummary _summary() => PlanSummary(
      totalQuestions: 0,
      totalMinutes: 0,
      newTopics: 0,
      reviewTopics: 0,
      estimatedCoverage: 0.0,
      focusAreas: const [],
    );

DailyPlan _planDay(DateTime date, int number, {bool isRestDay = false}) =>
    DailyPlan(
      date: date,
      dayNumber: number,
      priorityTopics: const [],
      reviewQuestionIds: const [],
      stretchGoalQuestionIds: const [],
      targetQuestions: isRestDay ? 0 : 5,
      targetMinutes: isRestDay ? 0 : 30,
      isRestDay: isRestDay,
    );

/// Mirrors the real generator's shape without Hive-backed repositories: a
/// plan anchored today, honoring the config's duration and rest days, and
/// carrying the syllabus goals when generated from a syllabus.
class _RegenerationPlanService extends PersonalLearningPlanService {
  _RegenerationPlanService()
      : super(adherenceRepository: _FakePlanAdherenceRepository());

  int generateCallCount = 0;
  int syllabusGenerateCallCount = 0;
  List<SyllabusGoal>? goalsAtGenerate;
  PlanGenerationConfig? configAtGenerate;

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    generateCallCount++;
    configAtGenerate = config;
    return Result.success(_generatedPlan(studentId));
  }

  @override
  Future<Result<PersonalLearningPlan>> generatePlanFromSyllabus({
    required String studentId,
    required List<SyllabusGoal> syllabusGoals,
  }) async {
    syllabusGenerateCallCount++;
    goalsAtGenerate = List.of(syllabusGoals);
    configAtGenerate = config;
    return Result.success(
      _generatedPlan(studentId, syllabusGoals: syllabusGoals),
    );
  }

  PersonalLearningPlan _generatedPlan(
    String studentId, {
    List<SyllabusGoal>? syllabusGoals,
  }) {
    final now = DateTime.now();
    return PersonalLearningPlan(
      studentId: studentId,
      generatedAt: now,
      dailyPlans: [
        for (var day = 1; day <= config.planDurationDays; day++)
          DailyPlan(
            date: addCalendarDays(now, day - 1),
            dayNumber: day,
            priorityTopics: const [],
            reviewQuestionIds: const [],
            stretchGoalQuestionIds: const [],
            targetQuestions: 0,
            targetMinutes: 0,
            isRestDay: config.includeRestDays &&
                day % config.restDayFrequency == 0,
          ),
      ],
      summary: _summary(),
      recommendations: const [],
      planDurationDays: config.planDurationDays,
      targetMinutesPerDay: config.targetMinutesPerDay,
      targetQuestionsPerDay: config.targetQuestionsPerDay,
      metadata: syllabusGoals == null
          ? null
          : {
              'syllabus_goals':
                  syllabusGoals.map((g) => g.toJson()).toList(),
            },
    );
  }
}
