import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/study_utils.dart';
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
  bool failOnInit = false;
  bool failOnGetAverage = false;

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
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    return Result.success(_storage.where((m) => m.studentId == studentId).toList());
  }

  @override
  Future<Result<double>> getAverageAdherence(String studentId) async {
    if (failOnGetAverage) return Result.failure('adherence avg read failed');
    final metrics = _storage.where((m) => m.studentId == studentId).toList();
    if (metrics.isEmpty) return Result.success(0.0);
    return Result.success(metrics.fold<double>(0.0, (s, m) => s + m.adherenceScore) / metrics.length);
  }

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId, {double threshold = lowAdherenceThreshold}) async {
    final metrics = _storage.where((m) => m.studentId == studentId).toList();
    if (metrics.isEmpty) return Result.success(0);
    // Mirror of the real implementation: one mean score per calendar
    // day, walk back from today over adjacent days only.
    final dayTotals = <DateTime, double>{};
    final dayCounts = <DateTime, int>{};
    for (final metric in metrics) {
      final day = metric.date.dateOnly;
      dayTotals[day] = (dayTotals[day] ?? 0.0) + metric.adherenceScore;
      dayCounts[day] = (dayCounts[day] ?? 0) + 1;
    }
    final dayScores = <DateTime, double>{
      for (final day in dayTotals.keys)
        day: dayTotals[day]! / dayCounts[day]!,
    };
    var consecutive = 0;
    var expected = DateTime.now().dateOnly;
    while (true) {
      final score = dayScores[expected];
      if (score == null || score >= threshold) break;
      consecutive++;
      expected = DateTime(expected.year, expected.month, expected.day - 1);
    }
    return Result.success(consecutive);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    return Result.success(_storage.where((m) => m.studentId == studentId).toList());
  }

  @override
  Future<Result<PlanAdherenceModel?>> getToday(String studentId) async {
    return Result.success(null);
  }
}

class _FakePlanRepository extends PlanRepository {
  PersonalLearningPlan? storedPlan;
  bool failOnInit = false;
  int initCallCount = 0;

  @override
  Future<Result<void>> init() async {
    initCallCount++;
    if (failOnInit) throw Exception('plan box cannot open');
    return Result.success(null);
  }

  @override
  Future<Result<PersonalLearningPlan?>> loadPlan(String studentId) async {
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
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_1',
          studentId: 'student-1',
          date: DateTime.now(),
          adherenceScore: 0.9,
        ));
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_2',
          studentId: 'student-1',
          date: DateTime.now().subtract(const Duration(days: 1)),
          adherenceScore: 0.8,
        ));

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.requiresRegeneration, false);
      });

      test('returns regeneration suggestion after 3+ low adherence days', () async {
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_low_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 3);
        expect(result.data!.requiresRegeneration, true);
        expect(result.data!.requiresEscalation, false);
      });

      test('returns escalation after 7+ low adherence days', () async {
        for (var i = 0; i < 7; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_vlow_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.2,
          ));
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 7);
        expect(result.data!.requiresRegeneration, true);
        expect(result.data!.requiresEscalation, true);
      });

      test('missedMinutes is the actual shortfall for partial adherence '
          '(55/60 over 3 low days = 15, not the 60-min daily target)', () async {
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_partial_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            plannedMinutes: 60,
            actualMinutes: 55,
            adherenceScore: 0.3,
          ));
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 3);
        expect(result.data!.missedMinutes, 15);
      });

      test('missedMinutes sums every zero-adherence day (0/60 over 3 days '
          '= 180)', () async {
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_zero_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            plannedMinutes: 60,
            actualMinutes: 0,
            adherenceScore: 0.0,
          ));
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 180);
      });

      test('missedMinutes uses each affected day\'s own target, including '
          'rest days at zero', () async {
        // (planned, actual) per day going back: 60/55, 0/0 (rest), 30/10.
        // A rest day breaks the calendar streak in the real repository, so
        // model it as a planned-0 low *score* day with no shortfall; the
        // fake streak counter counts low rows, and missed must include
        // only 5 + 0 + 20.
        const days = [(60, 55), (0, 0), (30, 10)];
        for (var i = 0; i < days.length; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_varied_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            plannedMinutes: days[i].$1,
            actualMinutes: days[i].$2,
            adherenceScore: 0.3,
          ));
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 25);
      });

      test('missedMinutes falls back to per-day plan targets when records '
          'carry no planned minutes', () async {
        final now = DateTime.now();
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: now,
          dailyPlans: [
            for (var i = 0; i < 3; i++)
              DailyPlan(
                date: now.subtract(Duration(days: i)),
                dayNumber: i + 1,
                priorityTopics: [],
                reviewQuestionIds: [],
                stretchGoalQuestionIds: [],
                targetQuestions: 10,
                targetMinutes: 60,
              ),
          ],
          summary: PlanSummary(
            totalQuestions: 30, totalMinutes: 180, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_plan_$i',
            studentId: 'student-1',
            date: now.subtract(Duration(days: i)),
            plannedMinutes: 0,
            actualMinutes: 55,
            adherenceScore: 0.3,
          ));
        }

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.missedMinutes, 15);
      });

      test('returns failure when adherence repository init fails', () async {
        adherenceRepo.failOnInit = true;

        final result = await adapter.checkAdherence('student-1');

        expect(result.isFailure, true);
      });

      test('succeeds when unused plan repository cannot open (#964)', () async {
        planRepo.failOnInit = true;
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_964',
          studentId: 'student-1',
          date: DateTime.now(),
          adherenceScore: 0.9,
        ));

        final result = await adapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.consecutiveLowDays, 0);
        expect(planRepo.initCallCount, 0);
      });

      test('AbsenceDeviation never reports 100% adherence (#1057)', () {
        const absence = AbsenceDeviation(daysSinceLastActivity: 5);

        expect(absence.averageAdherence, 0.0);
        expect(absence.consecutiveLowDays, 0);
        expect(absence.daysSinceLastActivity, 5);
      });

      test('breaks consecutive count on high adherence day', () async {
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_high',
          studentId: 'student-1',
          date: DateTime.now(),
          adherenceScore: 0.9,
        ));
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_low',
          studentId: 'student-1',
          date: DateTime.now().subtract(const Duration(days: 1)),
          adherenceScore: 0.3,
        ));

        final result = await adapter.checkAdherence('student-1');

        expect(result.data!.consecutiveLowDays, 0);
        expect(result.data!.requiresRegeneration, false);
      });

      test('returns localized Spanish regenerate message when es l10n is supplied', () async {
        final esL10n = lookupAppLocalizations(const Locale('es'));
        final localizedAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: _FakePlanService(adherenceRepo: adherenceRepo),
          l10n: esL10n,
        );
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_es_low_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }

        final result = await localizedAdapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.message, esL10n.adherenceLowDaysRegenerate(3));
        expect(result.data!.message, contains('días consecutivos'));
      });

      test('returns localized Spanish escalation message when es l10n is supplied', () async {
        final esL10n = lookupAppLocalizations(const Locale('es'));
        final localizedAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: adherenceRepo,
          planRepository: planRepo,
          planService: _FakePlanService(adherenceRepo: adherenceRepo),
          l10n: esL10n,
        );
        for (var i = 0; i < 7; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_es_vlow_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.2,
          ));
        }

        final result = await localizedAdapter.checkAdherence('student-1');

        expect(result.isSuccess, true);
        expect(result.data!.message, esL10n.adherenceLowDaysAdjust(7));
        expect(result.data!.message, contains('días consecutivos'));
      });

      test('updateLocalization switches subsequent messages to the new locale', () async {
        for (var i = 0; i < 3; i++) {
          await adherenceRepo.create(PlanAdherenceModel(
            id: 'adh_switch_$i',
            studentId: 'student-1',
            date: DateTime.now().subtract(Duration(days: i)),
            adherenceScore: 0.3,
          ));
        }

        final before = await adapter.checkAdherence('student-1');
        expect(before.data!.message, contains('consecutive days of low adherence'));

        adapter.updateLocalization(lookupAppLocalizations(const Locale('es')));

        final after = await adapter.checkAdherence('student-1');
        expect(after.data!.message,
            lookupAppLocalizations(const Locale('es')).adherenceLowDaysRegenerate(3));
        expect(after.data!.message, contains('días consecutivos'));
      });

      test('returns AbsenceDeviation when last activity was 10 days ago',
          () async {
        final box = await Hive.openBox(HiveBoxNames.studentId);
        addTearDown(() => box.delete('lastActivityAt'));
        await box.put(
          'lastActivityAt',
          DateTime.now().subtract(const Duration(days: 10)).toIso8601String(),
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
        expect(absence.averageAdherence, 0.0);
        expect(absence.consecutiveLowDays, 0);
        expect(absence.requiresRegeneration, true);
        expect(absence.requiresEscalation, true);
        expect(absence.message, contains('10 days'));
      });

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
        await adapter.recordActivity(
          studentId: 'student-1',
          actualMinutes: 25,
        );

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
        await adapter.recordActivity(
          studentId: 'student-1',
          actualMinutes: 30,
        );

        final all = await adherenceRepo.getByStudent('student-1');
        expect(all.data!.first.actualQuestions, 0);
      });

      test('propagates failure when plan service recordDailyAdherence fails', () async {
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
      });

      test('does not persist adherence row when recordDailyAdherence fails', () async {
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
      });
    });

    group('suggestRegeneration', () {
      test('returns failure when no mastery data exists for plan generation', () async {
        final result = await adapter.suggestRegeneration(studentId: 'student-1');
        expect(result.isFailure, true);
      });

      test('returns failure even when existing plan exists due to empty mastery data', () async {
        planRepo.storedPlan = PersonalLearningPlan(
          studentId: 'student-1',
          generatedAt: DateTime.now(),
          dailyPlans: [],
          summary: PlanSummary(
            totalQuestions: 50, totalMinutes: 300, newTopics: 5,
            reviewTopics: 3, estimatedCoverage: 0.5, focusAreas: [],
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

      test('aborts when average adherence read fails (#1054)', () async {
        adherenceRepo.failOnGetAverage = true;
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
        expect(result.error, 'adherence avg read failed');
        expect(recordingService.generateCallCount, 0);
      });

      test('restores service config after successful generation (#1054)',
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
        expect(recordingService.config.targetMinutesPerDay,
            previousConfig.targetMinutesPerDay);
        expect(planRepo.initCallCount, greaterThan(0));
      });

      test('restores service config after failed generation (#1054)',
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
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_r1',
          studentId: 'student-1',
          date: DateTime.now(),
          adherenceScore: 0.8,
        ));
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'adh_r2',
          studentId: 'student-1',
          date: DateTime.now().subtract(const Duration(days: 1)),
          adherenceScore: 0.3,
        ));

        final result = await adapter.getAdherenceReport('student-1');

        expect(result.isSuccess, true);
        expect(result.data!['totalDays'], 2);
        expect(result.data!['lowAdherenceDays'], 1);
        expect((result.data!['averageAdherence'] as double), closeTo(0.55, 0.01));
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
            totalQuestions: 0, totalMinutes: 0, newTopics: 0,
            reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: [],
          ),
          recommendations: [],
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('returns null when planned minutes and questions are both zero', () async {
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
            totalQuestions: 0, totalMinutes: 0, newTopics: 0,
            reviewTopics: 0, estimatedCoverage: 0.0, focusAreas: [],
          ),
          recommendations: [],
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });

      test('minutes-only target day with no activity classifies as low', () async {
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
            totalQuestions: 0, totalMinutes: 45, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('redistributing'));
      });

      test('questions-only target day with no activity classifies as low', () async {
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
            totalQuestions: 10, totalMinutes: 0, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('redistributing'));
      });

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
            totalQuestions: 0, totalMinutes: 45, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        // 30/45 = 0.667 -> partial; the old 60/40 blend scored 0.8 and
        // returned null because the unplanned questions dimension counted 1.0.
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'fb_minutes_only', studentId: 'student-1', date: now.dateOnly,
          plannedMinutes: 45, actualMinutes: 30,
          plannedQuestions: 0, actualQuestions: 0,
          adherenceScore: 0.667,
        ));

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
            totalQuestions: 10, totalMinutes: 60, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 10 min -> raio = 10/60 = 0.167 < 0.3
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'fb_low', studentId: 'student-1', date: now.dateOnly,
          plannedMinutes: 60, actualMinutes: 10,
          plannedQuestions: 10, actualQuestions: 2,
          adherenceScore: 0.17,
        ));

        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNotNull);
        expect(result.data, contains('10 min today vs 60 min planned'));
        expect(result.data, contains('redistributing'));
      });

      test('returns localized Spanish feedback when es l10n is supplied', () async {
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
            totalQuestions: 10, totalMinutes: 60, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 10 min -> ratio = 10/60 = 0.167 < 0.3
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'fb_es_low', studentId: 'student-1', date: now.dateOnly,
          plannedMinutes: 60, actualMinutes: 10,
          plannedQuestions: 10, actualQuestions: 2,
          adherenceScore: 0.17,
        ));

        final result = await localizedAdapter.getDailyAdherenceFeedback('student-1');

        expect(result.isSuccess, isTrue);
        expect(result.data, esL10n.adherenceLowToday(10, 60));
      });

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
            totalQuestions: 10, totalMinutes: 60, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 30 min -> ratio = 30/60 = 0.5 < 0.7
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'fb_part', studentId: 'student-1', date: now.dateOnly,
          plannedMinutes: 60, actualMinutes: 30,
          plannedQuestions: 10, actualQuestions: 5,
          adherenceScore: 0.5,
        ));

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
            totalQuestions: 10, totalMinutes: 60, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 90 min -> ratio = 90/60 = 1.5 > 1.2
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'fb_exc', studentId: 'student-1', date: now.dateOnly,
          plannedMinutes: 60, actualMinutes: 90,
          plannedQuestions: 10, actualQuestions: 15,
          adherenceScore: 1.5,
        ));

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
            totalQuestions: 10, totalMinutes: 60, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        // actual = 45 min -> ratio = 45/60 = 0.75 which is between 0.7 and 1.2
        await adherenceRepo.create(PlanAdherenceModel(
          id: 'fb_norm', studentId: 'student-1', date: now.dateOnly,
          plannedMinutes: 60, actualMinutes: 45,
          plannedQuestions: 10, actualQuestions: 8,
          adherenceScore: 0.75,
        ));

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
        final result = await failingAdapter.getDailyAdherenceFeedback('student-1');
        expect(result.isFailure, isTrue);
      });

      test('propagates failure when adherenceRepository getByStudent fails', () async {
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
              totalQuestions: 10, totalMinutes: 60, newTopics: 1,
              reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
            ),
            recommendations: [],
          );
        final failingAdapter = PlanAdherenceOrchestrator(
          adherenceRepository: failingAdherenceRepo,
          planRepository: planRepoWithPlan,
          planService: _FakePlanService(adherenceRepo: _FakePlanAdherenceRepository()),
        );
        final result = await failingAdapter.getDailyAdherenceFeedback('student-1');
        expect(result.isFailure, isTrue);
      });

      test('succeeds with null when plan exists but no adherence data', () async {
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
            totalQuestions: 10, totalMinutes: 60, newTopics: 1,
            reviewTopics: 0, estimatedCoverage: 0.1, focusAreas: [],
          ),
          recommendations: [],
        );
        final result = await adapter.getDailyAdherenceFeedback('student-1');
        expect(result.isSuccess, isTrue);
      });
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
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    return Result.failure('adherence fetch failed');
  }
}

class _RecordingPlanService extends PersonalLearningPlanService {
  _RecordingPlanService()
      : super(adherenceRepository: _FakePlanAdherenceRepository());

  int generateCallCount = 0;
  double? minutesAtGenerate;
  bool failGenerate = false;

  @override
  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
  }) async {
    generateCallCount++;
    minutesAtGenerate = config.targetMinutesPerDay;
    if (failGenerate) return Result.failure('generation failed');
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

class _FailingPlanService extends PersonalLearningPlanService {
  _FailingPlanService() : super(adherenceRepository: _FakePlanAdherenceRepository());

  @override
  Future<Result<void>> recordDailyAdherence({
    required String studentId,
    required int actualQuestions,
    required int actualMinutes,
    String? planId,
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
