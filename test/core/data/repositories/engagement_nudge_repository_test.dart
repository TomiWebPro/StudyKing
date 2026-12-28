import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/prelesson_nudge_id.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

class _FakeEngagementNudgeRepository extends EngagementNudgeRepository {
  final Map<String, EngagementNudgeModel> _storage = {};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async {
    _storage[nudge.id] = nudge;
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(String studentId) async {
    return Result.success(
      _storage.values
          .where((n) => n.studentId == studentId)
          .toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt)),
    );
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(
      String studentId, {int limit = 10}) async {
    final all = (await getByStudent(studentId)).data ?? [];
    return Result.success(all.take(limit).toList());
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(
      String studentId) async {
    return Result.success(
      _storage.values
          .where((n) => n.studentId == studentId && !n.wasActedUpon)
          .toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt)),
    );
  }

  @override
  Future<Result<void>> markActedUpon(String id) async {
    final nudge = _storage[id];
    if (nudge != null) {
      _storage[id] = nudge.copyWith(
        wasActedUpon: true,
        actedUponAt: DateTime.now(),
      );
    }
    return Result.success(null);
  }

  @override
  Future<Result<int>> getTodayCount(String studentId) async {
    final today = DateTime.now();
    final startOfDay = DateTime(today.year, today.month, today.day);
    return Result.success(
      _storage.values
          .where((n) =>
              n.studentId == studentId && n.sentAt.isAfter(startOfDay))
          .length,
    );
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.success(
      _storage.values
          .where((n) => n.studentId == studentId && n.nudgeType == nudgeType)
          .toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt)),
    );
  }

  @override
  Future<Result<void>> deleteOld(int daysOld) async {
    final cutoff = DateTime.now().subtract(Duration(days: daysOld));
    final old = _storage.values.where((n) => n.sentAt.isBefore(cutoff)).toList();
    for (final n in old) {
      _storage.remove(n.id);
    }
    return Result.success(null);
  }
}

EngagementNudgeModel createTestNudge({
  String id = 'nudge-1',
  String studentId = 'student-1',
  String nudgeType = 'revision',
  String message = 'Time to revise!',
  String severity = 'medium',
  String? topicId,
  DateTime? sentAt,
  bool wasActedUpon = false,
  DateTime? actedUponAt,
}) {
  return EngagementNudgeModel(
    id: id,
    studentId: studentId,
    nudgeType: nudgeType,
    message: message,
    severity: severity,
    topicId: topicId,
    sentAt: sentAt,
    wasActedUpon: wasActedUpon,
    actedUponAt: actedUponAt,
  );
}

void main() {
  group('EngagementNudgeRepository', () {
    late _FakeEngagementNudgeRepository repository;

    setUp(() {
      repository = _FakeEngagementNudgeRepository();
    });

    group('save', () {
      test('stores a nudge', () async {
        final nudge = createTestNudge();
        await repository.create(nudge);
        final stored = await repository.getByStudent('student-1');
        expect(stored.data!.length, 1);
        expect(stored.data!.first.message, 'Time to revise!');
      });
    });

    group('getByStudent', () {
      test('returns nudges sorted by sentAt descending', () async {
        final earlier = DateTime(2024, 1, 1);
        final later = DateTime(2024, 6, 1);
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1', sentAt: earlier));
        await repository.create(createTestNudge(
          id: 'n2', studentId: 's1', sentAt: later));
        await repository.create(createTestNudge(
          id: 'n3', studentId: 's2'));
        final result = await repository.getByStudent('s1');
        expect(result.data!.length, 2);
        expect(result.data!.first.id, 'n2');
      });

      test('returns empty list for student with no nudges', () async {
        expect((await repository.getByStudent('none')).data, isEmpty);
      });
    });

    group('getRecentByStudent', () {
      test('returns up to limit nudges sorted by sentAt descending', () async {
        for (int i = 0; i < 5; i++) {
          await repository.create(createTestNudge(
            id: 'n$i', studentId: 's1',
            sentAt: DateTime(2024, 1, 1 + i)));
        }
        final result = await repository.getRecentByStudent('s1', limit: 3);
        expect(result.data!.length, 3);
      });

      test('returns all when fewer than limit', () async {
        await repository.create(createTestNudge(id: 'n1', studentId: 's1'));
        expect((await repository.getRecentByStudent('s1')).data!.length, 1);
      });
    });

    group('getUnactedByStudent', () {
      test('returns only unacted nudges sorted by sentAt descending', () async {
        final earlier = DateTime(2024, 1, 1);
        final later = DateTime(2024, 6, 1);
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1', sentAt: earlier, wasActedUpon: true));
        await repository.create(createTestNudge(
          id: 'n2', studentId: 's1', sentAt: later));
        final result = await repository.getUnactedByStudent('s1');
        expect(result.data!.length, 1);
        expect(result.data!.first.id, 'n2');
      });

      test('returns empty when all acted upon', () async {
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1', wasActedUpon: true));
        expect((await repository.getUnactedByStudent('s1')).data, isEmpty);
      });
    });

    group('markActedUpon', () {
      test('marks nudge as acted upon', () async {
        await repository.create(createTestNudge(id: 'n1', studentId: 's1'));
        await repository.markActedUpon('n1');
        final result = await repository.getByStudent('s1');
        expect(result.data!.first.wasActedUpon, isTrue);
        expect(result.data!.first.actedUponAt, isNotNull);
      });

      test('does nothing for non-existent nudge', () async {
        await repository.markActedUpon('none');
      });
    });

    group('getTodayCount', () {
      test('returns count of nudges sent today', () async {
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1', sentAt: DateTime.now()));
        await repository.create(createTestNudge(
          id: 'n2', studentId: 's1',
          sentAt: DateTime.now().subtract(const Duration(days: 2))));
        expect((await repository.getTodayCount('s1')).data, 1);
      });

      test('returns zero when no nudges today', () async {
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1',
          sentAt: DateTime.now().subtract(const Duration(days: 1))));
        expect((await repository.getTodayCount('s1')).data, 0);
      });
    });

    group('getByType', () {
      test('returns nudges of given type sorted by sentAt descending', () async {
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1', nudgeType: 'revision',
          sentAt: DateTime(2024, 1, 1)));
        await repository.create(createTestNudge(
          id: 'n2', studentId: 's1', nudgeType: 'overwork',
          sentAt: DateTime(2024, 6, 1)));
        await repository.create(createTestNudge(
          id: 'n3', studentId: 's1', nudgeType: 'revision',
          sentAt: DateTime(2024, 3, 1)));
        final result = await repository.getByType('s1', 'revision');
        expect(result.data!.length, 2);
        expect(result.data!.first.id, 'n3');
      });

      test('returns empty for non-existent type', () async {
        await repository.create(createTestNudge(id: 'n1', studentId: 's1'));
        expect((await repository.getByType('s1', 'nonexistent')).data, isEmpty);
      });
    });

    group('deleteOld', () {
      test('deletes nudges older than given days', () async {
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1',
          sentAt: DateTime.now().subtract(const Duration(days: 10))));
        await repository.create(createTestNudge(
          id: 'n2', studentId: 's1',
          sentAt: DateTime.now().subtract(const Duration(days: 2))));
        await repository.deleteOld(7);
        final result = await repository.getByStudent('s1');
        expect(result.data!.length, 1);
        expect(result.data!.first.id, 'n2');
      });

      test('keeps all when none are old enough', () async {
        await repository.create(createTestNudge(
          id: 'n1', studentId: 's1',
          sentAt: DateTime.now().subtract(const Duration(days: 1))));
        await repository.deleteOld(7);
        expect((await repository.getByStudent('s1')).data!.length, 1);
      });
    });
  });

  group('EngagementNudgeRepository (init with real Hive)', () {
    late EngagementNudgeRepository repository;
    late String hivePath;

    setUpAll(() {
      Hive.registerAdapter(_TestEngagementNudgeAdapter());
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('nudge_repo_test_');
      hivePath = dir.path;
      Hive.init(hivePath);
      repository = EngagementNudgeRepository();
      await repository.init();
    });

    tearDown(() async {
      await repository.box.close();
      await Hive.deleteBoxFromDisk('engagement_nudges');
    });

    test('init returns failure instead of throwing on a box type mismatch',
        () async {
      await repository.box.close();
      final wrongBox = await Hive.openBox(HiveBoxNames.engagementNudges);
      final result = await repository.init();
      expect(result.isFailure, isTrue);
      await wrongBox.close();
      // Restore a correctly typed box so the shared tearDown can close it.
      expect((await repository.init()).isSuccess, isTrue);
    });

    test('init opens box and supports CRUD', () async {
      final nudge = createTestNudge(id: 'hive-1', message: 'Hive test');
      await repository.create(nudge);
      final stored = await repository.getByStudent('student-1');
      expect(stored.data, hasLength(1));
      expect(stored.data!.first.message, 'Hive test');
    });

    test('getRecentByStudent works after init', () async {
      await repository.create(createTestNudge(id: 'n1', studentId: 's1'));
      await repository.create(createTestNudge(id: 'n2', studentId: 's1'));
      expect((await repository.getRecentByStudent('s1')).data, hasLength(2));
    });

    test('markActedUpon works after init', () async {
      await repository.create(createTestNudge(id: 'm1', studentId: 's1'));
      await repository.markActedUpon('m1');
      final result = await repository.getByStudent('s1');
      expect(result.data!.first.wasActedUpon, isTrue);
    });

    test('getUnactedByStudent returns only unacted nudges', () async {
      await repository.create(createTestNudge(id: 'u1', studentId: 's1', wasActedUpon: true));
      await repository.create(createTestNudge(id: 'u2', studentId: 's1'));
      final result = await repository.getUnactedByStudent('s1');
      expect(result.data!.length, 1);
      expect(result.data!.first.id, 'u2');
    });

    test('getTodayCount returns correct count', () async {
      await repository.create(createTestNudge(id: 'tc1', studentId: 's1', sentAt: DateTime.now()));
      await repository.create(createTestNudge(id: 'tc2', studentId: 's1', sentAt: DateTime.now().subtract(const Duration(days: 5))));
      expect((await repository.getTodayCount('s1')).data, 1);
    });

    test('getByType filters by nudge type', () async {
      await repository.create(createTestNudge(id: 'bt1', studentId: 's1', nudgeType: 'revision'));
      await repository.create(createTestNudge(id: 'bt2', studentId: 's1', nudgeType: 'overwork'));
      await repository.create(createTestNudge(id: 'bt3', studentId: 's1', nudgeType: 'revision'));
      final result = await repository.getByType('s1', 'revision');
      expect(result.data!.length, 2);
    });

    test('deleteOld removes older nudges', () async {
      await repository.create(createTestNudge(id: 'do1', studentId: 's1', sentAt: DateTime.now().subtract(const Duration(days: 10))));
      await repository.create(createTestNudge(id: 'do2', studentId: 's1', sentAt: DateTime.now().subtract(const Duration(days: 2))));
      await repository.deleteOld(7);
      final remaining = await repository.getByStudent('s1');
      expect(remaining.data!.length, 1);
      expect(remaining.data!.first.id, 'do2');
    });

    test('getByStudent sorts by sentAt descending', () async {
      final early = DateTime.now().subtract(const Duration(days: 5));
      final late = DateTime.now();
      await repository.create(createTestNudge(id: 's1a', studentId: 's1', sentAt: early));
      await repository.create(createTestNudge(id: 's1b', studentId: 's1', sentAt: late));
      final result = await repository.getByStudent('s1');
      expect(result.data!.first.id, 's1b');
    });
  });

  group('EngagementNudgeRepository write-result propagation (fake box)', () {
    test('markActedUpon propagates write failure instead of masking it',
        () async {
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(
          storage: {'n1': createTestNudge(id: 'n1', studentId: 's1')},
          failWrites: true,
        ));
      final result = await repository.markActedUpon('n1');
      expect(result.isFailure, isTrue);
      expect(result.failure?.code, DataFailureCode.storagePut);
    });

    test('markActedUpon persists acted-upon flag when write succeeds',
        () async {
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(
          storage: {'n1': createTestNudge(id: 'n1', studentId: 's1')},
        ));
      final result = await repository.markActedUpon('n1');
      expect(result.isSuccess, isTrue);
      final stored = (await repository.get('n1')).data;
      expect(stored!.wasActedUpon, isTrue);
      expect(stored.actedUponAt, isNotNull);
    });

    test('markActedUpon succeeds for non-existent nudge without writing',
        () async {
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(failWrites: true));
      final result = await repository.markActedUpon('missing');
      expect(result.isSuccess, isTrue);
    });

    test('markActedUpon returns failure when box is not open', () async {
      final repository = EngagementNudgeRepository();
      final result = await repository.markActedUpon('n1');
      expect(result.isFailure, isTrue);
    });

    test('deleteOld propagates write failure instead of masking it',
        () async {
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(
          storage: {
            'old1': createTestNudge(
              id: 'old1',
              studentId: 's1',
              sentAt:
                  DateTime.now().subtract(const Duration(days: 10)),
            ),
          },
          failWrites: true,
        ));
      final result = await repository.deleteOld(7);
      expect(result.isFailure, isTrue);
      expect(result.failure?.code, DataFailureCode.storageDelete);
    });

    test('deleteOld purges past a mid-loop failure and names the stuck id '
        '(#2822)', () async {
      final old = DateTime.now().subtract(const Duration(days: 10));
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(
          storage: {
            'old1': createTestNudge(id: 'old1', studentId: 's1', sentAt: old),
            'old2': createTestNudge(id: 'old2', studentId: 's1', sentAt: old),
            'old3': createTestNudge(id: 'old3', studentId: 's1', sentAt: old),
          },
          failDeleteIds: {'old2'},
        ));
      final result = await repository.deleteOld(7);
      expect(result.isFailure, isTrue);
      expect(result.failure?.technicalDetail, contains('old2'));
      // The failure of old2 must not stop old3 from being purged.
      final remaining = (await repository.getByStudent('s1')).data!;
      expect(remaining.map((n) => n.id), ['old2']);
    });

    test('deleteOld removes old nudges and succeeds when writes succeed',
        () async {
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(
          storage: {
            'old1': createTestNudge(
              id: 'old1',
              studentId: 's1',
              sentAt:
                  DateTime.now().subtract(const Duration(days: 10)),
            ),
            'new1': createTestNudge(
              id: 'new1',
              studentId: 's1',
              sentAt:
                  DateTime.now().subtract(const Duration(days: 1)),
            ),
          },
        ));
      final result = await repository.deleteOld(7);
      expect(result.isSuccess, isTrue);
      final remaining = (await repository.getByStudent('s1')).data!;
      expect(remaining.map((n) => n.id), ['new1']);
    });

    test('deleteOld succeeds when nothing is old enough', () async {
      final repository = EngagementNudgeRepository()
        ..attachBox(_FakeNudgeBox(
          storage: {
            'new1': createTestNudge(
              id: 'new1',
              studentId: 's1',
              sentAt:
                  DateTime.now().subtract(const Duration(days: 1)),
            ),
          },
          failWrites: true,
        ));
      final result = await repository.deleteOld(7);
      expect(result.isSuccess, isTrue);
    });
  });

  group('EngagementNudgeRepository daily cap and dedupe (#1865/#1866)', () {
    EngagementNudgeRepository repoWithBox() => EngagementNudgeRepository()
      ..attachBox(_FakeNudgeBox());

    test('rejects the nudge beyond the per-day cap and stores nothing',
        () async {
      final repository = repoWithBox();
      final now = DateTime.now();
      for (var i = 0; i < EngagementNudgeRepository.maxPerStudentPerDay; i++) {
        final result = await repository.create(createTestNudge(
          id: 'capn$i', studentId: 's1', sentAt: now,
        ));
        expect(result.isSuccess, isTrue, reason: 'nudge $i is within budget');
      }

      final overCap = await repository.create(createTestNudge(
        id: 'capnover', studentId: 's1', sentAt: now,
      ));

      expect(overCap.isFailure, isTrue);
      expect(overCap.failure?.code, DataFailureCode.nudgeDailyCapReached);
      expect((await repository.getByStudent('s1')).data,
          hasLength(EngagementNudgeRepository.maxPerStudentPerDay));
      expect((await repository.getTodayCount('s1')).data,
          EngagementNudgeRepository.maxPerStudentPerDay);
      // The cap is per student: another student still has budget.
      final otherStudent = await repository.create(createTestNudge(
        id: 'capnother', studentId: 's2', sentAt: now,
      ));
      expect(otherStudent.isSuccess, isTrue);
    });

    test('the same deterministic id cannot be created twice in a day',
        () async {
      final repository = repoWithBox();
      final now = DateTime.now();

      final first = await repository.create(createTestNudge(
        id: 'overwork_20261215_s1', studentId: 's1', sentAt: now,
      ));
      final second = await repository.create(createTestNudge(
        id: 'overwork_20261215_s1', studentId: 's1', sentAt: now,
      ));

      expect(first.isSuccess, isTrue);
      expect(second.isFailure, isTrue);
      expect(second.failure?.code, DataFailureCode.duplicateNudge);
      expect((await repository.getByStudent('s1')).data, hasLength(1));
    });

    test('a re-run with a fresh millisecond id still dedupes by cause',
        () async {
      final repository = repoWithBox();
      final now = DateTime.now();

      final first = await repository.create(createTestNudge(
        id: 'revision_1000_s1_topic-a_0',
        studentId: 's1',
        topicId: 'topic-a',
        sentAt: now,
      ));
      final rerun = await repository.create(createTestNudge(
        id: 'revision_2000_s1_topic-a_0',
        studentId: 's1',
        topicId: 'topic-a',
        sentAt: now,
      ));

      expect(first.isSuccess, isTrue);
      expect(rerun.isFailure, isTrue);
      expect((await repository.getByStudent('s1')).data, hasLength(1));
    });

    test('distinct causes and topics are not deduped against each other',
        () async {
      final repository = repoWithBox();
      final now = DateTime.now();

      // Same type (overwork) but different causes: overwork vs late-night.
      expect(
        (await repository.create(createTestNudge(
          id: 'overwork_1000_s1',
          studentId: 's1',
          nudgeType: 'overwork',
          sentAt: now,
        )))
            .isSuccess,
        isTrue,
      );
      expect(
        (await repository.create(createTestNudge(
          id: 'wellbeing_1000_s1',
          studentId: 's1',
          nudgeType: 'overwork',
          sentAt: now,
        )))
            .isSuccess,
        isTrue,
      );
      // Same revision type, different topics.
      expect(
        (await repository.create(createTestNudge(
          id: 'revision_1000_s1_topic-a_0',
          studentId: 's1',
          topicId: 'topic-a',
          sentAt: now,
        )))
            .isSuccess,
        isTrue,
      );
      expect(
        (await repository.create(createTestNudge(
          id: 'revision_1000_s1_topic-b_0',
          studentId: 's1',
          topicId: 'topic-b',
          sentAt: now,
        )))
            .isSuccess,
        isTrue,
      );
      expect((await repository.getByStudent('s1')).data, hasLength(4));
    });

    test('pre-lesson nudges for distinct lessons on one topic both persist',
        () async {
      // #3753: pre-lesson reminders share the `proactive` cause, so the
      // lesson id must discriminate them - while a repeat of the same lesson
      // is still a duplicate.
      final repository = repoWithBox();
      final now = DateTime.now();

      final first = await repository.create(createTestNudge(
        id: PreLessonNudgeId.build('lesson-a', now),
        studentId: 's1',
        nudgeType: 'lessonReminder',
        topicId: 'topic-t',
        sentAt: now,
      ));
      final second = await repository.create(createTestNudge(
        id: PreLessonNudgeId.build(
            'lesson-b', now.add(const Duration(seconds: 1))),
        studentId: 's1',
        nudgeType: 'lessonReminder',
        topicId: 'topic-t',
        sentAt: now,
      ));
      final repeat = await repository.create(createTestNudge(
        id: PreLessonNudgeId.build(
            'lesson-a', now.add(const Duration(seconds: 2))),
        studentId: 's1',
        nudgeType: 'lessonReminder',
        topicId: 'topic-t',
        sentAt: now,
      ));

      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
      expect(repeat.isFailure, isTrue);
      expect(repeat.failure?.technicalDetail, contains('already recorded today'));
      expect((await repository.getByStudent('s1')).data, hasLength(2));
    });

    test('the same cause on a different calendar day is not a duplicate',
        () async {
      final repository = repoWithBox();
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      expect(
        (await repository.create(createTestNudge(
          id: 'overwork_1000_s1', studentId: 's1', sentAt: yesterday,
        )))
            .isSuccess,
        isTrue,
      );
      expect(
        (await repository.create(createTestNudge(
          id: 'overwork_2000_s1', studentId: 's1', sentAt: now,
        )))
            .isSuccess,
        isTrue,
      );
      expect((await repository.getByStudent('s1')).data, hasLength(2));
      expect((await repository.getTodayCount('s1')).data, 1);
    });

    test('overwork alert keeps a reserved slot when the shared budget is spent',
        () async {
      final repository = repoWithBox();
      final now = DateTime.now();
      for (var i = 0; i < EngagementNudgeRepository.maxPerStudentPerDay; i++) {
        final result = await repository.create(createTestNudge(
          id: 'seed${i}_1000_s1', studentId: 's1', sentAt: now,
        ));
        expect(result.isSuccess, isTrue, reason: 'seed $i is within budget');
      }

      // The shared budget is spent, but the overwork safety alert has its
      // own reserved slot: the record must persist before the warning is
      // shown, and a morning batch cannot starve it (#2799).
      final overwork = await repository.create(createTestNudge(
        id: 'overwork_${now.millisecondsSinceEpoch}_s1',
        studentId: 's1',
        nudgeType: 'overwork',
        sentAt: now,
      ));
      expect(overwork.isSuccess, isTrue);

      // Only one overwork alert per day: a second one is rejected, so a
      // recurring check cannot stack warnings either.
      final repeat = await repository.create(createTestNudge(
        id: 'overwork_${now.millisecondsSinceEpoch + 1}_s1',
        studentId: 's1',
        nudgeType: 'overwork',
        topicId: 'topic-b',
        sentAt: now,
      ));
      expect(repeat.isFailure, isTrue);
      expect(repeat.failure?.technicalDetail, contains('Overwork'));
      expect((await repository.getByStudent('s1')).data,
          hasLength(EngagementNudgeRepository.maxPerStudentPerDay + 1));
    });

    test('the reserved overwork slot does not lift the shared budget for '
        'other nudges', () async {
      final repository = repoWithBox();
      final now = DateTime.now();
      for (var i = 0; i < EngagementNudgeRepository.maxPerStudentPerDay; i++) {
        await repository.create(createTestNudge(
          id: 'seed${i}_1000_s1', studentId: 's1', sentAt: now,
        ));
      }
      await repository.create(createTestNudge(
        id: 'overwork_1000_s1',
        studentId: 's1',
        nudgeType: 'overwork',
        sentAt: now,
      ));

      final another = await repository.create(createTestNudge(
        id: 'weak_1000_s1', studentId: 's1', nudgeType: 'weakTopics', sentAt: now,
      ));
      expect(another.isFailure, isTrue);
      expect(another.failure?.technicalDetail, contains('cap'));
    });

    test('writeRejection is the single policy: duplicate, shared cap and '
        'reserved overwork slot', () {
      final now = DateTime.now();
      final overwork = createTestNudge(
        id: 'overwork_1_s1', studentId: 's1', nudgeType: 'overwork', sentAt: now,
      );
      final seeds = List.generate(
        EngagementNudgeRepository.maxPerStudentPerDay,
        (i) => createTestNudge(id: 'seed${i}_1_s1', studentId: 's1', sentAt: now),
      );

      expect(EngagementNudgeRepository.writeRejection([], overwork), isNull);
      expect(
        EngagementNudgeRepository.writeRejection(seeds, overwork),
        isNull,
        reason: 'the overwork alert owns a reserved slot',
      );
      expect(
        EngagementNudgeRepository.writeRejection([overwork], overwork),
        contains('Duplicate'),
      );
      expect(
        EngagementNudgeRepository.writeRejection(
            [overwork], createTestNudge(
              id: 'overwork_2_s1',
              studentId: 's1',
              nudgeType: 'overwork',
              topicId: 'topic-b',
              sentAt: now,
            )),
        contains('Overwork'),
        reason: 'at most one overwork alert per day',
      );
      expect(
        EngagementNudgeRepository.writeRejection(
            seeds,
            createTestNudge(id: 'weak_1_s1', studentId: 's1', sentAt: now)),
        contains('cap'),
      );
    });

    test('create returns failure (does not throw) when box is not open',
        () async {
      final repository = EngagementNudgeRepository();
      final result = await repository.create(createTestNudge(id: 'x1'));
      expect(result.isFailure, isTrue);
    });
  });

  group('EngagementNudgeRepository calendar-day window and write queue (#349)',
      () {
    EngagementNudgeRepository repoWith({
      required DateTime now,
      Map<dynamic, EngagementNudgeModel>? storage,
    }) =>
        EngagementNudgeRepository(clock: _FixedClock(now))
          ..attachBox(_FakeNudgeBox(storage: storage));

    test('a nudge stamped exactly at midnight counts toward its day',
        () async {
      final now = DateTime(2026, 7, 15, 12);
      final repository = repoWith(now: now, storage: {
        'midnight': createTestNudge(
          id: 'midnight',
          studentId: 's1',
          sentAt: DateTime(2026, 7, 15),
        ),
      });
      expect((await repository.getTodayCount('s1')).data, 1);
    });

    test('a nudge stamped at the next midnight does not count', () async {
      final now = DateTime(2026, 7, 15, 12);
      final repository = repoWith(now: now, storage: {
        'next': createTestNudge(
          id: 'next',
          studentId: 's1',
          sentAt: DateTime(2026, 7, 16),
        ),
      });
      expect((await repository.getTodayCount('s1')).data, 0);
    });

    test('a clock-skewed future nudge only counts on its own day', () async {
      final box = _FakeNudgeBox(storage: {
        'future': createTestNudge(
          id: 'future',
          studentId: 's1',
          sentAt: DateTime(2026, 7, 16, 0, 30),
        ),
      });
      for (final (now, expected) in [
        (DateTime(2026, 7, 15, 12), 0),
        (DateTime(2026, 7, 16, 12), 1),
        (DateTime(2026, 7, 17, 12), 0),
      ]) {
        final repository = EngagementNudgeRepository(clock: _FixedClock(now))
          ..attachBox(box);
        expect((await repository.getTodayCount('s1')).data, expected,
            reason: 'count on ${now.year}-${now.month}-${now.day}');
      }
    });

    test('create counts a midnight-stamped row toward the cap', () async {
      final now = DateTime(2026, 7, 15, 12);
      final repository = repoWith(now: now, storage: {
        'midnight': createTestNudge(
          id: 'midnight',
          studentId: 's1',
          sentAt: DateTime(2026, 7, 15),
        ),
        for (var i = 0; i < 3; i++)
          'n$i': createTestNudge(
            id: 'n$i',
            studentId: 's1',
            sentAt: now.subtract(const Duration(hours: 1)),
          ),
      });
      // 4 rows already today: exactly one more fits.
      expect(
        (await repository.create(
          createTestNudge(id: 'fifth', studentId: 's1', sentAt: now),
        ))
            .isSuccess,
        isTrue,
      );
      final overCap = await repository.create(
        createTestNudge(id: 'sixth', studentId: 's1', sentAt: now),
      );
      expect(overCap.isFailure, isTrue);
      expect(overCap.failure?.technicalDetail, contains('cap'));
    });

    test('a nudge stamped at the next midnight does not consume today\'s budget',
        () async {
      final now = DateTime(2026, 7, 15, 12);
      final repository = repoWith(now: now, storage: {
        for (var i = 0; i < EngagementNudgeRepository.maxPerStudentPerDay; i++)
          'tomorrow$i': createTestNudge(
            id: 'tomorrow$i',
            studentId: 's1',
            sentAt: DateTime(2026, 7, 16, 0, 0),
          ),
      });
      expect((await repository.getTodayCount('s1')).data, 0);
      expect(
        (await repository.create(
          createTestNudge(id: 'today', studentId: 's1', sentAt: now),
        ))
            .isSuccess,
        isTrue,
      );
    });

    test('two concurrent creates with four existing today write exactly one',
        () async {
      final now = DateTime(2026, 7, 15, 12);
      // The gated box holds every write open until the gate opens: without
      // serialisation both creates read the same count of four and both
      // write; with the write queue the second one re-reads after the first.
      final box = _GatedNudgeBox(storage: {
        for (var i = 0; i < 4; i++)
          'existing$i': createTestNudge(
            id: 'existing$i',
            studentId: 's1',
            sentAt: now.subtract(const Duration(hours: 1)),
          ),
      });
      final repository = EngagementNudgeRepository(clock: _FixedClock(now))
        ..attachBox(box);
      final first = repository.create(
        createTestNudge(id: 'race-a', studentId: 's1', sentAt: now),
      );
      final second = repository.create(
        createTestNudge(id: 'race-b', studentId: 's1', sentAt: now),
      );
      await Future<void>.delayed(Duration.zero);
      box.gate.complete();
      final results = await Future.wait([first, second]);

      expect(results.where((r) => r.isSuccess), hasLength(1));
      expect(results.where((r) => r.isFailure).single.failure?.technicalDetail, contains('cap'));
      expect((await repository.getTodayCount('s1')).data,
          EngagementNudgeRepository.maxPerStudentPerDay);
      expect((await repository.getByStudent('s1')).data,
          hasLength(EngagementNudgeRepository.maxPerStudentPerDay));
    });

    test('a failed create does not block later creates in the queue',
        () async {
      final now = DateTime(2026, 7, 15, 12);
      final repository = EngagementNudgeRepository(clock: _FixedClock(now));
      // No box attached: the first write fails, the queue must recover.
      final failed = await repository.create(
        createTestNudge(id: 'x1', studentId: 's1', sentAt: now),
      );
      expect(failed.isFailure, isTrue);

      repository.attachBox(_FakeNudgeBox());
      final ok = await repository.create(
        createTestNudge(id: 'x2', studentId: 's1', sentAt: now),
      );
      expect(ok.isSuccess, isTrue);
    });
  });
}

class _FixedClock implements Clock {
  _FixedClock(this.fixed);

  final DateTime fixed;

  @override
  DateTime now() => fixed;
}

/// `_FakeNudgeBox` whose writes block until [gate] completes, so a test can
/// prove whether two creates overlap or are serialised.
class _GatedNudgeBox extends _FakeNudgeBox {
  _GatedNudgeBox({super.storage});

  final Completer<void> gate = Completer<void>();

  @override
  Future<void> put(dynamic key, EngagementNudgeModel value) async {
    await gate.future;
    await super.put(key, value);
  }
}

class _TestEngagementNudgeAdapter extends TypeAdapter<EngagementNudgeModel> {
  @override
  final int typeId = 32;

  @override
  EngagementNudgeModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return EngagementNudgeModel(
      id: fields[0] as String,
      studentId: fields[1] as String,
      nudgeType: fields[2] as String,
      message: fields[3] as String,
      severity: fields[4] as String? ?? 'medium',
      topicId: fields[5] as String?,
      sentAt: fields[6] as DateTime,
      wasActedUpon: fields[7] as bool? ?? false,
      actedUponAt: fields[8] as DateTime?,
    );
  }

  @override
  void write(BinaryWriter writer, EngagementNudgeModel obj) {
    writer
      ..writeByte(9)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.studentId)
      ..writeByte(2)
      ..write(obj.nudgeType)
      ..writeByte(3)
      ..write(obj.message)
      ..writeByte(4)
      ..write(obj.severity)
      ..writeByte(5)
      ..write(obj.topicId)
      ..writeByte(6)
      ..write(obj.sentAt)
      ..writeByte(7)
      ..write(obj.wasActedUpon)
      ..writeByte(8)
      ..write(obj.actedUponAt);
  }
}

/// In-memory fake `Box<EngagementNudgeModel>` with an optional write-failure
/// mode, used to verify that write Results are propagated instead of being
/// masked as success.
class _FakeNudgeBox implements Box<EngagementNudgeModel> {
  final Map<dynamic, EngagementNudgeModel> _storage;
  final bool failWrites;
  final Set<dynamic> failDeleteIds;

  _FakeNudgeBox({
    Map<dynamic, EngagementNudgeModel>? storage,
    this.failWrites = false,
    this.failDeleteIds = const {},
  }) : _storage = Map<dynamic, EngagementNudgeModel>.of(storage ?? {});

  @override
  Iterable<EngagementNudgeModel> get values => _storage.values;

  @override
  EngagementNudgeModel? get(
          dynamic key, {EngagementNudgeModel? defaultValue}) =>
      _storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, EngagementNudgeModel value) async {
    if (failWrites) {
      throw HiveError('simulated put failure');
    }
    _storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    if (failWrites || failDeleteIds.contains(key)) {
      throw HiveError('simulated delete failure');
    }
    _storage.remove(key);
  }

  @override
  Future<int> clear() async {
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  @override
  bool get isOpen => true;

  @override
  String get name => 'engagement_nudges';

  @override
  int get length => _storage.length;

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key);

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
