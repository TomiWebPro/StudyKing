import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_type.dart';
import 'package:studyking/features/focus_mode/data/repositories/focus_session_repository.dart';
import 'package:studyking/features/sessions/data/adapters/session_adapter.dart';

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
      final result = await repository.save(
        FocusSession(
          id: 'test-1',
          studentId: 'student-1',
          startTime: DateTime(2025, 1, 1),
          endTime: DateTime(2025, 1, 1, 1),
        ),
      );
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
        expect(forA.data?.id, 'a-new');
        expect(forA.data?.studentId, 'student-a');

        final forB = await repo.getLatest('student-b');
        expect(forB.data?.id, 'b-new');
      });

      test('returns null when the student has no sessions', () async {
        await repo.save(session('a-1', 'student-a', DateTime(2025, 1, 1)));
        final result = await repo.getLatest('student-without-sessions');
        expect(result.isSuccess, isTrue);
        expect(result.data, isNull);
      });
    });

    group('sessions_typed mirroring (#1724)', () {
      late Directory dir;
      late Box<String> focusBox;
      late Box<Session> typedBox;
      late FocusSessionRepository realRepo;

      setUp(() async {
        dir = await Directory.systemTemp.createTemp('focus_repo_mirror_');
        Hive.init(dir.path);
        if (!Hive.isAdapterRegistered(36)) {
          Hive.registerAdapter(SessionAdapter());
        }
        focusBox = await Hive.openBox<String>(HiveBoxNames.focusSessions);
        typedBox = await Hive.openBox<Session>(HiveBoxNames.sessionsTyped);
        realRepo = FocusSessionRepository()..attachBox(focusBox);
      });

      tearDown(() async {
        await Hive.close();
        Hive.resetAdapters();
        await dir.delete(recursive: true);
      });

      test(
        'save mirrors the focus session into sessions_typed immediately',
        () async {
          final start = DateTime(2025, 1, 15, 10);
          final result = await realRepo.save(
            FocusSession(
              id: 'fs-1',
              studentId: 'stu-1',
              startTime: start,
              endTime: start.add(const Duration(minutes: 30)),
              durationMinutes: 30,
              questionsAnswered: 5,
              correctAnswers: 4,
            ),
          );

          expect(result.isSuccess, isTrue);
          expect(focusBox.containsKey('fs-1'), isTrue);
          final mirrored = typedBox.get('fs-1');
          expect(mirrored, isNotNull);
          expect(mirrored!.type, SessionType.focus);
          expect(mirrored.studentId, 'stu-1');
          expect(mirrored.plannedDurationMinutes, 30);
          expect(
            mirrored.actualDurationMs,
            const Duration(minutes: 30).inMilliseconds,
          );
          expect(mirrored.questionsAnswered, 5);
          expect(mirrored.correctAnswers, 4);
          expect(mirrored.completed, isTrue);
        },
      );

      test('re-saving the same id upserts the mirrored row', () async {
        final start = DateTime(2025, 1, 15, 10);
        await realRepo.save(
          FocusSession(id: 'fs-2', studentId: 'stu-1', startTime: start),
        );
        expect(typedBox.get('fs-2')?.completed, isFalse);

        await realRepo.save(
          FocusSession(
            id: 'fs-2',
            studentId: 'stu-1',
            startTime: start,
            endTime: start.add(const Duration(minutes: 25)),
            correctAnswers: 9,
          ),
        );

        final mirrored = typedBox.get('fs-2');
        expect(mirrored?.completed, isTrue);
        expect(mirrored?.correctAnswers, 9);
        expect(typedBox.length, 1);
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
}
