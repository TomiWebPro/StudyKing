import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';

class _FakeStringBox implements Box<String> {
  final Map<String, String> _storage = {};

  @override
  String? get(dynamic key, {String? defaultValue}) =>
      _storage[key] ?? defaultValue;

  @override
  Future<void> put(dynamic key, String value) async {
    _storage[key.toString()] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _storage.remove(key.toString());
  }

  @override
  Map<dynamic, String> toMap() => Map<dynamic, String>.from(_storage);

  @override
  Iterable<String> get values => _storage.values;

  @override
  int get length => _storage.length;

  @override
  bool get isOpen => true;

  @override
  String get name => 'focus_sessions';

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key.toString());

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('FocusSessionRepository', () {
    late FocusSessionRepository repository;

    setUp(() {
      repository = FocusSessionRepository();
    });

    test('save returns failure when not initialized', () async {
      final result = await repository.save(FocusSession(
        id: 'test-1',
        studentId: 'student-1',
        startTime: DateTime(2025, 1, 1),
        endTime: DateTime(2025, 1, 1, 1),
      ));
      expect(result.isFailure, isTrue);
    });

    test('get returns failure when not initialized', () async {
      final result = await repository.get('nonexistent');
      expect(result.isFailure, isTrue);
    });

    test('getAll returns failure when not initialized', () async {
      final result = await repository.getAll();
      expect(result.isFailure, isTrue);
    });

    test('getLatest returns failure when not initialized', () async {
      final result = await repository.getLatest('student-1');
      expect(result.isFailure, isTrue);
    });

    group('getLatest per-student filtering (#1026)', () {
      late _FakeStringBox box;
      late FocusSessionRepository repo;

      FocusSession session(String id, String studentId, DateTime start) =>
          FocusSession(id: id, studentId: studentId, startTime: start);

      setUp(() {
        box = _FakeStringBox();
        repo = FocusSessionRepository()..attachBox(box);
      });

      test('returns only the requested student\'s latest session', () async {
        await repo.save(session('a-old', 'student-a', DateTime(2025, 1, 1)));
        await repo.save(session('a-new', 'student-a', DateTime(2025, 1, 3)));
        // Newest overall, but belongs to another student.
        await repo.save(session('b-new', 'student-b', DateTime(2025, 1, 5)));

        final forA = await repo.getLatest('student-a');
        expect(forA.isSuccess, isTrue);
        expect(forA.data?.data?.id, 'a-new');
        expect(forA.data?.data?.studentId, 'student-a');

        final forB = await repo.getLatest('student-b');
        expect(forB.data?.data?.id, 'b-new');
      });

      test('returns null when the student has no sessions', () async {
        await repo.save(session('a-1', 'student-a', DateTime(2025, 1, 1)));
        final result = await repo.getLatest('student-without-sessions');
        expect(result.isSuccess, isTrue);
        expect(result.data?.data, isNull);
        expect(result.data?.failedKeys, isEmpty);
      });
    });

    group('retention (#2036)', () {
      late _FakeStringBox box;
      late FocusSessionRepository repo;

      FocusSession session(String id, String studentId, DateTime start) =>
          FocusSession(id: id, studentId: studentId, startTime: start);

      setUp(() {
        box = _FakeStringBox();
        repo = FocusSessionRepository(maxSessionsPerStudent: 2)
          ..attachBox(box);
      });

      test('prunes the oldest sessions beyond the per-student cap', () async {
        await repo.save(session('a-old', 'student-a', DateTime(2025, 1, 1)));
        await repo.save(session('a-mid', 'student-a', DateTime(2025, 1, 2)));
        await repo.save(session('a-new', 'student-a', DateTime(2025, 1, 3)));

        expect(box.containsKey('a-old'), isFalse);
        expect(box.containsKey('a-mid'), isTrue);
        expect(box.containsKey('a-new'), isTrue);
      });

      test('does not prune another student\'s sessions', () async {
        await repo.save(session('b-1', 'student-b', DateTime(2025, 1, 1)));
        await repo.save(session('a-1', 'student-a', DateTime(2025, 1, 1)));
        await repo.save(session('a-2', 'student-a', DateTime(2025, 1, 2)));
        await repo.save(session('a-3', 'student-a', DateTime(2025, 1, 3)));

        expect(box.containsKey('b-1'), isTrue);
        expect(box.length, 3);
      });

      test('leaves undecodable entries alone', () async {
        await box.put('corrupt', '{not json');
        await repo.save(session('a-1', 'student-a', DateTime(2025, 1, 1)));
        await repo.save(session('a-2', 'student-a', DateTime(2025, 1, 2)));
        await repo.save(session('a-3', 'student-a', DateTime(2025, 1, 3)));

        expect(box.containsKey('corrupt'), isTrue);
        expect(box.length, 3);
      });
    });

    group('partial decode (#2622)', () {
      late _FakeStringBox box;
      late FocusSessionRepository repo;

      FocusSession session(String id, String studentId, DateTime start) =>
          FocusSession(id: id, studentId: studentId, startTime: start);

      setUp(() {
        box = _FakeStringBox();
        repo = FocusSessionRepository()..attachBox(box);
      });

      test('getAll reports the keys it could not decode', () async {
        await repo.save(session('ok', 'student-a', DateTime(2025, 1, 1)));
        await box.put('corrupt', '{not json');

        final result = await repo.getAll();

        expect(result.isSuccess, isTrue);
        final partial = result.data!;
        expect(partial.data.map((s) => s.id), ['ok']);
        expect(partial.failedKeys, ['corrupt']);
        expect(partial.isPartial, isTrue);
      });

      test('a corrupt newest record is distinguishable from no sessions',
          () async {
        await repo.save(session('older', 'student-a', DateTime(2025, 1, 1)));
        await box.put('newest-corrupt', '{"id": "broken"');

        final partial = (await repo.getLatest('student-a')).data!;

        // The caller still gets the latest readable session, plus the
        // identity of the records that may be newer. failedKeys is
        // box-wide (a corrupt record has no readable student id), so
        // any caller sharing the box sees that the read is incomplete.
        expect(partial.data?.id, 'older');
        expect(partial.failedKeys, contains('newest-corrupt'));

        // On a clean box the same lookup is unambiguous: null data with
        // no failed keys means "no sessions", not "unreadable sessions".
        final cleanRepo = FocusSessionRepository()..attachBox(_FakeStringBox());
        final noSessions = (await cleanRepo.getLatest('student-a')).data!;
        expect(noSessions.data, isNull);
        expect(noSessions.failedKeys, isEmpty);
      });

      test('only corrupt records: latest is null but the loss is visible',
          () async {
        await box.put('corrupt', 'not json at all');

        final partial = (await repo.getLatest('student-a')).data!;

        expect(partial.data, isNull);
        expect(partial.failedKeys, ['corrupt']);
      });
    });

    test('Session model toJson/fromJson round-trip', () {
      final now = DateTime(2025, 6, 1, 10, 30);
      final session = FocusSession(
        id: 'roundtrip-1',
        studentId: 'student-1',
        startTime: now,
        endTime: now.add(const Duration(hours: 1)),
        durationMinutes: 60,
        questionsAnswered: 20,
        correctAnswers: 15,
        accuracy: 0.75,
        sessionType: FocusSessionType.freeFocus,
        subjectIds: ['subj-1'],
        masteryChanges: {'subj-1': 0.05},
      );
      final json = session.toJson();
      final restored = FocusSession.fromJson(json);

      expect(restored.id, session.id);
      expect(restored.studentId, session.studentId);
      expect(restored.startTime, session.startTime);
      expect(restored.endTime, session.endTime);
      expect(restored.durationMinutes, session.durationMinutes);
      expect(restored.questionsAnswered, session.questionsAnswered);
      expect(restored.correctAnswers, session.correctAnswers);
      expect(restored.accuracy, session.accuracy);
      expect(restored.sessionType, session.sessionType);
    });

    test('Session model toJson without optional fields', () {
      final now = DateTime(2025, 6, 1, 10, 30);
      final session = FocusSession(
        id: 'minimal-1',
        studentId: 'student-1',
        startTime: now,
      );
      final json = session.toJson();
      final restored = FocusSession.fromJson(json);

      expect(restored.id, 'minimal-1');
      expect(restored.startTime, now);
      expect(restored.endTime, isNull);
    });

    test('Session model has correct default values', () {
      final session = FocusSession(
        id: 'defaults-1',
        studentId: 'student-1',
        startTime: DateTime(2025, 6, 1),
      );
      expect(session.durationMinutes, 25);
      expect(session.questionsAnswered, 0);
      expect(session.correctAnswers, 0);
      expect(session.accuracy, 0.0);
      expect(session.sessionType, FocusSessionType.spacedRepetition);
      expect(session.subjectIds, isEmpty);
    });
  });

  group('getAll with corrupt entries', () {
    late Directory dir;
    late FocusSessionRepository repo;
    late Box<String> box;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('focus_session_repo_');
      Hive.init(dir.path);
      await HiveInitializer.initialize();
      repo = FocusSessionRepository();
      expect((await repo.init()).isSuccess, isTrue);
      box = Hive.box<String>(HiveBoxNames.focusSessions);
      await box.clear();
    });

    tearDown(() async {
      await HiveInitializer.closeAll();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });

    String validJson(String id, DateTime startTime) => jsonEncode(
      FocusSession(id: id, studentId: 'student-1', startTime: startTime).toJson(),
    );

    test('surfaces a corrupt entry via failedKeys (never silent)', () async {
      await box.put('good-1', validJson('good-1', DateTime(2025, 1, 2)));
      await box.put('corrupt-1', 'not-json{{');
      await box.put('good-2', validJson('good-2', DateTime(2025, 1, 1)));

      final result = await repo.getAll();

      expect(result.isSuccess, isTrue);
      expect(result.data!.failedKeys, contains('corrupt-1'));
      // Deliberately retained: a corrupt record has no readable student id,
      // so deleting it could destroy another student's history (_prune doc).
      expect(box.containsKey('corrupt-1'), isTrue);
      final after = await repo.getAll();
      expect(after.data!.data.map((s) => s.id), ['good-1', 'good-2']);
    });

    test('surfaces a non-map JSON entry as failure', () async {
      await box.put('good-1', validJson('good-1', DateTime(2025, 1, 2)));
      await box.put('bad-list', '[]');

      final result = await repo.getAll();

      expect(result.isSuccess, isTrue);
      expect(result.data!.failedKeys, contains('bad-list'));
    });

    test('returns success sorted by start time when all entries decode', () async {
      await box.put('good-2', validJson('good-2', DateTime(2025, 1, 1)));
      await box.put('good-1', validJson('good-1', DateTime(2025, 1, 2)));

      final result = await repo.getAll();

      expect(result.isSuccess, isTrue);
      expect(result.data!.data.map((s) => s.id), ['good-1', 'good-2']);
    });
  });
}
