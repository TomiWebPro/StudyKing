import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/adapters/plan_adherence_model_adapter.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/core/errors/result.dart';

class _FixedClock implements Clock {
  final DateTime fixed;
  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

class _FakePlanAdherenceRepository extends PlanAdherenceRepository {
  // Fixed "today" (2024-06-03) so the inherited real
  // getConsecutiveLowAdherenceDays calendar-day logic runs against
  // the 2024-06-01..03 fixtures below instead of a stale copy.
  _FakePlanAdherenceRepository({DateTime? fixedNow})
      : super(clock: _FixedClock(fixedNow ?? DateTime(2024, 6, 3)));

  final Map<String, PlanAdherenceModel> _storage = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  bool get _isReady => true;

  @override
  Future<Result<void>> create(PlanAdherenceModel model) async {
    _storage[model.id] = model;
    return Result.success(null);
  }

  @override
  Future<Result<PlanAdherenceModel?>> get(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(String studentId) async {
    if (!_isReady) return Result.success([]);
    final results = _storage.values
        .where((m) => m.studentId == studentId)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return Result.success(results);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByDateRange(
      String studentId, DateTime start, DateTime end) async {
    if (!_isReady) return Result.success([]);
    return Result.success(_storage.values
        .where((m) =>
            m.studentId == studentId &&
            m.date.isAfter(start) &&
            m.date.isBefore(end))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date)));
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getWeekly(String studentId) async {
    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    return getByDateRange(studentId, weekAgo, now);
  }

  @override
  // getAverageAdherence is intentionally NOT overridden: the inherited
  // production implementation runs against this fake's storage, so the
  // off-plan exclusion below is the real logic under test.

  @override
  Future<Result<PlanAdherenceModel?>> getToday(String studentId) async {
    if (!_isReady) return Result.success(null);
    final today = DateTime.now();
    final startOfDay = DateTime(today.year, today.month, today.day);
    final endOfDay = DateTime(startOfDay.year, startOfDay.month, startOfDay.day + 1);
    final todayMetrics = _storage.values.where((m) =>
        m.studentId == studentId &&
        !m.date.isBefore(startOfDay) &&
        m.date.isBefore(endOfDay));
    return Result.success(todayMetrics.isNotEmpty ? todayMetrics.first : null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    _storage.remove(id);
    return Result.success(null);
  }

  @override
  Future<Result<void>> deleteByStudent(String studentId) async {
    if (!_isReady) return Result.success(null);
    final metrics = _storage.values
        .where((m) => m.studentId == studentId)
        .toList();
    for (final m in metrics) {
      _storage.remove(m.id);
    }
    return Result.success(null);
  }
}

PlanAdherenceModel createTestAdherence({
  String id = 'adherence-1',
  String studentId = 'student-1',
  DateTime? date,
  int plannedQuestions = 10,
  int actualQuestions = 8,
  int plannedMinutes = 60,
  int actualMinutes = 45,
  double adherenceScore = 0.8,
  String? planId,
  Map<String, dynamic>? metadata,
  bool isOffPlan = false,
}) {
  return PlanAdherenceModel(
    id: id,
    studentId: studentId,
    date: date ?? DateTime(2024, 6, 1),
    plannedQuestions: plannedQuestions,
    actualQuestions: actualQuestions,
    plannedMinutes: plannedMinutes,
    actualMinutes: actualMinutes,
    adherenceScore: adherenceScore,
    planId: planId,
    metadata: metadata,
    isOffPlan: isOffPlan,
  );
}

void main() {
  group('PlanAdherenceRepository', () {
    late _FakePlanAdherenceRepository repository;

    setUp(() {
      repository = _FakePlanAdherenceRepository();
    });

    group('save', () {
      test('stores an adherence record', () async {
        final model = createTestAdherence();
        await repository.create(model);
        final stored = await repository.get('adherence-1');
        expect(stored.data, isNotNull);
        expect(stored.data?.adherenceScore, 0.8);
      });

      test('overwrites existing record with same id', () async {
        await repository.create(createTestAdherence(adherenceScore: 0.5));
        await repository.create(createTestAdherence(adherenceScore: 0.9));
        expect((await repository.get('adherence-1')).data?.adherenceScore, 0.9);
      });
    });

    group('get', () {
      test('returns null for non-existent record', () async {
        expect((await repository.get('none')).data, isNull);
      });

      test('returns stored record', () async {
        await repository.create(createTestAdherence());
        final result = await repository.get('adherence-1');
        expect(result.data?.id, 'adherence-1');
        expect(result.data?.studentId, 'student-1');
      });
    });

    group('getByStudent', () {
      test('returns records sorted by date descending', () async {
        final earlier = DateTime(2024, 1, 1);
        final later = DateTime(2024, 6, 1);
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: earlier));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: later));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's2'));
        final result = await repository.getByStudent('s1');
        expect(result.data!.length, 2);
        expect(result.data!.first.id, 'a2');
      });

      test('returns empty list for student with no records', () async {
        expect((await repository.getByStudent('none')).data, isEmpty);
      });
    });

    group('getByDateRange', () {
      test('returns records within date range', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 5, 1)));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 15)));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1', date: DateTime(2024, 7, 1)));
        final result = await repository.getByDateRange(
          's1',
          DateTime(2024, 6, 1),
          DateTime(2024, 7, 1),
        );
        expect(result.data!.length, 1);
        expect(result.data!.first.id, 'a2');
      });

      test('returns empty when no records in range', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 1, 1)));
        final result = await repository.getByDateRange(
          's1',
          DateTime(2024, 6, 1),
          DateTime(2024, 7, 1),
        );
        expect(result.data, isEmpty);
      });
    });

    group('getWeekly', () {
      test('returns records from last 7 days', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime.now().subtract(const Duration(days: 3))));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1',
          date: DateTime.now().subtract(const Duration(days: 10))));
        final result = await repository.getWeekly('s1');
        expect(result.data!.length, 1);
        expect(result.data!.first.id, 'a1');
      });

      test('returns empty when no records in last week', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime.now().subtract(const Duration(days: 14))));
        expect((await repository.getWeekly('s1')).data, isEmpty);
      });
    });

    group('getAverageAdherence', () {
      test('returns average of adherence scores', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', adherenceScore: 0.8));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', adherenceScore: 0.6));
        expect((await repository.getAverageAdherence('s1')).data, closeTo(0.7, 0.001));
      });

      test('returns 0.0 when no records', () async {
        expect((await repository.getAverageAdherence('none')).data, 0.0);
      });

      test('excludes off-plan records from the average', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', adherenceScore: 0.8));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', adherenceScore: 0.4));
        await repository.create(createTestAdherence(
          id: 'off', studentId: 's1', adherenceScore: 0.0, isOffPlan: true));
        // (0.8 + 0.4) / 2, the off-plan row must not pull the average down
        // (nor, before the fix, up as a perfect day).
        expect(
            (await repository.getAverageAdherence('s1')).data,
            closeTo(0.6, 0.001));
      });

      test('returns 0.0 when every record is off-plan', () async {
        await repository.create(createTestAdherence(
          id: 'off', studentId: 's1', adherenceScore: 0.0, isOffPlan: true));
        expect((await repository.getAverageAdherence('s1')).data, 0.0);
      });

      test('excludes legacy 0/0 rows the old scorer rated 1.0', () async {
        // Written before isOffPlan existed: the flag reads false, but a day
        // with no planned work carries no adherence (#2629). Counting it
        // would average in a perfect day: (1.0 + 0.4) / 2 = 0.7.
        await repository.create(createTestAdherence(
          id: 'legacy', studentId: 's1',
          plannedQuestions: 0, plannedMinutes: 0,
          actualQuestions: 3, actualMinutes: 20, adherenceScore: 1.0,
          date: DateTime(2024, 6, 1)));
        await repository.create(createTestAdherence(
          id: 'real', studentId: 's1', adherenceScore: 0.4,
          date: DateTime(2024, 6, 2)));
        expect((await repository.getAverageAdherence('s1')).data,
            closeTo(0.4, 0.001));
      });
    });

    group('plan-scoped queries (#1800)', () {
      test('getByPlan returns only the requested plan plus legacy rows', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a', adherenceScore: 0.9));
        await repository.create(createTestAdherence(
          id: 'b1', studentId: 's1', planId: 'plan-b', adherenceScore: 0.1));
        await repository.create(createTestAdherence(
          id: 'legacy', studentId: 's1', adherenceScore: 0.5));
        await repository.create(createTestAdherence(
          id: 'other-student', studentId: 's2', planId: 'plan-a',
          adherenceScore: 0.9));

        final result = await repository.getByPlan('s1', 'plan-a');
        expect(result.isSuccess, isTrue);
        expect(result.data!.map((m) => m.id).toSet(),
            containsAll(<String>['a1', 'legacy']));
        expect(result.data!.map((m) => m.id), isNot(contains('b1')));
        expect(result.data!.map((m) => m.id), isNot(contains('other-student')));
      });

      test('getAverageAdherenceForPlan does not blend two plans', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a', adherenceScore: 0.9));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', planId: 'plan-a', adherenceScore: 0.7));
        await repository.create(createTestAdherence(
          id: 'b1', studentId: 's1', planId: 'plan-b', adherenceScore: 0.1));
        await repository.create(createTestAdherence(
          id: 'legacy', studentId: 's1', adherenceScore: 0.5));

        // Active plan + legacy: (0.9 + 0.7 + 0.5) / 3, not the
        // student-wide blend (2.2 / 4 = 0.55).
        expect((await repository.getAverageAdherenceForPlan('s1', 'plan-a')).data,
            closeTo(0.7, 0.001));
        expect((await repository.getAverageAdherenceForPlan('s1', 'plan-b')).data,
            closeTo(0.3, 0.001));
      });

      test('getAverageAdherenceForPlan excludes off-plan records', () async {
        await repository.create(createTestAdherence(
          id: 'real', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.4));
        await repository.create(createTestAdherence(
          id: 'off', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.0, isOffPlan: true));
        // (0.4 + 0.0) / 2 = 0.2 if the off-plan row leaks into the day mean.
        expect((await repository.getAverageAdherenceForPlan('s1', 'plan-a')).data,
            closeTo(0.4, 0.001));
      });

      test('getAverageAdherenceForPlan excludes legacy 0/0 rows', () async {
        await repository.create(createTestAdherence(
          id: 'legacy', studentId: 's1',
          plannedQuestions: 0, plannedMinutes: 0, adherenceScore: 1.0,
          date: DateTime(2024, 6, 1)));
        await repository.create(createTestAdherence(
          id: 'real', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.4));
        // The legacy row matches every plan scope (no plan id) but must not
        // average in as a perfect day: (1.0 + 0.4) / 2 = 0.7.
        expect((await repository.getAverageAdherenceForPlan('s1', 'plan-a')).data,
            closeTo(0.4, 0.001));
      });

      test('getConsecutiveLowAdherenceDaysForPlan ignores other plan low days',
          () async {
        // Fake clock is fixed at 2024-06-03.
        await repository.create(createTestAdherence(
          id: 'b1', studentId: 's1', planId: 'plan-b',
          date: DateTime(2024, 6, 3), adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'b2', studentId: 's1', planId: 'plan-b',
          date: DateTime(2024, 6, 2), adherenceScore: 0.3));
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 3), adherenceScore: 0.9));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.8));

        expect(
          (await repository.getConsecutiveLowAdherenceDaysForPlan(
                  's1', 'plan-a'))
              .data,
          0,
        );
        expect(
          (await repository.getConsecutiveLowAdherenceDaysForPlan(
                  's1', 'plan-b'))
              .data,
          1,
          reason: 'complete-day semantics: the partial today is excluded, '
              'the finished low day 6-02 counts',
        );
      });

      test('getConsecutiveLowAdherenceDaysForPlan does not count a partial today',
          () async {
        // Fake clock is fixed at 2024-06-03: today is still accumulating.
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 3), adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 1), adherenceScore: 0.2));

        expect(
            (await repository
                    .getConsecutiveLowAdherenceDaysForPlan('s1', 'plan-a'))
                .data,
            2,
            reason: 'today is partial; only the two finished low days count');
      });

      test('getConsecutiveLowAdherenceDaysForPlan ignores off-plan low days',
          () async {
        // Fake clock is fixed at 2024-06-03.
        await repository.create(createTestAdherence(
          id: 'off-low', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 3), adherenceScore: 0.0, isOffPlan: true));
        await repository.create(createTestAdherence(
          id: 'real-low', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.4));
        expect(
          (await repository.getConsecutiveLowAdherenceDaysForPlan(
                  's1', 'plan-a'))
              .data,
          1,
          reason: 'the off-plan day is not part of the chain (it would read '
              'as 2 if it were evaluated)',
        );
      });

      test('getConsecutiveLowAdherenceDaysForPlan treats rest days as neutral',
          () async {
        // Fake clock is fixed at 2024-06-03.
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 2), adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 5, 31), adherenceScore: 0.3));

        expect(
            (await repository
                    .getConsecutiveLowAdherenceDaysForPlan('s1', 'plan-a'))
                .data,
            1,
            reason: '6-01 is a missing day without rest data');
        expect(
            (await repository.getConsecutiveLowAdherenceDaysForPlan(
                    's1', 'plan-a',
                    restDays: {DateTime(2024, 6, 1)}))
                .data,
            2,
            reason: 'the rest day bridges the run without being counted');
      });

      test('getWeeklyForPlan returns only the requested plan this week',
          () async {
        // Fake clock is fixed at 2024-06-03 (Monday): the calendar week is
        // [2024-06-03, 2024-06-10), the same window getWeekly uses.
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 6, 4)));
        await repository.create(createTestAdherence(
          id: 'b1', studentId: 's1', planId: 'plan-b',
          date: DateTime(2024, 6, 4)));
        await repository.create(createTestAdherence(
          id: 'a-old', studentId: 's1', planId: 'plan-a',
          date: DateTime(2024, 5, 20)));

        final result = await repository.getWeeklyForPlan('s1', 'plan-a');
        expect(result.data!.map((m) => m.id), ['a1']);
      });

      test('student-wide reads stay unscoped for export/backup', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', planId: 'plan-a', adherenceScore: 0.9));
        await repository.create(createTestAdherence(
          id: 'b1', studentId: 's1', planId: 'plan-b', adherenceScore: 0.1));

        expect((await repository.getByStudent('s1')).data, hasLength(2));
        expect((await repository.getAverageAdherence('s1')).data,
            closeTo(0.5, 0.001));
      });
    });

    group('getConsecutiveLowAdherenceDays', () {
      // The repository clock is pinned to 2024-06-03. Today is still
      // accumulating sessions, so it never extends the streak; the
      // walk starts at 2024-06-02 (complete-day semantics, #2303).
      test('ignores the legacy 0/0-perfect artifact', () async {
        // Fake clock is fixed at 2024-06-03. The artifact day is scored 1.0
        // but has no planned work: it is not an evaluated day, so it must
        // not break the low run ending yesterday.
        await repository.create(createTestAdherence(
          id: 'artifact', studentId: 's1',
          plannedQuestions: 0, plannedMinutes: 0, adherenceScore: 1.0,
          date: DateTime(2024, 6, 3)));
        await repository.create(createTestAdherence(
          id: 'real-low', studentId: 's1', adherenceScore: 0.4,
          date: DateTime(2024, 6, 2)));
        expect((await repository.getConsecutiveLowAdherenceDays('s1')).data, 1,
            reason: 'the artifact is not evaluated (it would read as 0 '
                'if it broke the run as a high day)');
      });

      test('counts consecutive low adherence days', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.3));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 1),
          adherenceScore: 0.4));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1', date: DateTime(2024, 5, 31),
          adherenceScore: 0.9));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 2);
      });

      test('stops counting at first non-low day', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.3));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 1),
          adherenceScore: 0.9));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 1);
      });

      test('counts several same-day records as one day', () async {
        final today = DateTime(2024, 6, 3);
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 1, 9, 0),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 1, 14, 0),
          adherenceScore: 0.1));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 1, 20, 0),
          adherenceScore: 0.3));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 1);
      });

      test('low days separated by a gap do not chain', () async {
        final today = DateTime(2024, 6, 3);
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 1),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 10),
          adherenceScore: 0.1));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 1);
      });

      test('stale low records with no recent activity return 0', () async {
        final today = DateTime(2024, 6, 3);
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 5),
          adherenceScore: 0.1));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 0);
      });

      test('a high day breaks the run', () async {
        final today = DateTime(2024, 6, 3);
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 1),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 2),
          adherenceScore: 0.9));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1',
          date: DateTime(today.year, today.month, today.day - 3),
          adherenceScore: 0.1));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 1);
      });

      test('returns 0 when no records', () async {
        expect(
          (await repository.getConsecutiveLowAdherenceDays('none')).data, 0);
      });

      test('three bad sessions on one day count as 1 day', () async {
        for (final id in ['a1', 'a2', 'a3']) {
          await repository.create(createTestAdherence(
            id: id, studentId: 's1', date: DateTime(2024, 6, 2, 9),
            adherenceScore: 0.2));
        }
        await repository.create(createTestAdherence(
          id: 'a4', studentId: 's1', date: DateTime(2024, 6, 1, 9),
          adherenceScore: 0.3));
        // 2 calendar days, not 4 session records.
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 2);
      });

      test('a gap day breaks the chain', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.3));
        // 2024-06-01 has no record.
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 5, 31),
          adherenceScore: 0.2));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 1);
      });

      test('uses the mean score per calendar day', () async {
        // Today mean (0.9 + 0.1) / 2 = 0.5, which is not below the
        // 0.5 threshold: a today already evaluated at/above the
        // threshold ends the low run, so the streak is 0.
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 3, 8),
          adherenceScore: 0.9));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 3, 20),
          adherenceScore: 0.1));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.1));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 0);
      });

      test('low streak ending yesterday still counts (#351 canonical '
          'today-or-yesterday anchor)', () async {
        // Fixed clock is 2024-06-03; no record today (06-03), low
        // days on 06-02 and 06-01.
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 1),
          adherenceScore: 0.3));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 2);
      });

      test('stale low days with no record today do not count', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 1),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 5, 31),
          adherenceScore: 0.2));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 0);
      });

      test('partial today does not extend the streak', () async {
        // A first short session today (0.2) must not turn two finished
        // low days into a 3-day streak that prompts regeneration
        // mid-day (#2303).
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 3, 9),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a3', studentId: 's1', date: DateTime(2024, 6, 1),
          adherenceScore: 0.2));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 2);
      });

      test('absent today keeps yesterday\'s run', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime(2024, 6, 2),
          adherenceScore: 0.2));
        await repository.create(createTestAdherence(
          id: 'a2', studentId: 's1', date: DateTime(2024, 6, 1),
          adherenceScore: 0.2));
        expect(
          (await repository.getConsecutiveLowAdherenceDays('s1')).data, 2);
      });
    });

    group('getToday', () {
      test('returns today record when it exists', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: DateTime.now()));
        final result = await repository.getToday('s1');
        expect(result.data, isNotNull);
        expect(result.data?.id, 'a1');
      });

      test('returns null when no today record', () async {
        await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1',
          date: DateTime.now().subtract(const Duration(days: 1))));
        expect((await repository.getToday('s1')).data, isNull);
      });

    });

    group('delete', () {
      test('removes a record', () async {
        await repository.create(createTestAdherence(id: 'a1'));
        await repository.delete('a1');
        expect((await repository.get('a1')).data, isNull);
      });

      test('does nothing for non-existent id', () async {
        await repository.create(createTestAdherence(id: 'a1'));
        final result = await repository.delete('none');
        expect(result.isSuccess, isTrue);
        expect((await repository.get('none')).data, isNull);
        // The unrelated record must survive the no-op delete.
        expect((await repository.get('a1')).data, isNotNull);
      });
    });

    group('deleteByStudent', () {
      test('removes all records for a student', () async {
        await repository.create(createTestAdherence(id: 'a1', studentId: 's1'));
        await repository.create(createTestAdherence(id: 'a2', studentId: 's1'));
        await repository.create(createTestAdherence(id: 'a3', studentId: 's2'));
        await repository.deleteByStudent('s1');
        expect((await repository.get('a1')).data, isNull);
        expect((await repository.get('a2')).data, isNull);
        expect((await repository.get('a3')).data, isNotNull);
      });

      test('does nothing when student has no records', () async {
        await repository.create(createTestAdherence(id: 'a1', studentId: 's1'));
        final result = await repository.deleteByStudent('none');
        expect(result.isSuccess, isTrue);
        // Other students' records must survive the no-op delete.
        expect((await repository.get('a1')).data, isNotNull);
      });
    });
  });

  group('day aggregation helpers', () {
    test('meanAdherenceByDay collapses a day to the mean of its records', () {
      final scores = PlanAdherenceRepository.meanAdherenceByDay([
        createTestAdherence(
            id: 'a1', date: DateTime(2024, 6, 3, 9), adherenceScore: 0.2),
        createTestAdherence(
            id: 'a2', date: DateTime(2024, 6, 3, 15), adherenceScore: 0.6),
        createTestAdherence(
            id: 'a3', date: DateTime(2024, 6, 2, 9), adherenceScore: 0.9),
      ]);
      expect(scores[DateTime(2024, 6, 3)], closeTo(0.4, 0.001));
      expect(scores[DateTime(2024, 6, 2)], closeTo(0.9, 0.001));
      expect(scores, hasLength(2));
    });

    test('isDayCompleted honours the shared lowAdherenceThreshold', () {
      expect(PlanAdherenceRepository.isDayCompleted(null), isFalse);
      expect(
        PlanAdherenceRepository.isDayCompleted(lowAdherenceThreshold - 0.01),
        isFalse,
      );
      expect(
        PlanAdherenceRepository.isDayCompleted(lowAdherenceThreshold),
        isTrue,
      );
      expect(PlanAdherenceRepository.isDayCompleted(0.9), isTrue);
    });
  });

  group('error handling', () {
    test('getByStudent returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getByStudent('test');
      expect(result.isFailure, isTrue);
    });

    test('create returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final model = createTestAdherence();
      final result = await repo.create(model);
      expect(result.isFailure, isTrue);
    });

    test('get returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.get('any');
      expect(result.isFailure, isTrue);
    });

    test('getByDateRange returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getByDateRange(
        'test', DateTime(2024, 1, 1), DateTime(2024, 12, 31));
      expect(result.isFailure, isTrue);
    });

    test('getWeekly returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getWeekly('test');
      expect(result.isFailure, isTrue);
    });

    test('getAverageAdherence returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getAverageAdherence('test');
      // A failed read is unknown adherence, never a valid 0.0 (#521).
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('getAverageAdherenceForPlan propagates a box read failure', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getAverageAdherenceForPlan('test', 'plan-a');
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('getConsecutiveLowAdherenceDays returns failure when box throws',
        () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getConsecutiveLowAdherenceDays('test');
      // Distinguishable from a genuine 0-day streak.
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('getConsecutiveLowAdherenceDaysForPlan returns failure when box throws',
        () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result =
          await repo.getConsecutiveLowAdherenceDaysForPlan('test', 'plan-a');
      // Distinguishable from a genuine 0-day streak.
      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });

    test('getByDateRangeForPlan returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getByDateRangeForPlan(
          'test', 'plan-a', DateTime(2024, 6, 1), DateTime(2024, 7, 1));
      expect(result.isFailure, isTrue);
    });

    test('getToday returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.getToday('test');
      expect(result.isFailure, isTrue);
    });

    test('deleteByStudent returns failure when box throws', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(_ThrowingAdherenceBox());
      final result = await repo.deleteByStudent('test');
      expect(result.isFailure, isTrue);
    });

    test('deleteByStudent propagates a failed delete', () async {
      final repo = PlanAdherenceRepository();
      repo.attachBox(
          _DeleteFailingAdherenceBox(createTestAdherence(id: 'a1')));
      final result = await repo.deleteByStudent('student-1');
      expect(result.isFailure, isTrue);
    });

    test('deleteByStudent restores records after a mid-way delete failure',
        () async {
      final repo = PlanAdherenceRepository();
      final box = _PartiallyDeletingAdherenceBox([
        createTestAdherence(id: 'a1', studentId: 'student-1'),
        createTestAdherence(id: 'a2', studentId: 'student-1'),
      ]);
      repo.attachBox(box);

      final result = await repo.deleteByStudent('student-1');

      expect(result.isFailure, isTrue);
      // Nothing may be erased: the failed batch is rolled back.
      expect(box.storedIds, containsAll(['a1', 'a2']));
    });
  });

  group('PlanAdherenceRepository (init with real Hive)', () {
    late PlanAdherenceRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(PlanAdherenceModelAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('adherence_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      repository = PlanAdherenceRepository();
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('plan_adherence');
    });

    test('init opens box and supports CRUD', () async {
      final model = createTestAdherence(id: 'hive-1');
      final createResult = await repository.create(model);
      expect(createResult.isSuccess, isTrue);
      final stored = await repository.get('hive-1');
      expect(stored.data, isNotNull);
      expect(stored.data!.adherenceScore, 0.8);
    });

    test('getByStudent works after init', () async {
      await repository.create(createTestAdherence(id: 'a1', studentId: 's1'));
      await repository.create(createTestAdherence(id: 'a2', studentId: 's1'));
      await repository.create(createTestAdherence(id: 'a3', studentId: 's2'));
      expect((await repository.getByStudent('s1')).data, hasLength(2));
    });

    test('delete works after init', () async {
      await repository.create(createTestAdherence(id: 'd1'));
      await repository.delete('d1');
      expect((await repository.get('d1')).data, isNull);
    });

    test('getByDateRange filters correctly', () async {
      await repository.create(createTestAdherence(
        id: 'd1', studentId: 's1', date: DateTime(2025, 6, 1)));
      await repository.create(createTestAdherence(
        id: 'd2', studentId: 's1', date: DateTime(2025, 6, 15)));
      await repository.create(createTestAdherence(
        id: 'd3', studentId: 's1', date: DateTime(2025, 7, 1)));
      final result = await repository.getByDateRange(
        's1', DateTime(2025, 6, 5), DateTime(2025, 6, 25));
      expect(result.data!.length, 1);
      expect(result.data!.first.id, 'd2');
    });

    test('getWeekly returns this calendar week', () async {
      // Calendar-week relative (Monday-based), not "now minus N days": the
      // window is now the current calendar week (#1148), so the fixtures
      // must be positioned against its start to be stable on any weekday.
      final weekStart = startOfWeek(DateTime.now());
      await repository.create(createTestAdherence(
        id: 'w1', studentId: 's1', date: weekStart.add(const Duration(hours: 12))));
      await repository.create(createTestAdherence(
        id: 'w2', studentId: 's1', date: weekStart.subtract(const Duration(days: 8))));
      final result = await repository.getWeekly('s1');
      expect(result.data!.length, 1);
      expect(result.data!.first.id, 'w1');
    });

    test('getAverageAdherence computes average', () async {
      await repository.create(createTestAdherence(id: 'avg1', studentId: 's1', adherenceScore: 0.8));
      await repository.create(createTestAdherence(id: 'avg2', studentId: 's1', adherenceScore: 0.6));
      final avg = await repository.getAverageAdherence('s1');
      expect(avg.data, closeTo(0.7, 0.001));
    });

    test('getAverageAdherence weights each calendar day once, not each '
        'session', () async {
      // Regression for #521: a day with three sessions must not outweigh a
      // day with one. Raw-row mean would be 0.375; the canonical day mean is
      // (0.9 + 0.2) / 2 = 0.55. This runs against the real Hive-backed
      // repository so it fails on the pre-fix aggregation.
      final dayA = DateTime(2024, 6, 1);
      final dayB = DateTime(2024, 6, 2);
      await repository.create(createTestAdherence(
          id: 'a1', studentId: 's1', date: dayA, adherenceScore: 0.9));
      for (final id in ['b1', 'b2', 'b3']) {
        await repository.create(createTestAdherence(
            id: id, studentId: 's1', date: dayB, adherenceScore: 0.2));
      }
      final avg = await repository.getAverageAdherence('s1');
      expect(avg.data, closeTo(0.55, 0.001));
    });

    test('getConsecutiveLowAdherenceDays counts correctly', () async {
      // Complete-day semantics: today is in progress and never counts,
      // so the fixtures anchor on finished days (#2303).
      final now = DateTime.now();
      await repository.create(createTestAdherence(
        id: 'c1', studentId: 's1', date: now.subtract(const Duration(days: 1)), adherenceScore: 0.3));
      await repository.create(createTestAdherence(
        id: 'c2', studentId: 's1', date: now.subtract(const Duration(days: 2)), adherenceScore: 0.4));
      await repository.create(createTestAdherence(
        id: 'c3', studentId: 's1', date: now.subtract(const Duration(days: 3)), adherenceScore: 0.9));
      final consecutive = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(consecutive.data, 2);
    });

    test('getConsecutiveLowAdherenceDays collapses same-day sessions',
        () async {
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day - 1, 9);
      final dayBefore = DateTime(now.year, now.month, now.day - 2, 9);
      for (final id in ['c1', 'c2', 'c3']) {
        await repository.create(createTestAdherence(
          id: id, studentId: 's1', date: yesterday, adherenceScore: 0.2));
      }
      await repository.create(createTestAdherence(
        id: 'c4', studentId: 's1', date: dayBefore, adherenceScore: 0.3));
      final consecutive = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(consecutive.data, 2);
    });

    test('getToday returns today record', () async {
      await repository.create(createTestAdherence(id: 'td1', studentId: 's1', date: DateTime.now()));
      final today = await repository.getToday('s1');
      expect(today.data, isNotNull);
      expect(today.data!.id, 'td1');
    });

    test('deleteByStudent removes all records for student', () async {
      await repository.create(createTestAdherence(id: 'ds1', studentId: 's1'));
      await repository.create(createTestAdherence(id: 'ds2', studentId: 's1'));
      await repository.create(createTestAdherence(id: 'ds3', studentId: 's2'));
      final result = await repository.deleteByStudent('s1');
      expect(result.isSuccess, isTrue);
      expect((await repository.get('ds1')).data, isNull);
      expect((await repository.get('ds2')).data, isNull);
      expect((await repository.get('ds3')).data, isNotNull);
    });
  });

  group('PlanAdherenceRepository.getToday (Hive-backed, calendar days)', () {
    late PlanAdherenceRepository repository;

    setUpAll(() {
      if (!Hive.isAdapterRegistered(33)) {
        Hive.registerAdapter(PlanAdherenceModelAdapter());
      }
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('adherence_clock_test_');
      Hive.init(dir.path);
      // 2025-10-26 is the EU fall-back day (25h long in DST-observing
      // zones); a fixed 24h span would end at 23:00 local and drop
      // metrics recorded in the final local hour.
      repository = PlanAdherenceRepository(
          clock: _FixedClock(DateTime(2025, 10, 26, 23, 30)));
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('plan_adherence');
    });

    test('fall-back day: a metric in the final local hour is today',
        () async {
      await repository.create(createTestAdherence(
        id: 'late', studentId: 's1', date: DateTime(2025, 10, 26, 23, 30)));
      final result = await repository.getToday('s1');
      expect(result.data, isNotNull);
      expect(result.data!.id, 'late');
    });

    test('a metric on the next calendar day is not today', () async {
      await repository.create(createTestAdherence(
        id: 'next', studentId: 's1', date: DateTime(2025, 10, 27, 0, 30)));
      expect((await repository.getToday('s1')).data, isNull);
    });

    test('with two same-day rows getToday returns the latest (#2823)',
        () async {
      // Box-key order must disagree with chronological order, otherwise
      // the pre-fix "first row in the box" implementation already returns
      // the latest row and the test proves nothing. Hive stores rows under
      // their model id, so 'a-morning' < 'z-evening' is the counterexample:
      // pre-fix returns the 09:00 row, post-fix the 20:00 row.
      await repository.create(createTestAdherence(
        id: 'a-morning', studentId: 's1',
        date: DateTime(2025, 10, 26, 9)));
      await repository.create(createTestAdherence(
        id: 'z-evening', studentId: 's1',
        date: DateTime(2025, 10, 26, 20)));
      final result = await repository.getToday('s1');
      expect(result.data, isNotNull);
      expect(result.data!.id, 'z-evening');
    });

    test('a metric before today\'s midnight is not today', () async {
      await repository.create(createTestAdherence(
        id: 'yesterday', studentId: 's1',
        date: DateTime(2025, 10, 25, 23, 59)));
      expect((await repository.getToday('s1')).data, isNull);
    });
  });

  group('PlanAdherenceRepository.getConsecutiveLowAdherenceDays (Hive-backed, fixed clock)', () {
    late PlanAdherenceRepository repository;

    setUpAll(() {
      if (!Hive.isAdapterRegistered(33)) {
        Hive.registerAdapter(PlanAdherenceModelAdapter());
      }
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('adherence_streak_test_');
      Hive.init(dir.path);
      // 2026-10-25 is the EU fall-back day (25h long in DST-observing
      // zones). The clock sits just after the transition so every
      // walk below spans it; calendar construction (not Duration
      // arithmetic) keeps the dates on the intended calendar days.
      repository = PlanAdherenceRepository(
          clock: _FixedClock(DateTime(2026, 10, 27, 12, 0)));
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('plan_adherence');
    });

    test('getWeekly uses the calendar week of the fixed clock', () async {
      // Clock is Tuesday 2026-10-27; the week is Oct 26 - Nov 2. The Sunday
      // record is two days old but belongs to the previous week.
      await repository.create(createTestAdherence(
        id: 'monday', studentId: 's1', date: DateTime(2026, 10, 26, 8, 0)));
      await repository.create(createTestAdherence(
        id: 'sunday', studentId: 's1', date: DateTime(2026, 10, 25, 8, 0)));
      final result = await repository.getWeekly('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data!.map((m) => m.id).toList(), ['monday']);
    });

    test('three low records on one day return 1', () async {
      for (var i = 0; i < 3; i++) {
        await repository.create(createTestAdherence(
          id: 'same-day-$i', studentId: 's1',
          date: DateTime(2026, 10, 26, 9 + i * 4, 0),
          adherenceScore: 0.2));
      }
      final result = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });

    test('counts consecutive low days across a fall-back transition',
        () async {
      await repository.create(createTestAdherence(
        id: 'd26', studentId: 's1', date: DateTime(2026, 10, 26, 10, 0),
        adherenceScore: 0.2));
      await repository.create(createTestAdherence(
        id: 'd25', studentId: 's1', date: DateTime(2026, 10, 25, 10, 0),
        adherenceScore: 0.3));
      await repository.create(createTestAdherence(
        id: 'd24', studentId: 's1', date: DateTime(2026, 10, 24, 10, 0),
        adherenceScore: 0.1));
      final result = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 3);
    });

    test('low days separated by a 10-day gap do not return 2', () async {
      await repository.create(createTestAdherence(
        id: 'recent', studentId: 's1', date: DateTime(2026, 10, 26, 10, 0),
        adherenceScore: 0.2));
      await repository.create(createTestAdherence(
        id: 'old', studentId: 's1', date: DateTime(2026, 10, 16, 10, 0),
        adherenceScore: 0.1));
      final result = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });

    test('a high-adherence day breaks the run', () async {
      await repository.create(createTestAdherence(
        id: 'today', studentId: 's1', date: DateTime(2026, 10, 26, 10, 0),
        adherenceScore: 0.2));
      await repository.create(createTestAdherence(
        id: 'yesterday', studentId: 's1', date: DateTime(2026, 10, 25, 10, 0),
        adherenceScore: 0.9));
      await repository.create(createTestAdherence(
        id: 'day-before', studentId: 's1', date: DateTime(2026, 10, 24, 10, 0),
        adherenceScore: 0.1));
      final result = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });

    test('stale low records with no recent activity return 0', () async {
      await repository.create(createTestAdherence(
        id: 'stale', studentId: 's1', date: DateTime(2026, 10, 16, 10, 0),
        adherenceScore: 0.1));
      final result = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
    });

    test('a rest day bridges the low run without being counted (#3372)',
        () async {
      // Clock is 2026-10-26: low on 26, 25, 23, 22 with rest on 24.
      for (final dayNumber in [26, 25, 23, 22]) {
        await repository.create(createTestAdherence(
          id: 'bridge-$dayNumber', studentId: 's1',
          date: DateTime(2026, 10, dayNumber, 10, 0),
          adherenceScore: 0.2));
      }
      final without =
          await repository.getConsecutiveLowAdherenceDays('s1');
      expect(without.isSuccess, isTrue);
      expect(without.data, 2, reason: '24 is a missing day without rest data');

      final withRest = await repository.getConsecutiveLowAdherenceDays(
        's1',
        restDays: {DateTime(2026, 10, 24)},
      );
      expect(withRest.isSuccess, isTrue);
      expect(withRest.data, 4,
          reason: 'the rest day is neutral: 26, 25, rest, 23, 22');
    });

    test('a record on a rest day neither extends nor breaks the run',
        () async {
      await repository.create(createTestAdherence(
        id: 'after-rest', studentId: 's1', date: DateTime(2026, 10, 26, 10, 0),
        adherenceScore: 0.2));
      await repository.create(createTestAdherence(
        id: 'on-rest', studentId: 's1', date: DateTime(2026, 10, 25, 10, 0),
        adherenceScore: 0.9));
      await repository.create(createTestAdherence(
        id: 'before-rest', studentId: 's1',
        date: DateTime(2026, 10, 24, 10, 0), adherenceScore: 0.2));

      final without =
          await repository.getConsecutiveLowAdherenceDays('s1');
      expect(without.data, 1, reason: 'the high rest-day record breaks it');

      final withRest = await repository.getConsecutiveLowAdherenceDays(
        's1',
        restDays: {DateTime(2026, 10, 25)},
      );
      expect(withRest.data, 2,
          reason: 'the rest-day record is ignored, not counted');
    });

    test('a non-rest gap still breaks the run with rest days supplied',
        () async {
      // Clock is 2026-10-26: low on 26, rest on 25, low on 23, gap on 24.
      for (final dayNumber in [26, 23]) {
        await repository.create(createTestAdherence(
          id: 'gap-$dayNumber', studentId: 's1',
          date: DateTime(2026, 10, dayNumber, 10, 0),
          adherenceScore: 0.2));
      }
      final result = await repository.getConsecutiveLowAdherenceDays(
        's1',
        restDays: {DateTime(2026, 10, 25)},
      );
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });
  });

  group('PlanAdherenceRepository.getConsecutiveLowAdherenceDays across spring-forward', () {
    late PlanAdherenceRepository repository;

    setUpAll(() {
      if (!Hive.isAdapterRegistered(33)) {
        Hive.registerAdapter(PlanAdherenceModelAdapter());
      }
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('adherence_spring_test_');
      Hive.init(dir.path);
      // 2026-03-29 is the EU spring-forward day (23h long in
      // DST-observing zones); the walk below spans the transition.
      repository = PlanAdherenceRepository(
          clock: _FixedClock(DateTime(2026, 4, 1, 12, 0)));
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('plan_adherence');
    });

    test('counts consecutive low days across a spring-forward transition',
        () async {
      await repository.create(createTestAdherence(
        id: 'd31', studentId: 's1', date: DateTime(2026, 3, 31, 10, 0),
        adherenceScore: 0.2));
      await repository.create(createTestAdherence(
        id: 'd30', studentId: 's1', date: DateTime(2026, 3, 30, 10, 0),
        adherenceScore: 0.3));
      await repository.create(createTestAdherence(
        id: 'd29', studentId: 's1', date: DateTime(2026, 3, 29, 10, 0),
        adherenceScore: 0.1));
      await repository.create(createTestAdherence(
        id: 'd28', studentId: 's1', date: DateTime(2026, 3, 28, 10, 0),
        adherenceScore: 0.9));
      final result = await repository.getConsecutiveLowAdherenceDays('s1');
      expect(result.isSuccess, isTrue);
      expect(result.data, 3);
    });
  });
}

class _ThrowingAdherenceBox implements Box<PlanAdherenceModel> {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw Exception('Simulated Hive error');
  }
}

/// A box whose reads work but whose [deleteAll] throws, to verify that
/// [PlanAdherenceRepository.deleteByStudent] propagates a failed
/// delete instead of masking it as success.
class _DeleteFailingAdherenceBox implements Box<PlanAdherenceModel> {
  final PlanAdherenceModel model;
  _DeleteFailingAdherenceBox(this.model);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #deleteAll) {
      throw Exception('Simulated Hive delete error');
    }
    if (invocation.memberName == #values) {
      return <PlanAdherenceModel>[model];
    }
    if (invocation.memberName == #isOpen) return true;
    return null;
  }
}

/// A box that deletes the first key of a batch and then throws, simulating a
/// non-transactional target, plus working reads and restores.
class _PartiallyDeletingAdherenceBox implements Box<PlanAdherenceModel> {
  _PartiallyDeletingAdherenceBox(Iterable<PlanAdherenceModel> models)
      : _storage = {for (final model in models) model.id: model};

  final Map<String, PlanAdherenceModel> _storage;

  Iterable<String> get storedIds => _storage.keys;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #isOpen) return true;
    if (invocation.memberName == #values) return _storage.values;
    if (invocation.memberName == #deleteAll) {
      final keys = invocation.positionalArguments.first as Iterable;
      _storage.remove(keys.first);
      throw Exception('Simulated partial Hive delete error');
    }
    if (invocation.memberName == #put) {
      final key = invocation.positionalArguments[0] as String;
      final value = invocation.positionalArguments[1] as PlanAdherenceModel;
      _storage[key] = value;
      return Future.value();
    }
    return null;
  }
}
