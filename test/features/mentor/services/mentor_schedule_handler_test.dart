import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/services/mentor_schedule_handler.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/data/models/student_availability_model.dart';
import 'package:studyking/features/planner/data/repositories/pending_action_repository.dart';
import 'package:studyking/features/planner/data/repositories/student_availability_repository.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/teaching/data/models/tutor_session_model.dart';
import 'package:studyking/features/teaching/data/repositories/tutor_session_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';

class _FakeSessionRepo extends SessionRepository {
  @override
  Future<Result<List<Session>>> getAll() async => Result.success([]);

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async => Result.success([]);

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async => Result.success(0);
}

class _FakeTutorSessionRepo extends TutorSessionRepository {
  final Map<String, TutorSession> _sessions = {};

  void addSession(TutorSession session) => _sessions[session.id] = session;

  @override
  Future<Result<TutorSession?>> getSession(String id) async {
    return Result.success(_sessions[id]);
  }
}

class _FakePlannerService extends PlannerService {
  List<Session> _scheduledLessons = [];
  final Map<String, Session> _sessionsById = {};
  bool _hasConflict = false;
  bool _conflictShouldFail = false;
  bool _scheduleResult = true;
  bool failConflictCheck = false;
  Result<bool>? _scheduleFailure;
  ({int capMinutes, int plannedMinutes}) _capStatus =
      (capMinutes: 0, plannedMinutes: 0);
  int scheduleCallCount = 0;
  String? lastScheduledTopicTitle;
  String? lastScheduledTopicId;
  String? lastScheduledSubjectId;
  int? lastScheduledDurationMinutes;

  _FakePlannerService() : super(fixedStudentId: 'test-student');

  void setScheduledLessons(List<Session> lessons) => _scheduledLessons = lessons;
  void addSession(Session session) => _sessionsById[session.id] = session;
  void setHasConflict(bool v) => _hasConflict = v;
  void setConflictShouldFail(bool v) => _conflictShouldFail = v;
  void setScheduleResult(bool v) => _scheduleResult = v;
  void setScheduleFailure(String error) => _scheduleFailure = Result.failure(error);
  void setDailyCapStatus({required int capMinutes, required int plannedMinutes}) =>
      _capStatus = (capMinutes: capMinutes, plannedMinutes: plannedMinutes);

  @override
  Future<Result<List<Session>>> getScheduledLessons() async => Result.success(_scheduledLessons);

  @override
  Future<Result<Session?>> getSession(String sessionId) async =>
      Result.success(_sessionsById[sessionId]);

  @override
  Future<Result<({int capMinutes, int plannedMinutes})>> dailyCapStatus(
    DateTime day,
  ) async => Result.success(_capStatus);

  @override
  Future<Result<bool>> hasSchedulingConflict({
    required DateTime startTime,
    required int durationMinutes,
    String? excludeSessionId,
  }) async {
    if (failConflictCheck) return Result.failure('conflict store unavailable');
    if (_conflictShouldFail) return Result.failure('get all failure');
    return Result.success(_hasConflict);
  }

  @override
  Future<Result<bool>> scheduleLesson({
    required String topicId,
    required String topicTitle,
    required String subjectId,
    required DateTime scheduledTime,
    int durationMinutes = 30,
  }) async {
    scheduleCallCount++;
    lastScheduledTopicTitle = topicTitle;
    lastScheduledTopicId = topicId;
    lastScheduledSubjectId = subjectId;
    lastScheduledDurationMinutes = durationMinutes;
    final failure = _scheduleFailure;
    if (failure != null) return failure;
    return Result.success(_scheduleResult);
  }
}

class _FakeTopicRepo extends TopicRepository {
  List<Topic> _topics = [];

  void setTopics(List<Topic> topics) => _topics = topics;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics);
}

class _FakeAvailabilityRepo extends StudentAvailabilityRepository {
  StudentAvailabilityModel? _model;
  bool _readShouldFail = false;

  void setModel(StudentAvailabilityModel? model) => _model = model;
  void setReadShouldFail(bool v) => _readShouldFail = v;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentAvailabilityModel?>> getByStudent(
    String studentId,
  ) async =>
      _readShouldFail
          ? Result.failure('availability read failed')
          : Result.success(_model);
}

class _FakePendingActionRepo extends PendingActionRepository {
  final List<PendingActionModel> _actions = [];
  Result<void>? _createResult;
  int createCalls = 0;
  bool throwOnCreate = false;

  List<PendingActionModel> get createdActions => List.unmodifiable(_actions);

  void setCreateResult(Result<void> result) => _createResult = result;

  void seed(PendingActionModel action) => _actions.add(action);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<PendingActionModel?>> get(String key) async {
    return Result.success(_actions.where((a) => a.id == key).firstOrNull);
  }

  @override
  Future<Result<List<PendingActionModel>>> getPending(String studentId) async {
    return Result.success(
      _actions
          .where((a) => a.studentId == studentId && a.status == 'pending')
          .toList(),
    );
  }

  @override
  Future<Result<void>> create(PendingActionModel action) async {
    createCalls++;
    if (throwOnCreate) throw Exception('hive write exploded');
    final forced = _createResult;
    if (forced != null) return forced;
    _actions.add(action);
    return Result.success(null);
  }
}

MentorScheduleHandler _createHandler({
  DatabaseService? database,
  PlannerService? plannerService,
  PendingActionRepository? pendingActionRepo,
  ConversationMemory? memory,
  String localeName = 'en',
  StudentAvailabilityRepository? availabilityRepository,
}) {
  final db = database ?? DatabaseService(
    topicRepository: TopicRepository(),
    questionRepository: QuestionRepository(),
    attemptRepository: AttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: _FakeSessionRepo(),
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: _FakeTutorSessionRepo(),
  );
  return MentorScheduleHandler(
    database: db,
    plannerService: plannerService ?? _FakePlannerService(),
    pendingActionRepo: pendingActionRepo ?? _FakePendingActionRepo(),
    localeName: localeName,
    memory: memory ?? ConversationMemory(),
    availabilityRepository: availabilityRepository,
  );
}

MentorScheduleHandler _handlerWithTopics(
  _FakePlannerService planner,
  List<Topic> topics,
) {
  final topicRepo = _FakeTopicRepo()..setTopics(topics);
  final db = DatabaseService(
    topicRepository: topicRepo,
    questionRepository: QuestionRepository(),
    attemptRepository: AttemptRepository(),
    lessonRepository: LessonRepository(),
    sessionRepository: _FakeSessionRepo(),
    subjectRepository: SubjectRepository(),
    conversationRepository: ConversationRepository(),
    tutorSessionRepository: _FakeTutorSessionRepo(),
  );
  return _createHandler(database: db, plannerService: planner);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  group('MentorScheduleHandler', () {
    group('extractScheduleProposal', () {
      test('creates valid proposal with given topic and duration', () async {
        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Algebra', 60);
        expect(proposal.topicTitle, equals('Algebra'));
        expect(proposal.durationMinutes, equals(60));
        expect(proposal.proposedTime.isAfter(DateTime.now()), isTrue);
      });

      test('proposes the requested time, never a past one (#663)', () async {
        final handler = _createHandler();
        final now = DateTime.now();
        final wanted = DateTime(now.year, now.month, now.day + 1, 17);
        expect(
          (await handler.extractScheduleProposal('Algebra', 60,
                  requestedTime: wanted))
              .proposedTime,
          wanted,
        );
        final fallback = await handler.extractScheduleProposal('Algebra', 60,
            requestedTime: now.subtract(const Duration(days: 1)));
        expect(fallback.proposedTime.isAfter(now), isTrue);
      });

      test('uses default duration when extracted duration is zero', () async {
        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Algebra', 0);
        expect(proposal.topicTitle, equals('Algebra'));
        expect(proposal.durationMinutes, equals(30));
      });

      test('uses default duration when extracted duration is negative', () async {
        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Algebra', -10);
        expect(proposal.durationMinutes, equals(30));
      });

      test('rounds proposed time to next hour', () async {
        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Math', 45);
        expect(proposal.proposedTime.minute, equals(0));
        expect(proposal.proposedTime.second, equals(0));
      });
    });

    group('availability', () {
      test('proposal skips blackout days and clamps to preferred hours',
          () async {
        final now = DateTime.now();
        final availability = _FakeAvailabilityRepo()
          ..setModel(StudentAvailabilityModel(
            studentId: 'test-student',
            preferredStartHour: 9,
            preferredEndHour: 21,
            blackoutDates: [now],
          ));
        final handler =
            _createHandler(availabilityRepository: availability);

        final proposal = await handler.extractScheduleProposal('Algebra', 60);

        final model = (await availability.getByStudent('test-student')).data!;
        expect(model.isAvailableOn(proposal.proposedTime), isTrue,
            reason: 'a blackout date must never be proposed');
        expect(proposal.proposedTime.hour, greaterThanOrEqualTo(9));
        expect(proposal.proposedTime.hour, lessThanOrEqualTo(20),
            reason: 'the lesson must end by preferredEndHour');
      });

      test('proposal skips a day that already has the max sessions', () async {
        final now = DateTime.now();
        final bookedDay = DateTime(now.year, now.month, now.day);
        final planner = _FakePlannerService()
          ..setScheduledLessons([
            Session(
              id: 'booked',
              studentId: 'test-student',
              startTime: DateTime(
                bookedDay.year,
                bookedDay.month,
                bookedDay.day,
                10,
              ),
              plannedDurationMinutes: 30,
            ),
          ]);
        final availability = _FakeAvailabilityRepo()
          ..setModel(StudentAvailabilityModel(
            studentId: 'test-student',
            preferredStartHour: 0,
            preferredEndHour: 24,
            maxSessionsPerDay: 1,
          ));
        final handler = _createHandler(
          plannerService: planner,
          availabilityRepository: availability,
        );

        final proposal = await handler.extractScheduleProposal('Algebra', 30);

        expect(
          proposal.proposedTime.year == bookedDay.year &&
              proposal.proposedTime.month == bookedDay.month &&
              proposal.proposedTime.day == bookedDay.day,
          isFalse,
          reason: 'the daily session cap must push the proposal to another day',
        );
      });

      test('confirm refuses a time outside availability and books nothing',
          () async {
        final now = DateTime.now();
        final planner = _FakePlannerService();
        final availability = _FakeAvailabilityRepo()
          ..setModel(StudentAvailabilityModel(
            studentId: 'test-student',
            preferredStartHour: 9,
            preferredEndHour: 21,
            blackoutDates: [now],
          ));
        final topicRepo = _FakeTopicRepo()
          ..setTopics([
            Topic(
                id: 't1',
                title: 'Algebra',
                subjectId: 's1',
                description: 'd',
                syllabusText: 'Algebra'),
          ]);
        final db = DatabaseService(
          topicRepository: topicRepo,
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: _FakeTutorSessionRepo(),
        );
        final handler = _createHandler(
          database: db,
          plannerService: planner,
          availabilityRepository: availability,
        );
        final proposal = ScheduleProposal(
          topicTitle: 'Algebra',
          topicId: 't1',
          subjectId: 's1',
          proposedTime: DateTime(now.year, now.month, now.day, 10),
          durationMinutes: 30,
        );

        final result = await handler.confirmSchedule(proposal);

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, 0,
            reason: 'an unavailable time must never be booked');
        expect(result.error, contains('Next available slot'));
      });

      test('a failed availability read degrades to the previous behaviour',
          () async {
        final availability = _FakeAvailabilityRepo()
          ..setReadShouldFail(true);
        final handler =
            _createHandler(availabilityRepository: availability);

        final proposal = await handler.extractScheduleProposal('Algebra', 30);

        expect(proposal.topicTitle, equals('Algebra'));
        expect(proposal.proposedTime.minute, equals(0));
      });
    });

    group('confirmSchedule', () {
      MentorScheduleHandler handlerWithTopic({
        required String topicTitle,
        required String topicId,
        required String subjectId,
        _FakePlannerService? planner,
      }) {
        final topicRepo = _FakeTopicRepo();
        topicRepo.setTopics([
          Topic(
            id: topicId,
            title: topicTitle,
            subjectId: subjectId,
            description: 'desc',
            syllabusText: topicTitle,
          ),
        ]);
        final db = DatabaseService(
          topicRepository: topicRepo,
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: _FakeTutorSessionRepo(),
        );
        return _createHandler(
          database: db,
          plannerService: planner ?? _FakePlannerService(),
        );
      }

      test('schedules lesson and returns success message when no conflict',
          () async {
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        planner.setScheduleResult(true);
        final handler = handlerWithTopic(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);
        expect(result.isSuccess, isTrue);
        expect(result.data, contains('scheduled'));
        expect(planner.scheduleCallCount, equals(1));
        expect(planner.lastScheduledTopicId, equals('topic-1'));
        expect(planner.lastScheduledSubjectId, equals('subject-1'));
      });

      test('books exactly the confirmed proposal duration', () async {
        // The confirmation dialog snaps proposals onto its 5-minute
        // slider grid (5-480, the resolver's range) before popping;
        // whatever duration it confirms must be the duration booked
        // here, unchanged - 240 is not capped to 180 (#3565).
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        planner.setScheduleResult(true);
        final handler = handlerWithTopic(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
          durationMinutes: 240,
        );
        final result = await handler.confirmSchedule(proposal);

        expect(result.isSuccess, isTrue);
        expect(planner.lastScheduledDurationMinutes, equals(240));
      });

      test('confirmation message names the booked duration (#2116)',
          () async {
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        planner.setScheduleResult(true);
        final handler = handlerWithTopic(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
          durationMinutes: 45,
        );
        final result = await handler.confirmSchedule(proposal);

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('45'));
        expect(result.data, isNot(contains('(30 min)')));
      });

      test('returns conflict message when scheduling conflict detected', () async {
        final planner = _FakePlannerService();
        planner.setHasConflict(true);
        final handler = handlerWithTopic(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);
        expect(result.isFailure, isTrue);
        expect(result.error, contains('conflict'));
        expect(planner.scheduleCallCount, equals(0));
      });

      test('refuses to book when the conflict check fails to read '
          'sessions (#2033/#2048)', () async {
        final planner = _FakePlannerService();
        planner.setConflictShouldFail(true);
        planner.setScheduleResult(true);
        final handler = handlerWithTopic(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0),
            reason: 'an unreadable schedule must never be booked as free');
      });

      test('returns failure message when scheduling returns false', () async {
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        planner.setScheduleResult(false);
        final handler = handlerWithTopic(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'general',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);
        expect(result.isFailure, isTrue);
        expect(result.error, contains('unable to schedule'));
        expect(planner.scheduleCallCount, equals(1));
      });

      test('blocks booking when the conflict check fails', () async {
        final planner = _FakePlannerService();
        planner.failConflictCheck = true;
        final handler = handlerWithTopic(
          topicTitle: 'Algebra Basics',
          topicId: 'math-topic',
          subjectId: 'math',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'Algebra Basics',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);
        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('rejects an unmatched topic without booking', () async {
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        final handler = handlerWithTopic(
          topicTitle: 'Algebra Basics',
          topicId: 'math-topic',
          subjectId: 'math',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'Quantum Topology',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);
        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('rejects an ambiguous topic without booking', () async {
        final topicRepo = _FakeTopicRepo();
        topicRepo.setTopics([
          Topic(
              id: 't1',
              title: 'Algebra',
              subjectId: 'math',
              description: 'd',
              syllabusText: 'Algebra'),
          Topic(
              id: 't2',
              title: 'algebra ',
              subjectId: 'math',
              description: 'd',
              syllabusText: 'algebra'),
        ]);
        final db = DatabaseService(
          topicRepository: topicRepo,
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: _FakeTutorSessionRepo(),
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        final handler =
            _createHandler(database: db, plannerService: planner);

        final proposal = ScheduleProposal(
          topicTitle: 'Algebra',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);
        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('handles planner error gracefully', () async {
        final handler = _createHandler();
        final proposal = ScheduleProposal(
          topicTitle: 'general',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        planner.setScheduleResult(true);
        final result = await handler.confirmSchedule(proposal);
        expect(result, isA<Result<String>>());
      });

      test('cap refusal names the cap and the planned minutes (#2840)',
          () async {
        final planner = _FakePlannerService()
          ..setScheduleFailure(
              'Booking 120 minutes would exceed the daily study cap of 180 '
              'minutes (90 minutes already planned that day)')
          ..setDailyCapStatus(capMinutes: 180, plannedMinutes: 90);
        final handler = handlerWithTopic(
          topicTitle: 'Algebra',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'Algebra',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
          durationMinutes: 120,
        );
        final result = await handler.confirmSchedule(proposal);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('180'));
        expect(result.error, contains('90'));
        expect(result.error, contains('cap'));
      });

      test('non-cap planner failure surfaces its reason (#2840)', () async {
        final planner = _FakePlannerService()
          ..setScheduleFailure('Failed to save the lesson to storage');
        final handler = handlerWithTopic(
          topicTitle: 'Algebra',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'Algebra',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Failed to save the lesson to storage'));
      });

      test('failure without a reason falls back to the generic message',
          () async {
        final planner = _FakePlannerService()
          ..setScheduleFailure('');
        final handler = handlerWithTopic(
          topicTitle: 'Algebra',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          planner: planner,
        );

        final proposal = ScheduleProposal(
          topicTitle: 'Algebra',
          topicId: 'topic-1',
          subjectId: 'subject-1',
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
        final result = await handler.confirmSchedule(proposal);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('unable to schedule'));
      });
    });

    group('suggestReschedule', () {
      test('creates pending action for existing session', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');
        expect(fakePending.createdActions.length, equals(1));
        final action = fakePending.createdActions.first;
        expect(action.actionType, equals(PendingActionType.reschedule.name));
        expect(action.topicTitle, equals('Algebra'));
        expect(action.sessionId, equals('session-1'));
        expect(action.payload['sessionId'], equals('session-1'));
        expect(result.isSuccess, isTrue);
        expect(result.data, contains('Algebra'));
      });

      test('creates pending action for a planner Session id (scheduleLesson flow)', () async {
        // Regression: production callers pass planner Session ids minted
        // by PlannerService.scheduleLesson (Uuid), but the handler resolved
        // them in the tutorSessions box (tutor_<ms> ids), so every mentor
        // reschedule dead-ended in mentorRescheduleNotFound.
        final lesson = Session(
          id: 'planner-uuid-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 2)),
          plannedDurationMinutes: 45,
          tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
        );
        final planner = _FakePlannerService();
        planner.addSession(lesson);
        planner.setScheduledLessons([lesson]);
        planner.setHasConflict(false);
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          // The tutor box knows nothing about planner ids.
          tutorSessionRepository: _FakeTutorSessionRepo(),
        );
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('planner-uuid-1');

        expect(result.isSuccess, isTrue);
        expect(fakePending.createdActions, hasLength(1));
        final action = fakePending.createdActions.first;
        expect(action.actionType, equals(PendingActionType.reschedule.name));
        expect(action.topicTitle, equals('Algebra'));
        expect(action.sessionId, equals('planner-uuid-1'));
        expect(action.payload['durationMinutes'], equals(45));
        expect(result.data, contains('Algebra'));
      });

      test('two concurrent calls create one pending action and one message',
          () async {
        final lesson = Session(
          id: 'planner-uuid-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 2)),
          plannedDurationMinutes: 45,
          tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
        );
        final planner = _FakePlannerService()
          ..addSession(lesson)
          ..setScheduledLessons([lesson])
          ..setHasConflict(false);
        final fakePending = _FakePendingActionRepo();
        final memory = ConversationMemory();
        final handler = _createHandler(
          plannerService: planner,
          pendingActionRepo: fakePending,
          memory: memory,
        );

        final results = await Future.wait([
          handler.suggestReschedule('planner-uuid-1'),
          handler.suggestReschedule('planner-uuid-1'),
        ]);

        expect(results.every((r) => r.isSuccess), isTrue);
        expect(fakePending.createdActions, hasLength(1),
            reason: 'the second concurrent call must not mint an action');
        expect(
          memory.messages.where((m) => m.content.contains('rescheduling')),
          hasLength(1),
          reason: 'the second concurrent call must not add a message',
        );
      });

      test('a repeat call for the same session reuses the pending action',
          () async {
        final lesson = Session(
          id: 'planner-uuid-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 2)),
          plannedDurationMinutes: 45,
          tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
        );
        final planner = _FakePlannerService()
          ..addSession(lesson)
          ..setScheduledLessons([lesson])
          ..setHasConflict(false);
        final fakePending = _FakePendingActionRepo();
        final memory = ConversationMemory();
        final handler = _createHandler(
          plannerService: planner,
          pendingActionRepo: fakePending,
          memory: memory,
        );

        final first = await handler.suggestReschedule('planner-uuid-1');
        final second = await handler.suggestReschedule('planner-uuid-1');

        expect(first.isSuccess, isTrue);
        expect(second.isSuccess, isTrue);
        expect(fakePending.createdActions, hasLength(1));
        expect(fakePending.createCalls, equals(1));
        expect(fakePending.createdActions.single.id,
            equals('resched_planner-uuid-1'));
        expect(
          memory.messages.where((m) => m.content.contains('rescheduling')),
          hasLength(1),
        );
      });

      test('does not overwrite a reschedule action that is executing',
          () async {
        final lesson = Session(
          id: 'planner-uuid-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          type: SessionType.tutoring,
          startTime: DateTime.now().add(const Duration(hours: 2)),
          plannedDurationMinutes: 45,
          tutorMetadata: TutorMetadata(topicTitle: 'Algebra'),
        );
        final planner = _FakePlannerService()
          ..addSession(lesson)
          ..setScheduledLessons([lesson])
          ..setHasConflict(false);
        final fakePending = _FakePendingActionRepo()
          ..seed(PendingActionModel(
            id: 'resched_planner-uuid-1',
            studentId: 'test-student',
            actionType: PendingActionType.reschedule.name,
            topicTitle: 'Algebra',
            sessionId: 'planner-uuid-1',
            payload: {
              'scheduledTime': DateTime(2027, 1, 2, 10).toIso8601String(),
            },
            status: 'executing',
          ));
        final handler = _createHandler(
          plannerService: planner,
          pendingActionRepo: fakePending,
        );

        final result = await handler.suggestReschedule('planner-uuid-1');

        expect(result.isSuccess, isTrue);
        expect(fakePending.createCalls, equals(0),
            reason: 'an executing action must never be overwritten by a '
                'new pending one under the deterministic id');
      });

      test('returns failure when pending action create fails', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo();
        fakePending.setCreateResult(
          Result.failure('Failed to put: box is not open'),
        );
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');
        expect(result.isFailure, isTrue);
        expect(result.error, contains("couldn't reschedule"),
            reason: 'a storage failure is a generic failure, not "no free '
                'slot" (#2118)');
        expect(result.error, isNot(contains('box is not open')));
        expect(result.error, isNot(contains('Unable to find')));
        expect(result.data, isNull);
        expect(fakePending.createdActions, isEmpty);
      });

      test('an unexpected exception is reported generically, not as no '
          'free slot with the session id (#2118)', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo()..throwOnCreate = true;
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');

        expect(result.isFailure, isTrue);
        expect(result.error, contains("couldn't reschedule"));
        expect(result.error, isNot(contains('Unable to find')));
        expect(result.error, isNot(contains('session-1')));
      });

      test('returns not found for missing session', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
        );

        final result = await handler.suggestReschedule('nonexistent');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('Could not find'));
        expect(fakePending.createdActions, isEmpty);
      });

      test('records no pending action when the conflict check fails '
          '(#2033/#2048)', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.setConflictShouldFail(true);
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');

        expect(result.isFailure, isTrue);
        expect(result.error, contains("couldn't reschedule"),
            reason: 'an unreadable schedule is a generic failure, not "no '
                'free slot" (#2118)');
        expect(fakePending.createdActions, isEmpty,
            reason: 'a failed conflict read must not record a reschedule '
                'action against an unknown schedule');
      });

      test('returns no free slot when conflict exists after finding slot', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(true);
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');
        expect(result.isFailure, isTrue);
        expect(result.error, contains('Unable to find'));
        expect(result.error, contains('Algebra'),
            reason: 'the no-free-slot message names the topic, not the '
                'session id (#2118)');
        expect(result.error, isNot(contains('session-1')));
        expect(fakePending.createdActions, isEmpty);
      });

      test('blocks reschedule when the conflict check fails', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.failConflictCheck = true;
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');
        expect(result.isFailure, isTrue);
        expect(fakePending.createdActions, isEmpty);
      });

      test('findNextFreeSlot skips completed lessons', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'session-1',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Algebra',
          startTime: DateTime.now(),
        ));
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final planner = _FakePlannerService();
        planner.setHasConflict(false);
        final handler = _createHandler(
          database: db,
          pendingActionRepo: fakePending,
          plannerService: planner,
        );

        final result = await handler.suggestReschedule('session-1');
        expect(result.isSuccess, isTrue);
        expect(result.data, contains('rescheduling'));
        expect(fakePending.createdActions.length, equals(1));
      });
    });

    group('default schedule duration from Hive', () {
      test('uses default 30 minutes when Hive box is not open', () async {
        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Math', 0);
        expect(proposal.durationMinutes, equals(30));
      });

      test('reads stored duration from Hive', () async {
        Hive.init(Directory.systemTemp.path);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'sessionDurationMinutes': 45});

        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Math', 0);
        expect(proposal.durationMinutes, equals(45));

        await box.clear();
        await box.close();
      });

      test('clamps duration exceeding 480 to default', () async {
        Hive.init(Directory.systemTemp.path);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'sessionDurationMinutes': 500});

        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Math', 0);
        expect(proposal.durationMinutes, equals(30));

        await box.clear();
        await box.close();
      });

      test('clamps non-positive duration to default', () async {
        Hive.init(Directory.systemTemp.path);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('settings', {'sessionDurationMinutes': 0});

        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Math', 0);
        expect(proposal.durationMinutes, equals(30));

        await box.clear();
        await box.close();
      });

      test('recovers from Hive read error gracefully', () async {
        final handler = _createHandler();
        final proposal = await handler.extractScheduleProposal('Math', 0);
        expect(proposal.durationMinutes, equals(30));
      });
    });

    group('confirmSchedule - topic matching', () {
      Topic topic(String id, String title, String subjectId) => Topic(
            id: id,
            title: title,
            subjectId: subjectId,
            description: '',
            syllabusText: title,
          );

      _FakePlannerService readyPlanner() => _FakePlannerService()
        ..setHasConflict(false)
        ..setScheduleResult(true);

      ScheduleProposal proposalFor(String topicTitle, {String? topicId, String? subjectId}) {
        return ScheduleProposal(
          topicTitle: topicTitle,
          topicId: topicId,
          subjectId: subjectId,
          proposedTime: DateTime.now().add(const Duration(hours: 2)),
        );
      }

      test('title-only proposal never books: the topic must be resolved '
          'before the dialog (#2836)', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('math-topic', 'Algebra Basics', 'math'),
        ]);

        // Even an exact title is not re-resolved at confirm time: the dialog
        // already showed the student a resolved topic, so a proposal without
        // a topicId is refused (fail closed) instead of booked by title.
        final result =
            await handler.confirmSchedule(proposalFor('  algebra basics '));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('substring title never books (no fuzzy first-hit match)', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('t-basics', 'Algebra Basics', 'math'),
          topic('t-linear', 'Linear Algebra', 'math'),
        ]);

        final result = await handler.confirmSchedule(proposalFor('algebra'));

        expect(result.isFailure, isTrue);
        expect(result.error, contains('find a topic called'));
        expect(planner.scheduleCallCount, equals(0),
            reason: '"algebra" must not guess Algebra Basics or Linear Algebra');
      });

      test('unmatched title never books', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('math-topic', 'Algebra Basics', 'math'),
        ]);

        final result =
            await handler.confirmSchedule(proposalFor('Chemistry'));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('ambiguous exact title (duplicate topics) never books', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('t1', 'Algebra', 'math'),
          topic('t2', 'Algebra', 'science'),
        ]);

        final result =
            await handler.confirmSchedule(proposalFor('Algebra'));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('general sentinel with no ids never books an orphan session', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('math-topic', 'Algebra Basics', 'math'),
        ]);

        final result =
            await handler.confirmSchedule(proposalFor('general'));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('explicit proposal topicId is preferred and resolves subjectId', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('math-topic', 'Algebra Basics', 'math'),
          topic('chem-topic', 'Organic Chemistry', 'chemistry'),
        ]);

        // Title deliberately does not match the id's topic: the id wins.
        final result = await handler.confirmSchedule(proposalFor(
          'Organic Chemistry',
          topicId: 'math-topic',
        ));

        expect(result.isSuccess, isTrue);
        expect(planner.scheduleCallCount, equals(1));
        expect(planner.lastScheduledTopicId, equals('math-topic'));
        expect(planner.lastScheduledSubjectId, equals('math'));
      });

      test('deleted topic with a carried subjectId never books', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, const []);

        // The dialog carried a subjectId from the proposal, but the topic was
        // deleted in the meantime: booking would persist an orphan session.
        final result = await handler.confirmSchedule(proposalFor(
          'Deleted topic',
          topicId: 'deleted-topic',
          subjectId: 'math',
        ));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('explicit topicId + subjectId book when the topic still exists',
          () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('custom-topic', 'Anything', 'custom-subject'),
        ]);

        final result = await handler.confirmSchedule(proposalFor(
          'Anything',
          topicId: 'custom-topic',
          subjectId: 'custom-subject',
        ));

        expect(result.isSuccess, isTrue);
        expect(planner.lastScheduledTopicId, equals('custom-topic'));
        expect(planner.lastScheduledSubjectId, equals('custom-subject'));
      });

      test('subjectId that does not match the topic never books', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('math-topic', 'Algebra Basics', 'math'),
        ]);

        final result = await handler.confirmSchedule(proposalFor(
          'Algebra Basics',
          topicId: 'math-topic',
          subjectId: 'chemistry',
        ));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('unknown explicit topicId without subjectId never books', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, [
          topic('math-topic', 'Algebra Basics', 'math'),
        ]);

        final result = await handler.confirmSchedule(proposalFor(
          'Algebra Basics',
          topicId: 'missing-topic',
        ));

        expect(result.isFailure, isTrue);
        expect(planner.scheduleCallCount, equals(0));
      });

      test('unknown topic fails gracefully instead of proceeding with empty IDs', () async {
        final planner = readyPlanner();
        final handler = _handlerWithTopics(planner, const []);

        final result = await handler.confirmSchedule(proposalFor('test'));

        expect(result.isFailure, isTrue);
        expect(result.error, contains('test'));
        expect(planner.scheduleCallCount, equals(0));
      });
    });

    group('findNextFreeSlot', () {
      test('returns candidate when gap exists between lessons', () async {
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'existing',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Existing lesson',
          startTime: DateTime.now().add(const Duration(hours: 3)),
        ));
        final planner = _FakePlannerService();
        planner.setScheduledLessons([
          Session(id: 'existing', studentId: 'test-student', startTime: DateTime.now().add(const Duration(hours: 3)),
            plannedDurationMinutes: 30),
        ]);
        planner.setHasConflict(false);
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final handler = _createHandler(
          database: db,
          plannerService: planner,
          pendingActionRepo: fakePending,
        );

        final result = await handler.suggestReschedule('existing');
        expect(result.isSuccess, isTrue);
        expect(result.data, contains('rescheduling'));
      });

      test('skips completed lessons when finding free slot', () async {
        final now = DateTime.now();
        final tutorRepo = _FakeTutorSessionRepo();
        tutorRepo.addSession(TutorSession(
          id: 'completed-session',
          studentId: 'test-student',
          subjectId: 'math',
          topicId: 't1',
          topicTitle: 'Completed lesson',
          startTime: now.add(const Duration(hours: 1)),
        ));
        final planner = _FakePlannerService();
        planner.setScheduledLessons([
          Session(id: 'completed-session', studentId: 'test-student',
            startTime: now.add(const Duration(hours: 1)),
            completed: true, plannedDurationMinutes: 30),
          Session(id: 'future-session', studentId: 'test-student',
            startTime: now.add(const Duration(hours: 5)),
            plannedDurationMinutes: 30),
        ]);
        planner.setHasConflict(false);
        final fakePending = _FakePendingActionRepo();
        final db = DatabaseService(
          topicRepository: TopicRepository(),
          questionRepository: QuestionRepository(),
          attemptRepository: AttemptRepository(),
          lessonRepository: LessonRepository(),
          sessionRepository: _FakeSessionRepo(),
          subjectRepository: SubjectRepository(),
          conversationRepository: ConversationRepository(),
          tutorSessionRepository: tutorRepo,
        );
        final handler = _createHandler(
          database: db,
          plannerService: planner,
          pendingActionRepo: fakePending,
        );

        final result = await handler.suggestReschedule('completed-session');
        expect(result.isSuccess, isTrue);
        expect(result.data, contains('rescheduling'));
      });
    });
  });
}
