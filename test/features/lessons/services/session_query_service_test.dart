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

    test('returns all lesson sessions for student', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now.add(const Duration(hours: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));

      final result = await service.getLessonsForStudent(studentId);
      expect(result.isSuccess, true);
      expect(result.data!.length, 2);
    });

    test('a student with 1 tutoring lesson and 10 practice sessions '
        'gets count 1 (#1518)', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 'lesson-1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      for (var i = 0; i < 10; i++) {
        fakeSessionRepo.addSession(Session(
          id: 'practice-$i',
          startTime: now,
          studentId: studentId,
          type: SessionType.practice,
        ));
      }

      final result = await service.getLessonsForStudent(studentId);
      expect(result.isSuccess, true);
      expect(result.data!.length, 1);
      expect(result.data!.single.id, 'lesson-1');
    });

    test('includes studied linked sessions and excludes bookings (#1518)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'linked',
        startTime: now.subtract(const Duration(hours: 1)),
        studentId: studentId,
        type: SessionType.practice,
        lessonIds: const ['lesson-1'],
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'booked',
        startTime: now.add(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'focus',
        startTime: now,
        studentId: studentId,
        type: SessionType.focus,
        actualDurationMs: 600000,
      ));

      final lessons = await service.getLessonsForStudent(studentId);
      expect(lessons.data!.map((s) => s.id), ['linked']);
      final upcoming = await service.getUpcomingLessons(studentId);
      expect(upcoming.data!.map((s) => s.id), ['booked']);
      expect((await service.getTotalStudyMinutes(studentId)).data, 10);
    });

    test('excludes cancelled lessons (#1518)', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 'active',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.cancelled,
      ));

      final result = await service.getLessonsForStudent(studentId);
      expect(result.isSuccess, true);
      expect(result.data!.map((s) => s.id), ['active']);
    });
  });

  group('getLessonsByTopic', () {
    test('filters by topic ID', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        topicId: 'topic-a',
      ));
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        topicId: 'topic-b',
      ));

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
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        topicId: 'topic-a',
      ));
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
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        topicId: 'missing-topic',
      ));

      final result = await service.getTopicsWithLessons(studentId);
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });

    test('returns failure when topic lookup fails', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        topicId: 'topic-a',
      ));
      fakeTopicRepo.getError = 'topic box closed';

      final result = await service.getTopicsWithLessons(studentId);
      expect(result.isFailure, true);
      expect(result.error, 'topic box closed');
    });
  });

  group('getLessonCountBySubject', () {
    test('counts lessons per subject', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        subjectId: 'subj-a',
      ));
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        subjectId: 'subj-a',
      ));
      fakeSessionRepo.addSession(Session(
        id: 's3',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        subjectId: 'subj-b',
      ));

      final result = await service.getLessonCountBySubject(studentId);
      expect(result.isSuccess, true);
      final counts = result.data!;
      expect(counts['subj-a'], 2);
      expect(counts['subj-b'], 1);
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
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        completed: false,
      ));
      fakeSessionRepo.addSession(Session(
        id: 's3',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        completed: true,
      ));

      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, closeTo(2.0 / 3.0, 0.001));
    });

    test('excludes cancelled lessons from the rate (#1692)', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 'done',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'open',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.cancelled,
      ));

      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, closeTo(0.5, 0.001));
    });

    test('returns 0 when every lesson is cancelled (#1692)', () async {
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: DateTime(2025, 6, 1),
        studentId: studentId,
        status: SessionStatus.cancelled,
      ));

      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 0.0);
    });

    test('excludes a cancelled-but-studied lesson from the rate (#1692)',
        () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 'done',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        completed: true,
      ));
      // Recorded study time before cancellation means this row passes
      // the "actually happened" filter, but a cancelled lesson still
      // cannot count in the completion denominator.
      fakeSessionRepo.addSession(Session(
        id: 'cancelled-studied',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.cancelled,
        actualDurationMs: 10 * Duration.millisecondsPerMinute,
      ));

      final result = await service.getCompletionRate(studentId);
      expect(result.isSuccess, true);
      expect(result.data, closeTo(1.0, 0.001));
    });
  });

  group('getTotalStudyMinutes', () {
    test('returns sum of lesson durations', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        endTime: now.add(const Duration(minutes: 45)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));
      // Not-yet-started planned lesson: its planned minutes are not
      // studied time (#2241, folded in per #2562 canonical-study-time).
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        plannedDurationMinutes: 30,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 45);
    });

    test('dismissed missed and future planned lessons contribute 0 (#2562)', () async {
      // A never-started lesson dismissed from session history is stored
      // cancelled with actualDurationMs == 0 and endTime == dismissal
      // time; its start→end span must not be credited as study time.
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'dismissed-missed',
        startTime: now.subtract(const Duration(days: 1)),
        endTime: now,
        studentId: studentId,
        status: SessionStatus.cancelled,
        completed: false,
        plannedDurationMinutes: 45,
        actualDurationMs: 0,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'future-planned',
        startTime: now.add(const Duration(days: 7)),
        studentId: studentId,
        status: SessionStatus.planned,
        plannedDurationMinutes: 30,
        actualDurationMs: 0,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 0);
    });

    test('running session credits elapsed only; genuine completion credited (#2562)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'running',
        startTime: now.subtract(const Duration(minutes: 10)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        plannedDurationMinutes: 180,
        actualDurationMs: 0,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'done',
        startTime: now.subtract(const Duration(hours: 2)),
        endTime: now.subtract(const Duration(hours: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.completed,
        completed: true,
        actualDurationMs: const Duration(minutes: 30).inMilliseconds,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      // ~10 minutes elapsed for the running session + 30 recorded.
      expect(result.data, inInclusiveRange(39, 40));
    });

    test('sums milliseconds before converting so 2x59s is 1 minute', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        endTime: now.add(const Duration(seconds: 59)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now,
        endTime: now.add(const Duration(seconds: 59)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 1);
    });

    test('prefers actualDurationMs over the wall-clock span', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        endTime: now.add(const Duration(minutes: 60)),
        studentId: studentId,
        type: SessionType.tutoring,
        actualDurationMs: const Duration(minutes: 45).inMilliseconds,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 45);
    });

    test('uses actualDurationMs even when endTime is null', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        plannedDurationMinutes: 30,
        actualDurationMs: const Duration(minutes: 10).inMilliseconds,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 10);
    });

    test('negative span contributes 0', () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        endTime: now.subtract(const Duration(minutes: 5)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 0);
    });

    test('excludes cancelled lessons, even their planned minutes (#1692)',
        () async {
      final now = DateTime(2025, 6, 1, 10, 0);
      fakeSessionRepo.addSession(Session(
        id: 'done',
        startTime: now,
        endTime: now.add(const Duration(minutes: 45)),
        studentId: studentId,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: now,
        studentId: studentId,
        plannedDurationMinutes: 30,
        status: SessionStatus.cancelled,
      ));

      final result = await service.getTotalStudyMinutes(studentId);
      expect(result.isSuccess, true);
      expect(result.data, 45);
    });
  });

  group('getRemainingLessonCount', () {
    test('returns remaining lessons for subject', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 's1',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        subjectId: 'subj-a',
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 's2',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        subjectId: 'subj-a',
        completed: false,
      ));
      // A practice session must not count as a remaining lesson (#1518).
      fakeSessionRepo.addSession(Session(
        id: 'practice-1',
        startTime: now,
        studentId: studentId,
        type: SessionType.practice,
        subjectId: 'subj-a',
        completed: false,
      ));

      final result = await service.getRemainingLessonCount(studentId, 'subj-a');
      expect(result.isSuccess, true);
      expect(result.data, 1);
    });

    test('does not count cancelled lessons as remaining (#1692)', () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 'done',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        subjectId: 'subj-a',
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        subjectId: 'subj-a',
        status: SessionStatus.cancelled,
      ));

      final result = await service.getRemainingLessonCount(studentId, 'subj-a');
      expect(result.isSuccess, true);
      expect(result.data, 0);
    });
  });

  group('getProgressBySubject', () {
    test('excludes cancelled lessons from per-subject progress (#1692)',
        () async {
      final now = DateTime(2025, 6, 1);
      fakeSessionRepo.addSession(Session(
        id: 'done',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        subjectId: 'subj-a',
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: now,
        studentId: studentId,
        type: SessionType.tutoring,
        subjectId: 'subj-a',
        status: SessionStatus.cancelled,
      ));

      final result = await service.getProgressBySubject(studentId);
      expect(result.isSuccess, true);
      expect(result.data!['subj-a'], closeTo(1.0, 0.001));
    });
  });

  group('getRecentLessons', () {
    test('returns most recent lessons limited by count', () async {
      final now = DateTime(2025, 6, 5);
      for (var i = 0; i < 10; i++) {
        fakeSessionRepo.addSession(Session(
          id: 's$i',
          startTime: now.subtract(Duration(days: i)),
          studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
        ));
      }

      const limit = 3;
      final result = await service.getRecentLessons(studentId, limit: limit);
      expect(result.isSuccess, true);
      final recent = result.data!;
      expect(recent.length, limit);
      expect(recent.first.startTime.isAfter(recent.last.startTime), isTrue);
    });

    test('never returns a future or cancelled session (#1995)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'past',
        startTime: now.subtract(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'future',
        startTime: now.add(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'cancelled',
        startTime: now.subtract(const Duration(hours: 2)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.cancelled,
      ));

      // limit 1: a future or cancelled session would outrank the past one.
      final result = await service.getRecentLessons(studentId, limit: 1);
      expect(result.isSuccess, true);
      expect(result.data!.single.id, 'past');
    });

    test('never returns a practice session (#1518)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'lesson',
        startTime: now.subtract(const Duration(days: 2)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'practice',
        startTime: now.subtract(const Duration(hours: 1)),
        studentId: studentId,
        type: SessionType.practice,
      ));

      final result = await service.getRecentLessons(studentId);
      expect(result.isSuccess, true);
      expect(result.data!.map((s) => s.id), ['lesson']);
    });

    test('does not mutate the repository list when filtering', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'past',
        startTime: now.subtract(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.inProgress,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'future',
        startTime: now.add(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
      ));

      await service.getRecentLessons(studentId);
      final all = await fakeSessionRepo.getByStudent(studentId);
      expect(all.data!.length, 2);
    });
  });

  group('getUpcomingLessons', () {
    test('returns only future, uncompleted lessons', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'future-1',
        startTime: now.add(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        completed: false,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'past-1',
        startTime: now.subtract(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        completed: true,
      ));
      fakeSessionRepo.addSession(Session(
        id: 'ongoing-1',
        startTime: now.subtract(const Duration(hours: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        endTime: now,
      ));

      final result = await service.getUpcomingLessons(studentId);
      expect(result.isSuccess, true);
      final upcoming = result.data!;
      expect(upcoming.length, 1);
      expect(upcoming.first.id, 'future-1');
    });

    test('excludes a future cancelled lesson (#1692)', () async {
      final now = DateTime.now();
      fakeSessionRepo.addSession(Session(
        id: 'cancelled-future',
        startTime: now.add(const Duration(days: 1)),
        studentId: studentId,
        type: SessionType.tutoring,
        status: SessionStatus.cancelled,
      ));

      final result = await service.getUpcomingLessons(studentId);
      expect(result.isSuccess, true);
      expect(result.data, isEmpty);
    });
  });
}
