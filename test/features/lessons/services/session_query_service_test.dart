import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/lessons/services/session_query_service.dart';

class _FakeSessionRepository extends SessionRepository {
  final List<Session> _sessions = [];

  void addSession(Session s) => _sessions.add(s);

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.success(_sessions);
  }
}

class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _topics = {};
  String? getError;

  void addTopic(Topic t) => _topics[t.id] = t;

  @override
  Future<Result<Topic?>> get(String id) async {
    if (getError != null) return Result.failure(getError);
    return Result.success(_topics[id]);
  }
}

DatabaseService _createFakeDb({
  required SessionRepository sessionRepository,
  required TopicRepository topicRepository,
}) {
  return DatabaseService(
    topicRepository: topicRepository,
    questionRepository: QuestionRepository(),
    attemptRepository: AttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: sessionRepository,
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: TutorSessionRepository(),
  );
}

/// A session row; lessons are [SessionType.tutoring] by default so each test
/// states explicitly when it means a non-lesson session.
Session _session({
  required String id,
  SessionType type = SessionType.tutoring,
  DateTime? startTime,
  DateTime? endTime,
  String? subjectId,
  String? topicId,
  int? plannedDurationMinutes,
  int actualDurationMs = 0,
  bool completed = false,
  SessionStatus status = SessionStatus.planned,
  List<String> lessonIds = const [],
}) {
  return Session(
    id: id,
    studentId: 'student-1',
    type: type,
    startTime: startTime ?? DateTime(2025, 6, 1),
    endTime: endTime,
    subjectId: subjectId,
    topicId: topicId,
    plannedDurationMinutes: plannedDurationMinutes,
    actualDurationMs: actualDurationMs,
    completed: completed,
    status: status,
    lessonIds: lessonIds,
  );
}

void main() {
  late _FakeSessionRepository fakeSessionRepo;
  late _FakeTopicRepository fakeTopicRepo;
  late DatabaseService fakeDb;
  late SessionQueryService service;
  const studentId = 'student-1';

  setUp(() {
    fakeSessionRepo = _FakeSessionRepository();
    fakeTopicRepo = _FakeTopicRepository();
    fakeDb = _createFakeDb(
      sessionRepository: fakeSessionRepo,
      topicRepository: fakeTopicRepo,
    );
    service = SessionQueryService(database: fakeDb);
  });

  group('getLessonsForStudent', () {
    test('returns empty list when no sessions', () async {
      final result = await service.getLessonsForStudent(studentId);
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });

    test('returns only lesson sessions, never practice/focus/manual (#1518)',
        () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(_session(id: 'tutoring', startTime: now));
      fakeSessionRepo.addSession(
          _session(id: 'practice', type: SessionType.practice, startTime: now));
      fakeSessionRepo.addSession(
          _session(id: 'focus', type: SessionType.focus, startTime: now));
      fakeSessionRepo.addSession(
          _session(id: 'manual', type: SessionType.manual, startTime: now));
      fakeSessionRepo.addSession(_session(
        id: 'cancelled',
        startTime: now,
        status: SessionStatus.cancelled,
      ));
      fakeSessionRepo.addSession(_session(
        id: 'practice-linked',
        type: SessionType.practice,
        startTime: now,
        lessonIds: const ['lesson-1'],
      ));

      final result = await service.getLessonsForStudent(studentId);
      expect(result.isSuccess, true);
      expect(result.data!.map((s) => s.id), unorderedEquals(
          ['tutoring', 'practice-linked']));
    });
  });

  group('getLessonsByTopic', () {
    test('filters by topic ID', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, topicId: 'topic-a'));
      fakeSessionRepo.addSession(
          _session(id: 's2', startTime: now, topicId: 'topic-b'));

      final result = await service.getLessonsByTopic(studentId, 'topic-a');
      expect(result.isSuccess, true);
      final topicALessons = result.data!;
      expect(topicALessons.length, 1);
      expect(topicALessons.first.id, 's1');
    });
  });

  group('getTopicsWithLessons', () {
    test('returns topics that have lessons', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, topicId: 'topic-a'));
      fakeTopicRepo.addTopic(Topic(
        id: 'topic-a',
        title: 'Algebra',
        description: '',
        syllabusText: '',
        subjectId: 'subj-1',
      ));

      final result = await service.getTopicsWithLessons(studentId);
      expect(result.isSuccess, true);
      final topics = result.data!;
      expect(topics.length, 1);
      expect(topics.first.title, 'Algebra');
    });

    test('omits successfully-looked-up missing topics', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, topicId: 'missing-topic'));

      final result = await service.getTopicsWithLessons(studentId);
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });

    test('returns failure when topic lookup fails', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, topicId: 'topic-a'));
      fakeTopicRepo.getError = 'topic box closed';

      final result = await service.getTopicsWithLessons(studentId);
      expect(result.isFailure, true);
      expect(result.error, 'topic box closed');
    });
  });

  group('getLessonCountBySubject', () {
    test('counts lessons per subject', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, subjectId: 'subj-a'));
      fakeSessionRepo.addSession(
          _session(id: 's2', startTime: now, subjectId: 'subj-a'));
      fakeSessionRepo.addSession(
          _session(id: 's3', startTime: now, subjectId: 'subj-b'));

      final result = await service.getLessonCountBySubject(studentId);
      expect(result.isSuccess, true);
      final counts = result.data!;
      expect(counts['subj-a'], 2);
      expect(counts['subj-b'], 1);
    });

    test('one tutoring lesson and 10 practice sessions counts 1 (#1518)',
        () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 'lesson', startTime: now, subjectId: 'subj-a'));
      for (var i = 0; i < 10; i++) {
        fakeSessionRepo.addSession(_session(
          id: 'practice-$i',
          type: SessionType.practice,
          startTime: now,
          subjectId: 'subj-a',
        ));
      }

      final result = await service.getLessonCountBySubject(studentId);
      expect(result.isSuccess, true);
      expect(result.data!['subj-a'], 1);
    });
  });

  group('getCompletionRate', () {
    test('returns 0 when no lessons', () async {
      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 0.0);
    });

    test('returns ratio of completed lessons', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, completed: true));
      fakeSessionRepo.addSession(_session(id: 's2', startTime: now));
      fakeSessionRepo.addSession(
          _session(id: 's3', startTime: now, completed: true));

      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, closeTo(2.0 / 3.0, 0.001));
    });

    test('practice sessions are not in the denominator (#1518)', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(
          _session(id: 's1', startTime: now, completed: true));
      for (var i = 0; i < 5; i++) {
        fakeSessionRepo.addSession(_session(
          id: 'practice-$i',
          type: SessionType.practice,
          startTime: now,
        ));
      }

      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 1.0);
    });
  });

  group('getTotalStudyMinutes', () {
    test('counts an ended lesson but not a future lesson\'s planned minutes',
        () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(_session(
        id: 'ended',
        startTime: now,
        endTime: now.add(const Duration(minutes: 45)),
        status: SessionStatus.completed,
      ));
      fakeSessionRepo.addSession(_session(
        id: 'future',
        startTime: now.add(const Duration(days: 1)),
        plannedDurationMinutes: 30,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 45);
    });

    test('sums milliseconds before converting so 2x59s is 1 minute', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(_session(
        id: 's1',
        startTime: now,
        endTime: now.add(const Duration(seconds: 59)),
        status: SessionStatus.completed,
      ));
      fakeSessionRepo.addSession(_session(
        id: 's2',
        startTime: now,
        endTime: now.add(const Duration(seconds: 59)),
        status: SessionStatus.completed,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 1);
    });

    test('prefers actualDurationMs over the wall-clock span', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(_session(
        id: 's1',
        startTime: now,
        endTime: now.add(const Duration(minutes: 60)),
        actualDurationMs: const Duration(minutes: 45).inMilliseconds,
        status: SessionStatus.completed,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 45);
    });

    test('uses actualDurationMs even when endTime is null', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(_session(
        id: 's1',
        startTime: now,
        plannedDurationMinutes: 30,
        actualDurationMs: const Duration(minutes: 10).inMilliseconds,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 10);
    });

    test('a running lesson contributes only elapsed time (#2241)', () async {
      final start = DateTime.now().subtract(const Duration(minutes: 30));
      fakeSessionRepo.addSession(_session(
        id: 'running',
        startTime: start,
        plannedDurationMinutes: 120,
        status: SessionStatus.inProgress,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      // 30 elapsed minutes, never the 120 planned ones; the small upper
      // bound absorbs the milliseconds spent between setup and the fold.
      expect(result.data, inInclusiveRange(30, 31));
    });

    test('negative span contributes 0', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(_session(
        id: 's1',
        startTime: now,
        endTime: now.subtract(const Duration(minutes: 5)),
        status: SessionStatus.completed,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 0);
    });
  });

  group('getRemainingLessonCount', () {
    test('returns remaining lessons for subject', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(_session(
          id: 's1', startTime: now, subjectId: 'subj-a', completed: true));
      fakeSessionRepo.addSession(
          _session(id: 's2', startTime: now, subjectId: 'subj-a'));

      final result = await service.getRemainingLessonCount(studentId, 'subj-a');
      expect(result.isSuccess, true);
      expect(result.data, 1);
    });

    test('practice sessions do not inflate the total (#1518)', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(_session(
          id: 's1', startTime: now, subjectId: 'subj-a', completed: true));
      for (var i = 0; i < 5; i++) {
        fakeSessionRepo.addSession(_session(
          id: 'practice-$i',
          type: SessionType.practice,
          startTime: now,
          subjectId: 'subj-a',
        ));
      }

      final result = await service.getRemainingLessonCount(studentId, 'subj-a');
      expect(result.isSuccess, true);
      expect(result.data, 0);
    });
  });

  group('getRecentLessons', () {
    test('returns most recent lessons limited by count', () async {
      final now = DateTime(2025, 6, 5);
      for (var i = 0; i < 10; i++) {
        fakeSessionRepo.addSession(_session(
          id: 's$i',
          startTime: now.subtract(Duration(days: i)),
        ));
      }

      const limit = 3;
      final result = await service.getRecentLessons(studentId, limit: limit);
      expect(result.isSuccess, true);
      final recent = result.data!;
      expect(recent.length, limit);
      expect(recent.first.startTime.isAfter(recent.last.startTime), isTrue);
    });

    test('never returns a practice session (#1518)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(_session(
        id: 'practice',
        type: SessionType.practice,
        startTime: now.subtract(const Duration(minutes: 5)),
      ));
      fakeSessionRepo.addSession(_session(
        id: 'lesson',
        startTime: now.subtract(const Duration(days: 1)),
      ));

      final result = await service.getRecentLessons(studentId, limit: 5);
      expect(result.isSuccess, true);
      expect(result.data!.map((s) => s.id), ['lesson']);
    });

    test('never returns a future or cancelled session (#1995)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(_session(
        id: 'past',
        startTime: now.subtract(const Duration(days: 1)),
      ));
      fakeSessionRepo.addSession(_session(
        id: 'future',
        startTime: now.add(const Duration(days: 1)),
      ));
      fakeSessionRepo.addSession(_session(
        id: 'cancelled',
        startTime: now.subtract(const Duration(hours: 2)),
        status: SessionStatus.cancelled,
      ));

      // limit 1: a future or cancelled session would outrank the past one.
      final result = await service.getRecentLessons(studentId, limit: 1);
      expect(result.isSuccess, true);
      expect(result.data!.single.id, 'past');
    });

    test('does not mutate the repository list when filtering', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(_session(
        id: 'past',
        startTime: now.subtract(const Duration(days: 1)),
      ));
      fakeSessionRepo.addSession(_session(
        id: 'future',
        startTime: now.add(const Duration(days: 1)),
      ));

      await service.getRecentLessons(studentId);
      final all = await fakeSessionRepo.getByStudent(studentId);
      expect(all.data!.length, 2);
    });
  });

  group('getUpcomingLessons', () {
    test('returns only future, uncompleted lessons', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(_session(
        id: 'future-1',
        startTime: now.add(const Duration(days: 1)),
        completed: false,
      ));
      fakeSessionRepo.addSession(_session(
        id: 'past-1',
        startTime: now.subtract(const Duration(days: 1)),
        completed: true,
      ));
      fakeSessionRepo.addSession(_session(
        id: 'ongoing-1',
        startTime: now.subtract(const Duration(hours: 1)),
        endTime: now,
      ));

      final result = await service.getUpcomingLessons(studentId);
      expect(result.isSuccess, true);
      final upcoming = result.data!;
      expect(upcoming.length, 1);
      expect(upcoming.first.id, 'future-1');
    });
  });
}
