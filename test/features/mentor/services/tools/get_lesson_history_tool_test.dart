import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/mentor/services/tools/get_lesson_history_tool.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'test_helpers.dart';

LessonBlock _block(String id, String lessonId) => LessonBlock(
      id: id,
      subjectId: 's1',
      lessonId: lessonId,
      type: LessonBlockType.text,
      content: 'content-$id',
      order: 1,
    );

Lesson _lesson(String id, DateTime createdAt, {int blocks = 1}) => Lesson(
      id: id,
      subjectId: 's1',
      title: 'Lesson $id',
      topicId: 't1',
      difficulty: 2,
      createdAt: createdAt,
      blocks: List.generate(
        blocks,
        (i) => _block('$id-b$i', id),
      ),
    );

void main() {
  group('GetLessonHistoryTool', () {
    late FakeStudentIdService studentIdService;
    late FakeLessonRepository lessonRepo;
    late FakeTutorSessionRepository sessionRepo;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
      lessonRepo = FakeLessonRepository();
      sessionRepo = FakeTutorSessionRepository();
    });

    test('returns structured lesson data without content or performance',
        () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      final lessons = result['lessons'] as List;
      expect(lessons.length, equals(1));
      final first = lessons.first as Map<String, dynamic>;
      expect(first['id'], equals('l1'));
      expect(first['title'], equals('Lesson l1'));
      expect(first['subjectId'], equals('s1'));
      expect(first['topicId'], equals('t1'));
      expect(first['blocksCount'], equals(1));
      expect(first['blockTypes'], equals(['text']));
      expect(first['difficulty'], equals(2));
      expect(first.containsKey('performance'), isFalse);
      expect(first.containsKey('blocks'), isFalse);
    });

    test('includes performance when a tutor session is linked', () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final session = TutorSession(
        id: 'sess1',
        studentId: 'student-1',
        subjectId: 's1',
        topicId: 't1',
        topicTitle: 'Topic',
        startTime: DateTime.now().subtract(const Duration(minutes: 10)),
        questionsAsked: 5,
        questionsCorrect: 4,
        tutorNotes: 'Good progress',
        lessonId: 'l1',
      );
      sessionRepo = FakeTutorSessionRepository([session]);

      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});
      final lessons = result['lessons'] as List;
      final first = lessons.first as Map<String, dynamic>;
      expect(first['performance'], isA<Map>());
      expect(first['performance']['questionsAsked'], equals(5));
      expect(first['performance']['questionsCorrect'], equals(4));
      expect(first['performance']['accuracy'], equals(0.8));
      expect(first['summary'], equals('Good progress'));
    });

    test('reports the newest session when a lesson was retaken (#962)',
        () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final older = TutorSession(
        id: 'sess-old',
        studentId: 'student-1',
        subjectId: 's1',
        topicId: 't1',
        topicTitle: 'Topic',
        startTime: DateTime.now().subtract(const Duration(days: 2)),
        questionsAsked: 5,
        questionsCorrect: 2,
        tutorNotes: 'First attempt',
        lessonId: 'l1',
      );
      final newer = TutorSession(
        id: 'sess-new',
        studentId: 'student-1',
        subjectId: 's1',
        topicId: 't1',
        topicTitle: 'Topic',
        startTime: DateTime.now().subtract(const Duration(hours: 1)),
        questionsAsked: 10,
        questionsCorrect: 9,
        tutorNotes: 'Retry improved',
        lessonId: 'l1',
      );
      // Real repository returns newest-first; the tool must keep that
      // session instead of letting the older one overwrite it.
      sessionRepo = FakeTutorSessionRepository([newer, older]);

      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});
      final first =
          (result['lessons'] as List).first as Map<String, dynamic>;
      expect(first['performance']['questionsAsked'], equals(10));
      expect(first['performance']['questionsCorrect'], equals(9));
      expect(first['performance']['accuracy'], equals(0.9));
      expect(first['summary'], equals('Retry improved'));
    });

    test('reports actual session duration, not wall-clock age (#1043)',
        () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final started = DateTime.now().subtract(const Duration(days: 3));
      final session = TutorSession(
        id: 'sess1',
        studentId: 'student-1',
        subjectId: 's1',
        topicId: 't1',
        topicTitle: 'Topic',
        startTime: started,
        endTime: started.add(const Duration(minutes: 45)),
        questionsAsked: 5,
        questionsCorrect: 4,
        lessonId: 'l1',
      );
      sessionRepo = FakeTutorSessionRepository([session]);

      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );
      final result = await tool.execute({});
      final first =
          (result['lessons'] as List).first as Map<String, dynamic>;
      expect(first['performance']['elapsedMinutes'], equals(45));
    });

    test('elapsedMinutes is null for an in-progress session (#1043)',
        () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final session = TutorSession(
        id: 'sess1',
        studentId: 'student-1',
        subjectId: 's1',
        topicId: 't1',
        topicTitle: 'Topic',
        startTime: DateTime.now().subtract(const Duration(minutes: 10)),
        questionsAsked: 1,
        questionsCorrect: 1,
        lessonId: 'l1',
      );
      sessionRepo = FakeTutorSessionRepository([session]);

      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );
      final result = await tool.execute({});
      final first =
          (result['lessons'] as List).first as Map<String, dynamic>;
      expect(first['performance'], isA<Map>());
      expect(first['performance']['elapsedMinutes'], isNull);
    });

    test('empty/whitespace subjectId means no filter (#1044)', () async {
      lessonRepo = FakeLessonRepository([
        _lesson('l1', DateTime.now()),
        _lesson('l2', DateTime.now()).copyWith(subjectId: 's2'),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      for (final value in ['', '   ']) {
        final result = await tool.execute({'subjectId': value});
        expect(result['totalFound'], equals(2), reason: 'subjectId="$value"');
      }
      // A real subjectId still scopes, including padded variants.
      final scoped = await tool.execute({'subjectId': ' S2 '});
      // FakeLessonRepository matches exactly, so the normalized 's2'
      // scopes to the s2 lesson only.
      expect(scoped['totalFound'], equals(1));
      expect((scoped['lessons'] as List).first['id'], equals('l2'));
    });

    test('includes block content when includeContent is true', () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'includeContent': true});
      final lessons = result['lessons'] as List;
      final first = lessons.first as Map<String, dynamic>;
      final blocks = first['blocks'] as List;
      expect(blocks.length, equals(1));
      expect(blocks.first['content'], equals('content-l1-b0'));
    });

    test('filters by subjectId', () async {
      final other = _lesson('l2', DateTime.now())
          .copyWith(subjectId: 's2');
      lessonRepo = FakeLessonRepository([
        _lesson('l1', DateTime.now()),
        other,
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'subjectId': 's2'});
      final lessons = result['lessons'] as List;
      expect(lessons.length, equals(1));
      expect(lessons.first['id'], equals('l2'));
    });

    test('parses stringified daysBack and limit arguments without throwing',
        () async {
      lessonRepo = FakeLessonRepository([
        _lesson('l1', DateTime.now().subtract(const Duration(hours: 2))),
        _lesson('l2', DateTime.now().subtract(const Duration(days: 10))),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      // The LLM emitted "1" as a string; the tool must honor the
      // 1-day window instead of crashing on the downcast.
      final result = await tool.execute({'daysBack': '1'});

      expect(result['totalFound'], equals(1));
      final lessons = result['lessons'] as List;
      expect(lessons.first['id'], equals('l1'));
    });

    test('clamps daysBack -5 and 0 to 1 day without throwing', () async {
      lessonRepo = FakeLessonRepository([
        _lesson('l1', DateTime.now().subtract(const Duration(hours: 2))),
        _lesson('l2', DateTime.now().subtract(const Duration(days: 10))),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );
      for (final value in [-5, 0]) {
        final result = await tool.execute({'daysBack': value});
        expect(result['totalFound'], equals(1), reason: 'daysBack=$value');
        expect((result['lessons'] as List).first['id'], equals('l1'));
      }
    });

    test('clamps daysBack 10^6 to 365 days', () async {
      lessonRepo = FakeLessonRepository([
        _lesson('recent', DateTime.now()),
        _lesson(
          'old',
          DateTime.now().subtract(const Duration(days: 400)),
        ),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );
      final result = await tool.execute({'daysBack': 1000000});
      expect(result['totalFound'], equals(1));
      expect((result['lessons'] as List).first['id'], equals('recent'));
    });

    test('clamps limit -5 and 0 to 1, and 10^6 to 50', () async {
      lessonRepo = FakeLessonRepository([
        for (var i = 0; i < 60; i++)
          _lesson('l$i', DateTime.now().subtract(Duration(minutes: i))),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );
      for (final value in [-5, 0]) {
        final result = await tool.execute({'limit': value});
        expect((result['lessons'] as List).length, equals(1),
            reason: 'limit=$value');
      }
      final huge = await tool.execute({'limit': 1000000});
      expect((huge['lessons'] as List).length, equals(50));
    });

    test('totalFound counts every match, not the returned page (#2138)',
        () async {
      lessonRepo = FakeLessonRepository([
        for (var i = 0; i < 30; i++)
          _lesson('l$i', DateTime.now().subtract(Duration(minutes: i))),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'limit': 5});

      expect((result['lessons'] as List).length, equals(5));
      expect(result['totalFound'], equals(30),
          reason: 'the mentor must not be told only 5 lessons exist');
    });

    test('uses defaults (daysBack 30, limit 5) when arguments absent',
        () async {
      lessonRepo = FakeLessonRepository([
        for (var i = 0; i < 10; i++)
          _lesson(
            'l$i',
            DateTime.now().subtract(Duration(days: i)),
          ),
        _lesson(
          'too-old',
          DateTime.now().subtract(const Duration(days: 40)),
        ),
      ]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );
      final result = await tool.execute({});
      expect(result['totalFound'], equals(10),
          reason: 'all in-window matches count, even though 5 are returned');
      expect((result['lessons'] as List).length, equals(5));
      final ids =
          (result['lessons'] as List).map((l) => l['id']).toList();
      expect(ids, isNot(contains('too-old')));
    });

    test('degrades gracefully when no lessons match', () async {
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});
      expect(result['lessons'], equals([]));
      expect(result['totalFound'], equals(0));
      expect(result['message'], contains('No lessons'));
    });

    test('surfaces a lesson read failure instead of "No lessons found" '
        'in every filter branch (#2296)', () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())])
        ..failure = 'lesson box unavailable';
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      for (final args in <Map<String, dynamic>>[
        {},
        {'subjectId': 's1'},
        {'topicId': 't1'},
        {'subjectId': 's1', 'topicId': 't1'},
      ]) {
        final result = await tool.execute(args);
        expect(result['success'], isFalse, reason: 'args=$args');
        expect(result['error'], contains('loading lessons'),
            reason: 'args=$args');
        expect(result['error'], contains('lesson box unavailable'),
            reason: 'args=$args');
        expect(result['message'], isNull, reason: 'args=$args');
      }
    });

    test('surfaces a tutor-session read failure instead of dropping '
        'performance (#2296)', () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      sessionRepo = FakeTutorSessionRepository()
        ..failure = 'session box unavailable';
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('tutor sessions'));
      expect(result['error'], contains('session box unavailable'));
      expect(result['lessons'], isNull);
    });

    test('surfaces a student id read failure (#2296)', () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: FakeStudentIdService('student-1', 'id read failed'),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('id read failed'));
      expect(sessionRepo.getStudentSessionsCallCount, equals(0));
    });

    test('never queries sessions with an empty student id (#2296)',
        () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: FakeStudentIdService(''),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('empty'));
      expect(sessionRepo.getStudentSessionsCallCount, equals(0));
    });

    test('healthy reads report success', () async {
      lessonRepo = FakeLessonRepository([_lesson('l1', DateTime.now())]);
      final tool = GetLessonHistoryTool(
        lessonRepository: lessonRepo,
        tutorSessionRepository: sessionRepo,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['success'], isTrue);
      expect(result['totalFound'], equals(1));
    });
  });
}
