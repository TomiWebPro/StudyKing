import 'dart:io';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/teaching/data/adapters/lesson_recap_adapter.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';
import 'package:studyking/features/teaching/data/repositories/lesson_recap_repository.dart';

class FakeLessonRecapRepository extends LessonRecapRepository {
  final Map<String, LessonRecapModel> _store = {};
  bool open = true;
  bool failOnGetAll = false;
  bool failOnDelete = false;

  @override
  bool get isOpen => open;

  @override
  Future<void> openBox(String boxName) async => open = true;

  @override
  Future<Result<void>> saveRecap(LessonRecapModel recap) async {
    _store[recap.id] = recap;
    return Result.success(null);
  }

  @override
  Future<Result<List<LessonRecapModel>>> getAll() async {
    if (failOnGetAll) return Result.failure('simulated getAll failure');
    return Result.success(_store.values.toList());
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (failOnDelete) return Result.failure('simulated delete failure');
    _store.remove(key);
    return Result.success(null);
  }
  // getBySession / getByLesson / getStudentRecaps / deleteForSession are
  // inherited from LessonRecapRepository so tests exercise the real logic
  // against this in-memory store.
}

LessonRecapModel makeRecap({
  String id = 'r1',
  String sessionId = 's1',
  String? lessonId,
  String studentId = 'student-1',
  double accuracy = 0.5,
  int correctCount = 2,
  int questionCount = 4,
  int participationMessages = 8,
  DateTime? generatedAt,
}) {
  return LessonRecapModel(
    id: id,
    sessionId: sessionId,
    lessonId: lessonId,
    studentId: studentId,
    subjectId: 'subj-1',
    topicId: 'topic-1',
    topicTitle: 'Topic',
    accuracy: accuracy,
    correctCount: correctCount,
    questionCount: questionCount,
    participationMessages: participationMessages,
    generatedAt: generatedAt ?? DateTime(2026, 1, 1),
  );
}

void main() {
  group('LessonRecapRepository (fake)', () {
    late FakeLessonRecapRepository repo;

    setUp(() => repo = FakeLessonRecapRepository());

    test('saveRecap persists and getBySession returns it', () async {
      final recap = makeRecap(id: 'a', sessionId: 'sess-A');
      final save = await repo.saveRecap(recap);
      expect(save.isSuccess, isTrue);

      final bySession = await repo.getBySession('sess-A');
      expect(bySession.data?.id, 'a');
    });

    test('getByLesson filters by lessonId', () async {
      await repo.saveRecap(makeRecap(id: 'a', lessonId: 'L1'));
      await repo.saveRecap(makeRecap(id: 'b', lessonId: 'L2'));
      final result = await repo.getByLesson('L2');
      expect(result.data?.id, 'b');
    });

    test('getStudentRecaps returns newest first', () async {
      await repo.saveRecap(makeRecap(
        id: 'old',
        studentId: 's1',
        generatedAt: DateTime(2026, 1, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'new',
        studentId: 's1',
        generatedAt: DateTime(2026, 2, 1),
      ));
      final result = await repo.getStudentRecaps('s1');
      expect(result.data?.first.id, 'new');
      expect(result.data, hasLength(2));
    });

    test('deleteForSession removes the matching recap', () async {
      await repo.saveRecap(makeRecap(id: 'a', sessionId: 'sess-X'));
      final deleted = await repo.deleteForSession('sess-X');
      expect(deleted.isSuccess, isTrue);
      final after = await repo.getBySession('sess-X');
      expect(after.data, isNull);
    });

    test('getBySession returns newest recap among duplicates', () async {
      await repo.saveRecap(makeRecap(
        id: 'old',
        sessionId: 'sess-D',
        generatedAt: DateTime(2026, 1, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'new',
        sessionId: 'sess-D',
        generatedAt: DateTime(2026, 3, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'mid',
        sessionId: 'sess-D',
        generatedAt: DateTime(2026, 2, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'other-session-newer',
        sessionId: 'sess-E',
        generatedAt: DateTime(2026, 4, 1),
      ));
      final result = await repo.getBySession('sess-D');
      expect(result.isSuccess, isTrue);
      expect(result.data?.id, 'new');
    });

    test('getByLesson returns newest recap among duplicates', () async {
      await repo.saveRecap(makeRecap(
        id: 'new',
        lessonId: 'L-D',
        generatedAt: DateTime(2026, 3, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'old',
        lessonId: 'L-D',
        generatedAt: DateTime(2026, 1, 1),
      ));
      final result = await repo.getByLesson('L-D');
      expect(result.data?.id, 'new');
    });

    test('deleteForSession removes every duplicate for the session', () async {
      await repo.saveRecap(makeRecap(id: 'a', sessionId: 'sess-X'));
      await repo.saveRecap(makeRecap(
        id: 'b',
        sessionId: 'sess-X',
        generatedAt: DateTime(2026, 2, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'c',
        sessionId: 'sess-X',
        generatedAt: DateTime(2026, 3, 1),
      ));
      await repo.saveRecap(makeRecap(id: 'keep', sessionId: 'sess-Y'));
      final deleted = await repo.deleteForSession('sess-X');
      expect(deleted.isSuccess, isTrue);
      expect((await repo.getBySession('sess-X')).data, isNull);
      expect((await repo.getBySession('sess-Y')).data?.id, 'keep');
      final remaining = await repo.getAll();
      expect(remaining.data, hasLength(1));
      expect(remaining.data!.single.id, 'keep');
    });

    test('deleteForSession propagates delete failures', () async {
      await repo.saveRecap(makeRecap(id: 'a', sessionId: 'sess-X'));
      repo.failOnDelete = true;
      final deleted = await repo.deleteForSession('sess-X');
      expect(deleted.isFailure, isTrue);
      expect(deleted.error, 'simulated delete failure');
    });

    test('getBySession propagates getAll failures', () async {
      repo.failOnGetAll = true;
      final result = await repo.getBySession('sess-X');
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated getAll failure');
    });

    test('getBySession breaks generatedAt ties by id deterministically',
        () async {
      final sameTime = DateTime(2026, 1, 1);
      await repo.saveRecap(
          makeRecap(id: 'a', sessionId: 'sess-T', generatedAt: sameTime));
      await repo.saveRecap(
          makeRecap(id: 'b', sessionId: 'sess-T', generatedAt: sameTime));

      final result = await repo.getBySession('sess-T');

      expect(result.data?.id, 'b');
    });

    test('getByLesson propagates getAll failures', () async {
      repo.failOnGetAll = true;
      final result = await repo.getByLesson('L-X');
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated getAll failure');
    });

    test('deleteForSession propagates getAll failures', () async {
      repo.failOnGetAll = true;
      final result = await repo.deleteForSession('sess-X');
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated getAll failure');
    });

    test('getStudentRecaps propagates getAll failures', () async {
      repo.failOnGetAll = true;
      final result = await repo.getStudentRecaps('student-1');
      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated getAll failure');
    });

    test('getBySession logs a warning instead of silently returning empty',
        () async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = originalDebugPrint);

      repo.failOnGetAll = true;
      final result = await repo.getBySession('sess-X');

      expect(result.isFailure, isTrue);
      expect(
        logs.any((line) => line.contains('Failed to load lesson recaps')),
        isTrue,
        reason: 'a read failure must be logged, not masked as empty: $logs',
      );
    });
  });

  group('LessonRecapRepository (real Hive)', () {
    late LessonRecapRepository repo;

    setUpAll(() {
      if (!Hive.isAdapterRegistered(30)) {
        Hive.registerAdapter(LessonRecapAdapter());
      }
    });

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('recap_repo_test_');
      Hive.init(dir.path);
      repo = LessonRecapRepository();
      await repo.init();
    });

    tearDown(() async {
      // A test may close the box to simulate a storage failure.
      if (repo.isOpen) await repo.box.close();
      await Hive.deleteBoxFromDisk('lesson_recaps');
    });

    test('init returns failure instead of throwing on a box type mismatch',
        () async {
      await repo.box.close();
      final wrongBox = await Hive.openBox('lesson_recaps');
      final result = await repo.init();
      expect(result.isFailure, isTrue);
      await wrongBox.close();
      // Restore a correctly typed box so the shared tearDown can close it.
      expect((await repo.init()).isSuccess, isTrue);
    });

    test('saveRecap persists and getBySession retrieves it', () async {
      final recap = makeRecap(id: 'h1', sessionId: 'sess-H', lessonId: 'LH');
      final save = await repo.saveRecap(recap);
      expect(save.isSuccess, isTrue);

      final bySession = await repo.getBySession('sess-H');
      expect(bySession.isSuccess, isTrue);
      expect(bySession.data?.id, 'h1');
      expect(bySession.data?.lessonId, 'LH');
    });

    test('getByLesson filters persisted recaps', () async {
      await repo.saveRecap(makeRecap(id: 'h1', lessonId: 'LH1'));
      await repo.saveRecap(makeRecap(id: 'h2', lessonId: 'LH2'));
      final result = await repo.getByLesson('LH1');
      expect(result.data?.id, 'h1');
    });

    test('a failed getAll propagates instead of looking like "no recap"',
        () async {
      await repo.saveRecap(makeRecap(id: 'h1', sessionId: 'sess-F', lessonId: 'LF'));
      // Closing the box makes every subsequent read fail.
      await repo.box.close();

      final bySession = await repo.getBySession('sess-F');
      final byLesson = await repo.getByLesson('LF');
      final byStudent = await repo.getStudentRecaps('student-1');

      expect(bySession.isFailure, isTrue,
          reason: 'storage failure must not be reported as success(null)');
      expect(byLesson.isFailure, isTrue,
          reason: 'storage failure must not be reported as success(null)');
      expect(byStudent.isFailure, isTrue,
          reason: 'storage failure must not be reported as success([])');
      expect(bySession.error, isNotNull);
      expect(byLesson.error, isNotNull);
      expect(byStudent.error, isNotNull);
      expect(bySession, isNot(isA<SuccessResult<LessonRecapModel?>>()));
      expect(byStudent, isNot(isA<SuccessResult<List<LessonRecapModel>>>()));
    });

    test('getBySession returns newest duplicate from Hive', () async {
      await repo.saveRecap(makeRecap(
        id: 'old',
        sessionId: 'sess-HD',
        generatedAt: DateTime(2026, 1, 1),
      ));
      await repo.saveRecap(makeRecap(
        id: 'new',
        sessionId: 'sess-HD',
        generatedAt: DateTime(2026, 3, 1),
      ));
      final result = await repo.getBySession('sess-HD');
      expect(result.data?.id, 'new');
    });

    test('deleteForSession removes all duplicates from Hive', () async {
      await repo.saveRecap(makeRecap(id: 'a', sessionId: 'sess-HX'));
      await repo.saveRecap(makeRecap(
        id: 'b',
        sessionId: 'sess-HX',
        generatedAt: DateTime(2026, 2, 1),
      ));
      await repo.saveRecap(makeRecap(id: 'keep', sessionId: 'sess-HY'));
      final deleted = await repo.deleteForSession('sess-HX');
      expect(deleted.isSuccess, isTrue);
      expect((await repo.getBySession('sess-HX')).data, isNull);
      expect((await repo.getBySession('sess-HY')).data?.id, 'keep');
    });
  });
}
