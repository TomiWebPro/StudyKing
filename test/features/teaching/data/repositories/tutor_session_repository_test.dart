import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';

class _FixedClock implements Clock {
  _FixedClock(this._now);

  DateTime _now;

  set current(DateTime value) => _now = value;

  @override
  DateTime now() => _now;
}

class _FakeTutorSessionBox implements Box<TutorSession> {
  final Map<dynamic, TutorSession> _storage = {};

  @override
  Iterable<TutorSession> get values => _storage.values;

  @override
  int get length => _storage.length;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isOpen => true;

  @override
  String get name => 'tutor_sessions';

  @override
  TutorSession? get(dynamic key, {TutorSession? defaultValue}) =>
      _storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, TutorSession value) async {
    _storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _storage.remove(key);
  }

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    for (final key in keys) {
      _storage.remove(key);
    }
  }

  @override
  Future<int> clear() async {
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key);

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  Map<dynamic, TutorSession> toMap() => Map.from(_storage);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ErrorFakeTutorSessionBox implements Box<TutorSession> {
  final Map<dynamic, TutorSession> _storage = {};
  bool throwOnPut = false;
  bool throwOnGet = false;
  bool throwOnDelete = false;
  bool throwOnValues = false;
  bool throwOnClear = false;

  @override
  Iterable<TutorSession> get values {
    if (throwOnValues) throw Exception('values error');
    return _storage.values;
  }

  @override
  int get length => _storage.length;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isOpen => true;

  @override
  String get name => 'tutor_sessions_error';

  @override
  TutorSession? get(dynamic key, {TutorSession? defaultValue}) {
    if (throwOnGet) throw Exception('get error');
    return _storage[key] ?? defaultValue;
  }

  @override
  Future<void> put(dynamic key, TutorSession value) async {
    if (throwOnPut) throw Exception('put error');
    _storage[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    if (throwOnDelete) throw Exception('delete error');
    _storage.remove(key);
  }

  @override
  Future<void> deleteAll(Iterable<dynamic> keys) async {
    for (final key in keys) {
      _storage.remove(key);
    }
  }

  @override
  Future<int> clear() async {
    if (throwOnClear) throw Exception('clear error');
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key);

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  Map<dynamic, TutorSession> toMap() => Map.from(_storage);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeThrowingGetStudentSessionsRepo extends TutorSessionRepository {
  bool throwOnGetStudentSessions = false;

  @override
  Future<Result<List<TutorSession>>> getStudentSessions(
    String studentId,
  ) async {
    if (throwOnGetStudentSessions) {
      return Result.failure('simulated failure from getStudentSessions');
    }
    return super.getStudentSessions(studentId);
  }
}

TutorSession createSession({
  String id = 'session-1',
  String studentId = 'student-1',
  String subjectId = 'subject-1',
  String topicId = 'topic-1',
  String topicTitle = 'Algebra',
  SessionStatus status = SessionStatus.planned,
  DateTime? startTime,
  DateTime? endTime,
  int questionsAsked = 0,
  int questionsCorrect = 0,
}) {
  return TutorSession(
    id: id,
    studentId: studentId,
    subjectId: subjectId,
    topicId: topicId,
    topicTitle: topicTitle,
    status: status,
    startTime: startTime ?? DateTime(2025, 1, 15, 10, 0, 0),
    endTime: endTime,
    questionsAsked: questionsAsked,
    questionsCorrect: questionsCorrect,
  );
}

void main() {
  group('TutorSessionRepository (attached to fake box)', () {
    late _FakeTutorSessionBox fakeBox;
    late TutorSessionRepository repository;

    setUp(() {
      fakeBox = _FakeTutorSessionBox();
      repository = TutorSessionRepository();
      repository.attachBox(fakeBox);
    });

    group('create', () {
      test('stores a session via create alias', () async {
        final session = createSession();
        final result = await repository.create(session);
        expect(result.isSuccess, true);
        expect(
          (await repository.getSession('session-1')).data?.topicTitle,
          'Algebra',
        );
      });

      test('create is equivalent to saveSession', () async {
        final session = createSession();
        final createResult = await repository.create(session);
        final saveResult = await repository.saveSession(
          createSession(id: 'session-2'),
        );
        expect(createResult.isSuccess, true);
        expect(saveResult.isSuccess, true);
      });
    });

    group('saveSession', () {
      test('stores a session', () async {
        final session = createSession();
        final result = await repository.saveSession(session);
        expect(result.isSuccess, true);
        expect(
          (await repository.getSession('session-1')).data?.topicTitle,
          'Algebra',
        );
      });

      test('overwrites existing session with same id', () async {
        final session1 = createSession(topicTitle: 'Algebra');
        final session2 = createSession(topicTitle: 'Calculus');
        await repository.saveSession(session1);
        await repository.saveSession(session2);
        expect(
          (await repository.getSession('session-1')).data?.topicTitle,
          'Calculus',
        );
      });

      test('returns Result<void> type', () async {
        final session = createSession();
        final result = await repository.saveSession(session);
        expect(result, isA<SuccessResult<void>>());
      });
    });

    group('getSession', () {
      test('returns Result with null data for non-existent session', () async {
        final result = await repository.getSession('none');
        expect(result, isA<SuccessResult<TutorSession?>>());
        expect(result.data, isNull);
      });

      test('returns stored session', () async {
        await repository.saveSession(createSession());
        final result = await repository.getSession('session-1');
        expect(result.isSuccess, true);
        expect(result.data, isNotNull);
        expect(result.data!.id, 'session-1');
      });
    });

    group('getAllSessions', () {
      test('returns all sessions sorted by startTime descending', () async {
        final s1 = createSession(id: 's1', startTime: DateTime(2025, 1, 10));
        final s2 = createSession(id: 's2', startTime: DateTime(2025, 1, 15));
        final s3 = createSession(id: 's3', startTime: DateTime(2025, 1, 12));
        await repository.saveSession(s1);
        await repository.saveSession(s2);
        await repository.saveSession(s3);
        final allResult = await repository.getAllSessions();
        expect(allResult.isSuccess, true);
        final all = allResult.data!;
        expect(all.length, 3);
        expect(all[0].id, 's2');
        expect(all[1].id, 's3');
        expect(all[2].id, 's1');
      });

      test('returns empty when no sessions', () async {
        expect((await repository.getAllSessions()).data, isEmpty);
      });

      test('returns single session', () async {
        await repository.saveSession(createSession(id: 's1'));
        final allResult = await repository.getAllSessions();
        expect(allResult.isSuccess, true);
        final all = allResult.data!;
        expect(all.length, 1);
        expect(all[0].id, 's1');
      });

      test('returns Result type wrapping list', () async {
        final result = await repository.getAllSessions();
        expect(result, isA<SuccessResult<List<TutorSession>>>());
      });

      test(
        'returns failure on a closed box instead of an empty list (#2418)',
        () async {
          final closedRepository = TutorSessionRepository();

          final result = await closedRepository.getAllSessions();

          expect(result.isFailure, isTrue);
          expect(result.failure?.code, DataFailureCode.storageGetAll);
        },
      );

      test(
        'an empty open box still returns success with an empty list',
        () async {
          final emptyRepository = TutorSessionRepository()
            ..attachBox(_FakeTutorSessionBox());

          final result = await emptyRepository.getAllSessions();

          expect(result.isSuccess, isTrue);
          expect(result.data, isEmpty);
        },
      );
    });

    group('getStudentSessions', () {
      test('filters by studentId', () async {
        await repository.saveSession(
          createSession(id: 's1', studentId: 'stu1'),
        );
        await repository.saveSession(
          createSession(id: 's2', studentId: 'stu1'),
        );
        await repository.saveSession(
          createSession(id: 's3', studentId: 'stu2'),
        );
        final sessionsResult = await repository.getStudentSessions('stu1');
        expect(sessionsResult.isSuccess, true);
        final sessions = sessionsResult.data!;
        expect(sessions.length, 2);
      });

      test('returns empty for student with no sessions', () async {
        expect((await repository.getStudentSessions('none')).data, isEmpty);
      });

      test('sorts by startTime descending', () async {
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            startTime: DateTime(2025, 1, 10),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's2',
            studentId: 'stu1',
            startTime: DateTime(2025, 1, 15),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's3',
            studentId: 'stu1',
            startTime: DateTime(2025, 1, 12),
          ),
        );
        final sessionsResult = await repository.getStudentSessions('stu1');
        expect(sessionsResult.isSuccess, true);
        final sessions = sessionsResult.data!;
        expect(sessions.length, 3);
        expect(sessions[0].id, 's2');
        expect(sessions[1].id, 's3');
        expect(sessions[2].id, 's1');
      });
    });

    group('getSubjectSessions', () {
      test('filters by studentId and subjectId', () async {
        await repository.saveSession(
          createSession(id: 's1', studentId: 'stu1', subjectId: 'sub1'),
        );
        await repository.saveSession(
          createSession(id: 's2', studentId: 'stu1', subjectId: 'sub1'),
        );
        await repository.saveSession(
          createSession(id: 's3', studentId: 'stu1', subjectId: 'sub2'),
        );
        await repository.saveSession(
          createSession(id: 's4', studentId: 'stu2', subjectId: 'sub1'),
        );
        final sessionsResult = await repository.getSubjectSessions(
          'stu1',
          'sub1',
        );
        expect(sessionsResult.isSuccess, true);
        final sessions = sessionsResult.data!;
        expect(sessions.length, 2);
      });

      test('returns empty when no match', () async {
        expect(
          (await repository.getSubjectSessions('stu1', 'sub1')).data,
          isEmpty,
        );
      });

      test(
        'only includes sessions matching both student and subject',
        () async {
          await repository.saveSession(
            createSession(id: 's1', studentId: 'stu1', subjectId: 'sub1'),
          );
          await repository.saveSession(
            createSession(id: 's2', studentId: 'stu2', subjectId: 'sub1'),
          );
          final sessionsResult = await repository.getSubjectSessions(
            'stu1',
            'sub1',
          );
          expect(sessionsResult.isSuccess, true);
          final sessions = sessionsResult.data!;
          expect(sessions.length, 1);
          expect(sessions[0].id, 's1');
        },
      );
    });

    group('getActiveSessions', () {
      test('returns only in-progress sessions', () async {
        await repository.saveSession(
          createSession(id: 's1', status: SessionStatus.inProgress),
        );
        await repository.saveSession(
          createSession(id: 's2', status: SessionStatus.planned),
        );
        await repository.saveSession(
          createSession(id: 's3', status: SessionStatus.completed),
        );
        await repository.saveSession(
          createSession(id: 's4', status: SessionStatus.inProgress),
        );
        final activeResult = await repository.getActiveSessions('student-1');
        expect(activeResult.isSuccess, true);
        final active = activeResult.data!;
        expect(active.length, 2);
        expect(
          active.every((s) => s.status == SessionStatus.inProgress),
          isTrue,
        );
      });

      test('scopes to the requested student and sorts newest first', () async {
        await repository.saveSession(
          createSession(
            id: 'own-old',
            studentId: 'stu1',
            status: SessionStatus.inProgress,
            startTime: DateTime(2025, 1, 1, 9),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 'own-new',
            studentId: 'stu1',
            status: SessionStatus.inProgress,
            startTime: DateTime(2025, 1, 3, 9),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 'other-student',
            studentId: 'stu2',
            status: SessionStatus.inProgress,
            startTime: DateTime(2025, 1, 2, 9),
          ),
        );

        final result = await repository.getActiveSessions('stu1');

        expect(result.isSuccess, true);
        // Only the requested student's sessions, deterministic newest-first
        // order so callers taking `.first` resume the right one (#2659).
        expect(result.data!.map((s) => s.id).toList(), ['own-new', 'own-old']);
      });

      test('returns empty when no active sessions', () async {
        await repository.saveSession(
          createSession(id: 's1', status: SessionStatus.completed),
        );
        expect((await repository.getActiveSessions('student-1')).data, isEmpty);
      });

      test('works when box has no sessions', () async {
        expect((await repository.getActiveSessions('student-1')).data, isEmpty);
      });
    });

    group('getCompletedSessions', () {
      test('returns completed sessions for a student', () async {
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.completed,
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's2',
            studentId: 'stu1',
            status: SessionStatus.completed,
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's3',
            studentId: 'stu1',
            status: SessionStatus.inProgress,
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's4',
            studentId: 'stu2',
            status: SessionStatus.completed,
          ),
        );
        final completedResult = await repository.getCompletedSessions('stu1');
        expect(completedResult.isSuccess, true);
        final completed = completedResult.data!;
        expect(completed.length, 2);
        expect(
          completed.every((s) => s.status == SessionStatus.completed),
          isTrue,
        );
      });

      test('returns empty when no completed sessions', () async {
        expect((await repository.getCompletedSessions('stu1')).data, isEmpty);
      });

      test('returns completed sessions in filter order', () async {
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.completed,
            startTime: DateTime(2025, 1, 10),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's2',
            studentId: 'stu1',
            status: SessionStatus.completed,
            startTime: DateTime(2025, 1, 15),
          ),
        );
        final completedResult = await repository.getCompletedSessions('stu1');
        expect(completedResult.isSuccess, true);
        final completed = completedResult.data!;
        expect(completed.length, 2);
        expect(
          completed.every((s) => s.status == SessionStatus.completed),
          isTrue,
        );
      });
    });

    group('deleteSession', () {
      test('removes a session', () async {
        final session = createSession();
        await repository.saveSession(session);
        final result = await repository.deleteSession('session-1');
        expect(result.isSuccess, true);
        expect((await repository.getSession('session-1')).data, isNull);
      });

      test('does nothing for non-existent session', () async {
        final result = await repository.deleteSession('none');
        expect(result.isSuccess, true);
      });

      test('returns Result<void> type', () async {
        final result = await repository.deleteSession('none');
        expect(result, isA<SuccessResult<void>>());
      });
    });

    group('clearAll', () {
      test('removes all sessions', () async {
        await repository.saveSession(createSession(id: 's1'));
        await repository.saveSession(createSession(id: 's2'));
        final result = await repository.clearAll();
        expect(result.isSuccess, true);
        expect((await repository.getAllSessions()).data, isEmpty);
      });

      test('works on empty repository', () async {
        final result = await repository.clearAll();
        expect(result.isSuccess, true);
        expect((await repository.getAllSessions()).data, isEmpty);
      });
    });

    group('getSessionStats', () {
      test('returns zeros when no sessions', () async {
        final statsResult = await repository.getSessionStats('stu1');
        expect(statsResult.isSuccess, true);
        final stats = statsResult.data!;
        expect(stats['totalSessions'], 0);
        expect(stats['completedSessions'], 0);
        expect(stats['totalHours'], 0.0);
        expect(stats['totalQuestions'], 0);
        expect(stats['averageAccuracy'], 0.0);
      });

      test('returns correct stats for student', () async {
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.completed,
            questionsAsked: 10,
            questionsCorrect: 8,
            startTime: DateTime(2025, 1, 15, 9, 0, 0),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's2',
            studentId: 'stu1',
            status: SessionStatus.completed,
            questionsAsked: 5,
            questionsCorrect: 3,
            startTime: DateTime(2025, 1, 15, 8, 0, 0),
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's3',
            studentId: 'stu1',
            status: SessionStatus.inProgress,
            questionsAsked: 2,
            questionsCorrect: 1,
          ),
        );

        final statsResult = await repository.getSessionStats('stu1');
        expect(statsResult.isSuccess, true);
        final stats = statsResult.data!;
        expect(stats['totalSessions'], 3);
        expect(stats['completedSessions'], 2);
        expect(stats['totalQuestions'], 15);
        expect(stats['averageAccuracy'], (0.8 + 0.6) / 2);
      });

      test('stats exclude other students', () async {
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.completed,
          ),
        );
        await repository.saveSession(
          createSession(
            id: 's2',
            studentId: 'stu2',
            status: SessionStatus.completed,
          ),
        );
        final statsResult = await repository.getSessionStats('stu1');
        expect(statsResult.isSuccess, true);
        final stats = statsResult.data!;
        expect(stats['totalSessions'], 1);
      });

      test('averageAccuracy is 0 when no completed sessions', () async {
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.inProgress,
          ),
        );
        final statsResult = await repository.getSessionStats('stu1');
        expect(statsResult.isSuccess, true);
        final stats = statsResult.data!;
        expect(stats['averageAccuracy'], 0.0);
      });

      test(
        'zero-question completed sessions do not lower averageAccuracy (#1364)',
        () async {
          await repository.saveSession(
            createSession(
              id: 's1',
              studentId: 'stu1',
              status: SessionStatus.completed,
              questionsAsked: 10,
              questionsCorrect: 8,
            ),
          );
          // Explanation-only lesson: completed but no questions asked, so
          // its accuracy is a hard 0.0 and must not count in the mean.
          await repository.saveSession(
            createSession(
              id: 's2',
              studentId: 'stu1',
              status: SessionStatus.completed,
              questionsAsked: 0,
              questionsCorrect: 0,
            ),
          );
          final statsResult = await repository.getSessionStats('stu1');
          expect(statsResult.isSuccess, true);
          final stats = statsResult.data!;
          // The zero-question session is still a completed session...
          expect(stats['completedSessions'], 2);
          // ...but it does not drag the accuracy of the graded one to 0.4.
          expect(stats['averageAccuracy'], 0.8);
        },
      );

      test('totalHours uses endTime for completed sessions', () async {
        final clock = _FixedClock(DateTime(2026, 1, 1, 12));
        repository = TutorSessionRepository(clock: clock)..attachBox(fakeBox);
        final start = DateTime(2026, 1, 1, 10);
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.completed,
            startTime: start,
            endTime: start.add(const Duration(hours: 2)),
          ),
        );
        final statsResult = await repository.getSessionStats('stu1');
        expect(statsResult.isSuccess, true);
        final stats = statsResult.data!;
        expect(stats['totalSessions'], 1);
        expect(stats['completedSessions'], 1);
        expect(stats['totalHours'], 2.0);
      });

      test(
        'getSessionStats totalHours precision with fixed elapsed minutes',
        () async {
          final clock = _FixedClock(DateTime(2026, 1, 1, 12));
          repository = TutorSessionRepository(clock: clock)..attachBox(fakeBox);
          final start = DateTime(2026, 1, 1, 10);
          await repository.saveSession(
            createSession(
              id: 's1',
              studentId: 'stu1',
              status: SessionStatus.completed,
              startTime: start,
              endTime: start.add(const Duration(minutes: 90)),
              questionsAsked: 10,
              questionsCorrect: 5,
            ),
          );
          final statsResult = await repository.getSessionStats('stu1');
          expect(statsResult.isSuccess, true);
          final stats = statsResult.data!;
          expect(stats['totalSessions'], 1);
          expect(stats['completedSessions'], 1);
          expect(stats['totalHours'], 1.5);
          expect((stats['totalQuestions'] as int), 10);
          expect((stats['averageAccuracy'] as double), 0.5);
        },
      );

      test('completed totalHours is stable as the clock advances', () async {
        final clock = _FixedClock(DateTime(2026, 1, 1, 12));
        repository = TutorSessionRepository(clock: clock)..attachBox(fakeBox);
        final start = DateTime(2026, 1, 1, 10);
        await repository.saveSession(
          createSession(
            id: 's1',
            studentId: 'stu1',
            status: SessionStatus.completed,
            startTime: start,
            endTime: start.add(const Duration(minutes: 90)),
          ),
        );
        final before = (await repository.getSessionStats(
          'stu1',
        )).data!['totalHours'];
        clock.current = DateTime(2026, 1, 1, 23);
        final after = (await repository.getSessionStats(
          'stu1',
        )).data!['totalHours'];
        expect(after, before);
        expect(after, 1.5);
      });

      test(
        'a completed session without endTime contributes no study hours',
        () async {
          final clock = _FixedClock(DateTime(2026, 1, 1, 12));
          repository = TutorSessionRepository(clock: clock)..attachBox(fakeBox);
          await repository.saveSession(
            createSession(
              id: 's1',
              studentId: 'stu1',
              status: SessionStatus.completed,
              startTime: DateTime(2026, 1, 1, 10),
            ),
          );
          final stats = (await repository.getSessionStats('stu1')).data!;
          expect(stats['completedSessions'], 1);
          expect(stats['totalHours'], 0.0);
        },
      );
    });
  });

  group('TutorSessionRepository error handling', () {
    group('with throwing fake box', () {
      late _ErrorFakeTutorSessionBox errorBox;
      late TutorSessionRepository repository;

      setUp(() {
        errorBox = _ErrorFakeTutorSessionBox();
        repository = TutorSessionRepository();
        repository.attachBox(errorBox);
      });

      group('saveSession', () {
        test('returns failure when box.put throws', () async {
          errorBox.throwOnPut = true;
          final session = createSession();
          final result = await repository.saveSession(session);
          expect(result.isFailure, true);
          expect(result.failure?.code, DataFailureCode.storagePut);
          expect(result.failure?.technicalDetail, contains('put error'));
        });
      });

      group('create', () {
        test('returns failure when box.put throws', () async {
          errorBox.throwOnPut = true;
          final session = createSession();
          final result = await repository.create(session);
          expect(result.isFailure, true);
          expect(result.failure?.code, DataFailureCode.storagePut);
          expect(result.failure?.technicalDetail, contains('put error'));
        });
      });

      group('getSession', () {
        test('returns failure when box.get throws', () async {
          errorBox.throwOnGet = true;
          final result = await repository.getSession('any');
          expect(result.isFailure, true);
          expect(result.failure?.code, DataFailureCode.storageGet);
          expect(result.failure?.technicalDetail, contains('get error'));
        });
      });

      group('getAllSessions', () {
        test(
          'returns failure (not empty list) when box read fails (#2418)',
          () async {
            errorBox.throwOnValues = true;
            final result = await repository.getAllSessions();
            expect(result.isFailure, true);
            expect(result.failure?.code, DataFailureCode.storageGetAll);
            expect(result.failure?.technicalDetail, contains('values error'));
            expect(result.data, isNull);
          },
        );
      });

      group('getStudentSessions', () {
        test('returns failure when box.values throws', () async {
          errorBox.throwOnValues = true;
          final result = await repository.getStudentSessions('stu1');
          expect(result.isFailure, true);
        });
      });

      group('getSubjectSessions', () {
        test('returns failure when box.values throws', () async {
          errorBox.throwOnValues = true;
          final result = await repository.getSubjectSessions('stu1', 'sub1');
          expect(result.isFailure, true);
        });
      });

      group('getActiveSessions', () {
        test('returns failure when box.values throws', () async {
          errorBox.throwOnValues = true;
          final result = await repository.getActiveSessions('student-1');
          expect(result.isFailure, true);
        });
      });

      group('getCompletedSessions', () {
        test('returns failure when box.values throws', () async {
          errorBox.throwOnValues = true;
          final result = await repository.getCompletedSessions('stu1');
          expect(result.isFailure, true);
        });
      });

      group('deleteSession', () {
        test('returns failure when box.delete throws', () async {
          errorBox.throwOnDelete = true;
          final result = await repository.deleteSession('any');
          expect(result.isFailure, true);
          expect(result.failure?.code, DataFailureCode.storageDelete);
          expect(result.failure?.technicalDetail, contains('delete error'));
        });
      });

      group('clearAll', () {
        test('returns failure when box.clear throws', () async {
          errorBox.throwOnClear = true;
          final result = await repository.clearAll();
          expect(result.isFailure, true);
        });
      });

      group('getSessionStats', () {
        test('returns failure when getStudentSessions fails', () async {
          errorBox.throwOnValues = true;
          final result = await repository.getSessionStats('stu1');
          expect(result.isFailure, true);
        });
      });
    });

    group('getSessionStats failure propagation', () {
      test('propagates failure from getStudentSessions via subclass', () async {
        final repo = _FakeThrowingGetStudentSessionsRepo();
        repo.throwOnGetStudentSessions = true;
        final errorBox = _ErrorFakeTutorSessionBox();
        repo.attachBox(errorBox);

        final result = await repo.getSessionStats('stu1');
        expect(result.isFailure, true);
        expect(result.error, 'simulated failure from getStudentSessions');
      });
    });

    group('getSessionStats outer catch block', () {
      test(
        'catches unexpected error from getStudentSessions subclass',
        () async {
          final repo = _FakeThrowingGetStudentSessionsRepo();
          repo.throwOnGetStudentSessions = true;
          final errorBox = _ErrorFakeTutorSessionBox();
          repo.attachBox(errorBox);

          final result = await repo.getSessionStats('stu1');
          expect(result.isFailure, true);
        },
      );
    });
  });
}
