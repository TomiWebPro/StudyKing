import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/engagement_scheduler.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/notification_service.dart';
import 'package:studyking/core/services/proactive_engagement_triggers.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class _FixedClock implements Clock {
  final DateTime fixed;
  _FixedClock(this.fixed);
  @override
  DateTime now() => fixed;
}

class _ThrowingClock implements Clock {
  @override
  DateTime now() => throw StateError('clock boom');
}

/// Returns [fixed] for the first [throwAtCall] calls, then throws. Lets a
/// test fail only the per-build clock read after a successful evaluation.
class _CountingThrowingClock implements Clock {
  final DateTime fixed;
  static const int throwAtCall = 3;
  int calls = 0;
  _CountingThrowingClock(this.fixed);
  @override
  DateTime now() {
    calls++;
    if (calls >= throwAtCall) throw StateError('clock boom');
    return fixed;
  }
}

Question _makeQuestion(String id, {DateTime? nextReview}) {
  final now = DateTime(2026, 3, 30, 9);
  return Question(
    id: id,
    text: 'q $id',
    type: QuestionType.singleChoice,
    subjectId: 'math',
    topicId: 'topic-$id',
    createdAt: now,
    updatedAt: now,
    nextReview: nextReview,
  );
}

Session _makeStudySession(String id, DateTime start, {bool completed = true}) {
  return Session(
    id: id,
    studentId: 's1',
    startTime: start,
    completed: completed,
    actualDurationMs: completed ? 30 * 60 * 1000 : 0,
    status: completed ? SessionStatus.completed : SessionStatus.inProgress,
  );
}

Session _makeLesson(
  String id,
  DateTime start, {
  bool reminderScheduled = false,
  bool completed = false,
}) {
  return Session(
    id: id,
    studentId: 's1',
    topicId: 'topic-$id',
    startTime: start,
    completed: completed,
    status: completed ? SessionStatus.completed : SessionStatus.planned,
    tutorMetadata: TutorMetadata(topicTitle: 'Lesson $id'),
    reminderScheduled: reminderScheduled,
  );
}

class _FakeSessionRepository extends SessionRepository {
  List<Session> allSessions = const [];
  final Map<String, Session> savedSessions = {};
  bool failAll = false;
  bool throwAll = false;
  bool failSave = false;

  @override
  Future<Result<List<Session>>> getAll() async {
    if (throwAll) throw StateError('all throw');
    if (failAll) return Result.failure('all boom');
    return Result.success(allSessions);
  }

  @override
  Future<Result<Session?>> get(String key) async {
    final saved = savedSessions[key];
    if (saved != null) return Result.success(saved);
    for (final session in allSessions) {
      if (session.id == key) return Result.success(session);
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> save(String key, Session item) async {
    if (failSave) return Result.failure('save boom');
    savedSessions[key] = item;
    return Result.success(null);
  }
}

/// The clock every helper defaults to; matches `_buildTriggers` and the
/// scheduler builders in this file.
final DateTime _defaultNow = DateTime(2026, 3, 30, 9);

/// Qualifying study sessions on [days] consecutive calendar days ending
/// yesterday, so the canonical today-or-yesterday anchor keeps the streak
/// alive while today itself has no study (the at-risk shape).
List<Session> _streakEndingYesterday(int days, {DateTime? now}) {
  final today = (now ?? _defaultNow).dateOnly;
  return [
    for (var i = 1; i <= days; i++)
      _makeStudySession(
        'streak-$i',
        DateTime(today.year, today.month, today.day - i, 9),
      ),
  ];
}

/// Qualifying study sessions on [days] consecutive calendar days ending
/// today (today included, so the streak is NOT at risk).
List<Session> _streakIncludingToday(int days, {DateTime? now}) {
  final today = (now ?? _defaultNow).dateOnly;
  return [
    for (var i = 0; i < days; i++)
      _makeStudySession(
        'streak-$i',
        DateTime(today.year, today.month, today.day - i, 9),
      ),
  ];
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  List<Question> dueQuestions = const [];
  bool shouldFail = false;
  bool throwOnDue = false;

  _FakeSpacedRepetitionService()
    : super(
        questionRepo: QuestionRepository(),
        attemptRepo: AttemptRepository(),
      );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({
    DateTime? asOf,
  }) async {
    if (throwOnDue) throw StateError('sr throw');
    if (shouldFail) return Result.failure('sr boom');
    return Result.success(dueQuestions);
  }
}

class _FakePlannerService extends PlannerService {
  List<Session> lessons = [];
  bool shouldFail = false;
  bool throwOnGet = false;
  bool failAfterFirst = false;
  int _getCalls = 0;

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    _getCalls++;
    if (throwOnGet) throw StateError('planner throw');
    if (shouldFail || (failAfterFirst && _getCalls > 1)) {
      return Result.failure('planner boom');
    }
    return Result.success(lessons);
  }
}

class _FakeSchedulingNotificationService extends NotificationService {
  final List<({String sessionId, String title, DateTime startTime})> scheduled =
      [];
  bool failSchedule = false;
  bool throwOnSchedule = false;
  bool suppressed = false;

  @override
  Future<Result<int?>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    if (throwOnSchedule) throw StateError('schedule throw');
    if (failSchedule) return Result.failure('schedule boom');
    if (suppressed) return Result.success(null);
    scheduled.add((
      sessionId: sessionId,
      title: lessonTitle,
      startTime: startTime,
    ));
    return Result.success(1);
  }
}

ProactiveEngagementTriggers _buildTriggers({
  _FakeSessionRepository? sessions,
  _FakeSpacedRepetitionService? spaced,
  _FakePlannerService? planner,
  RestDaysLoader? restDaysLoader,
  DateTime? now,
  Clock? clock,
}) {
  final resolvedClock = clock ?? _FixedClock(now ?? DateTime(2026, 3, 30, 9));
  final spacedFake = spaced ?? _FakeSpacedRepetitionService();
  final plannerFake = planner ?? _FakePlannerService();
  return ProactiveEngagementTriggers(
    sessionRepository: sessions ?? _FakeSessionRepository(),
    dueReviewCountLoader: ({DateTime? asOf}) async {
      final dueResult = await spacedFake.getQuestionsDueForReview(asOf: asOf);
      if (dueResult.isFailure) return Result.failure(dueResult.error);
      return Result.success((dueResult.data ?? []).length);
    },
    scheduledLessonsLoader: () => plannerFake.getScheduledLessons(),
    restDaysLoader: restDaysLoader,
    l10n: lookupAppLocalizations(const Locale('en')),
    clock: resolvedClock,
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('en');
  });

  group('ProactiveEngagementTriggers.checkStreakAtRisk', () {
    test(
      'at risk when the streak ended yesterday and today has no study',
      () async {
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(4);
        final triggers = _buildTriggers(sessions: sessions);

        final result = await triggers.checkStreakAtRisk();

        expect(result.isSuccess, isTrue);
        expect(result.data!.consecutiveDays, 4);
        expect(result.data!.studiedToday, isFalse);
        expect(result.data!.atRisk, isTrue);
      },
    );

    test(
      'a planned rest day today preserves the streak and is not at risk '
      '(#3958)',
      () async {
        final now = _defaultNow;
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(4, now: now);
        final triggers = _buildTriggers(
          sessions: sessions,
          now: now,
          restDaysLoader: () async => Result.success({now.dateOnly}),
        );

        final result = await triggers.checkStreakAtRisk();

        expect(result.isSuccess, isTrue);
        expect(result.data!.consecutiveDays, 4);
        expect(result.data!.studiedToday, isFalse);
        expect(result.data!.atRisk, isFalse);
      },
    );

    test(
      'a failed rest-day read falls back to no rest days, never a zeroed '
      'streak (#3958)',
      () async {
        final now = _defaultNow;
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(4, now: now);
        final triggers = _buildTriggers(
          sessions: sessions,
          now: now,
          restDaysLoader: () async => Result.failure('plan boom'),
        );

        final result = await triggers.checkStreakAtRisk();

        expect(result.isSuccess, isTrue);
        expect(result.data!.consecutiveDays, 4);
        expect(result.data!.atRisk, isTrue);
      },
    );

    test('not at risk once today has study', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakIncludingToday(4);
      final triggers = _buildTriggers(sessions: sessions);

      final result = await triggers.checkStreakAtRisk();

      expect(result.isSuccess, isTrue);
      expect(result.data!.consecutiveDays, 4);
      expect(result.data!.studiedToday, isTrue);
      expect(result.data!.atRisk, isFalse);
    });

    test('no streak means nothing at risk', () async {
      final sessions = _FakeSessionRepository()..allSessions = const [];
      final triggers = _buildTriggers(sessions: sessions);

      final result = await triggers.checkStreakAtRisk();

      expect(result.isSuccess, isTrue);
      expect(result.data!.consecutiveDays, 0);
      expect(result.data!.atRisk, isFalse);
    });

    test('a streak older than yesterday is stale: zero, not at risk', () async {
      final now = _defaultNow;
      final sessions = _FakeSessionRepository()
        ..allSessions = [
          _makeStudySession(
            'old-1',
            DateTime(now.year, now.month, now.day - 2, 9),
          ),
          _makeStudySession(
            'old-2',
            DateTime(now.year, now.month, now.day - 3, 9),
          ),
        ];
      final triggers = _buildTriggers(sessions: sessions, now: now);

      final result = await triggers.checkStreakAtRisk();

      expect(result.isSuccess, isTrue);
      expect(result.data!.consecutiveDays, 0);
      expect(result.data!.atRisk, isFalse);
    });

    test(
      'cancelled zero-duration session today does not count as study',
      () async {
        final now = _defaultNow;
        final cancelled = Session(
          id: 'cancelled-today',
          studentId: 's1',
          startTime: now.subtract(const Duration(hours: 1)),
          completed: true,
          actualDurationMs: 0,
          status: SessionStatus.cancelled,
        );
        final sessions = _FakeSessionRepository()
          ..allSessions = [..._streakEndingYesterday(2, now: now), cancelled];
        final triggers = _buildTriggers(sessions: sessions, now: now);

        final result = await triggers.checkStreakAtRisk();

        expect(result.isSuccess, isTrue);
        expect(result.data!.studiedToday, isFalse);
        expect(result.data!.consecutiveDays, 2);
        expect(result.data!.atRisk, isTrue);
      },
    );

    test('zero-duration completed planned lesson does not qualify', () async {
      final now = _defaultNow;
      final planned = Session(
        id: 'planned-today',
        studentId: 's1',
        startTime: now.subtract(const Duration(hours: 2)),
        // A dismissed planned lesson historically persisted
        // completed: true with no duration and no endTime.
        completed: true,
        actualDurationMs: 0,
        status: SessionStatus.completed,
      );
      final sessions = _FakeSessionRepository()..allSessions = [planned];
      final triggers = _buildTriggers(sessions: sessions, now: now);

      final result = await triggers.checkStreakAtRisk();

      expect(result.isSuccess, isTrue);
      expect(result.data!.studiedToday, isFalse);
      expect(result.data!.consecutiveDays, 0);
    });

    test('counts calendar days across a DST transition', () async {
      // US DST starts 2026-03-08: the 23h day must not break the walk.
      final now = DateTime(2026, 3, 9, 9);
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(3, now: now);
      final triggers = _buildTriggers(sessions: sessions, now: now);

      final result = await triggers.checkStreakAtRisk();

      expect(result.isSuccess, isTrue);
      expect(result.data!.consecutiveDays, 3);
    });

    test(
      'repository failure surfaces as Result.failure, never throws',
      () async {
        final sessions = _FakeSessionRepository()..failAll = true;
        final triggers = _buildTriggers(sessions: sessions);

        final result = await triggers.checkStreakAtRisk();

        expect(result.isFailure, isTrue);
      },
    );
  });

  group('ProactiveEngagementTriggers.getDueReviewCount', () {
    test('counts due questions from the spaced-repetition service', () async {
      final spaced = _FakeSpacedRepetitionService()
        ..dueQuestions = [
          _makeQuestion('a'),
          _makeQuestion('b'),
          _makeQuestion('c'),
        ];
      final triggers = _buildTriggers(spaced: spaced);

      final result = await triggers.getDueReviewCount();

      expect(result.isSuccess, isTrue);
      expect(result.data, 3);
    });

    test('zero when nothing is due', () async {
      final triggers = _buildTriggers();

      final result = await triggers.getDueReviewCount();

      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
    });

    test('service failure surfaces as Result.failure', () async {
      final spaced = _FakeSpacedRepetitionService()..shouldFail = true;
      final triggers = _buildTriggers(spaced: spaced);

      final result = await triggers.getDueReviewCount();

      expect(result.isFailure, isTrue);
    });
  });

  group('ProactiveEngagementTriggers.getImminentLessons', () {
    test(
      'returns lessons inside the calendar-day window, soonest first',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final planner = _FakePlannerService()
          ..lessons = [
            _makeLesson('late', now.add(const Duration(hours: 20))),
            _makeLesson('soon', now.add(const Duration(hours: 2))),
            _makeLesson('far', now.add(const Duration(days: 3))),
          ];
        final triggers = _buildTriggers(planner: planner, now: now);

        final result = await triggers.getImminentLessons(
          windowDays: 1,
          asOf: now,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.map((s) => s.id).toList(), ['soon', 'late']);
      },
    );

    test('window end is inclusive at exactly one calendar day ahead', () async {
      // DST-safe wall-clock semantics: a lesson at the same wall time
      // exactly one calendar day ahead is still "within 1 day".
      final now = DateTime(2026, 3, 30, 9);
      final planner = _FakePlannerService()
        ..lessons = [
          _makeLesson('edge', DateTime(2026, 3, 31, 9)),
          _makeLesson('past-edge', DateTime(2026, 3, 31, 9, 1)),
        ];
      final triggers = _buildTriggers(planner: planner, now: now);

      final result = await triggers.getImminentLessons(
        windowDays: 1,
        asOf: now,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.map((s) => s.id).toList(), ['edge']);
    });

    test('excludes past, completed and finished lessons', () async {
      final now = DateTime(2026, 3, 30, 9);
      final planner = _FakePlannerService()
        ..lessons = [
          _makeLesson('past', now.subtract(const Duration(hours: 1))),
          _makeLesson(
            'done',
            now.add(const Duration(hours: 3)),
            completed: true,
          ),
          Session(
            id: 'finished',
            studentId: 's1',
            startTime: now.add(const Duration(hours: 3)),
            endTime: now.add(const Duration(hours: 4)),
            status: SessionStatus.planned,
          ),
        ];
      final triggers = _buildTriggers(planner: planner, now: now);

      final result = await triggers.getImminentLessons(
        windowDays: 1,
        asOf: now,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });
  });

  group('ProactiveEngagementTriggers.evaluateAll', () {
    test(
      'aggregates streak + revision + pre-lesson without opening chat',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(3);
        final spaced = _FakeSpacedRepetitionService()
          ..dueQuestions = [_makeQuestion('a'), _makeQuestion('b')];
        final planner = _FakePlannerService()
          ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))];
        final triggers = _buildTriggers(
          sessions: sessions,
          spaced: spaced,
          planner: planner,
          now: now,
        );

        final result = await triggers.evaluateAll(asOf: now);

        expect(result.isSuccess, isTrue);
        final summary = result.data!;
        expect(summary.streakAtRisk, isTrue);
        expect(summary.consecutiveDays, 3);
        expect(summary.dueReviewCount, 2);
        expect(summary.revisionDue, isTrue);
        expect(summary.imminentLessons.map((s) => s.id), ['l1']);
        expect(summary.hasAnyTrigger, isTrue);
      },
    );

    test('quiet day reports no triggers', () async {
      final now = DateTime(2026, 3, 30, 9);
      final sessions = _FakeSessionRepository()..allSessions = const [];
      final triggers = _buildTriggers(sessions: sessions, now: now);

      final result = await triggers.evaluateAll(asOf: now);

      expect(result.isSuccess, isTrue);
      expect(result.data!.hasAnyTrigger, isFalse);
    });

    test(
      'one failing source degrades instead of failing the summary',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(2);
        final spaced = _FakeSpacedRepetitionService()..shouldFail = true;
        final triggers = _buildTriggers(
          sessions: sessions,
          spaced: spaced,
          now: now,
        );

        final result = await triggers.evaluateAll(asOf: now);

        expect(result.isSuccess, isTrue);
        expect(result.data!.streakAtRisk, isTrue);
        expect(result.data!.dueReviewCount, 0);
      },
    );
  });

  group('ProactiveEngagementTriggers.buildTriggerNudges', () {
    test('builds one nudge per firing trigger with the right types', () async {
      final now = DateTime(2026, 3, 30, 9);
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(5);
      final spaced = _FakeSpacedRepetitionService()
        ..dueQuestions = [
          _makeQuestion('a'),
          _makeQuestion('b'),
          _makeQuestion('c'),
          _makeQuestion('d'),
        ];
      final planner = _FakePlannerService()
        ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 6)))];
      final triggers = _buildTriggers(
        sessions: sessions,
        spaced: spaced,
        planner: planner,
        now: now,
      );

      final result = await triggers.buildTriggerNudges('s1', asOf: now);

      expect(result.isSuccess, isTrue);
      final byType = <String, List<TriggerNudgeSpec>>{};
      for (final n in result.data!) {
        byType.putIfAbsent(n.nudgeType, () => []).add(n);
      }
      expect(byType[NudgeType.planAdjustment.name], hasLength(1));
      expect(byType[NudgeType.revision.name], hasLength(1));
      expect(byType[NudgeType.lessonReminder.name], hasLength(1));
      // Localized bodies carry the live counts/titles, not placeholders.
      expect(
        byType[NudgeType.planAdjustment.name]!.single.message,
        contains('5'),
      );
      expect(byType[NudgeType.revision.name]!.single.message, contains('4'));
      expect(
        byType[NudgeType.lessonReminder.name]!.single.message,
        contains('Lesson l1'),
      );
    });

    test('high streak severity at seven days', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(9);
      final triggers = _buildTriggers(sessions: sessions);

      final result = await triggers.buildTriggerNudges('s1');

      expect(result.isSuccess, isTrue);
      expect(result.data!.single.severity, NudgeSeverity.high.name);
    });

    test(
      'skips lessons whose OS alarm is already armed (no double-fire)',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final planner = _FakePlannerService()
          ..lessons = [
            _makeLesson(
              'armed',
              now.add(const Duration(hours: 4)),
              reminderScheduled: true,
            ),
          ];
        final triggers = _buildTriggers(planner: planner, now: now);

        final result = await triggers.buildTriggerNudges('s1', asOf: now);

        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
      },
    );

    test('empty when nothing fires', () async {
      final triggers = _buildTriggers();

      final result = await triggers.buildTriggerNudges('s1');

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });
  });

  group('ProactiveEngagementTriggers.armPreLessonReminders', () {
    test('arms lessons lacking an OS alarm and returns the count', () async {
      final now = DateTime(2026, 3, 30, 9);
      final planner = _FakePlannerService()
        ..lessons = [
          _makeLesson('l1', now.add(const Duration(hours: 4))),
          _makeLesson(
            'l2',
            now.add(const Duration(hours: 8)),
            reminderScheduled: true,
          ),
          _makeLesson('far', now.add(const Duration(days: 4))),
        ];
      final notif = _FakeSchedulingNotificationService();
      final triggers = _buildTriggers(planner: planner, now: now);

      final result = await triggers.armPreLessonReminders(
        notificationService: notif,
        asOf: now,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
      expect(notif.scheduled.map((s) => s.sessionId), ['l1']);
    });

    test('zero when nothing is imminent', () async {
      final notif = _FakeSchedulingNotificationService();
      final triggers = _buildTriggers();

      final result = await triggers.armPreLessonReminders(
        notificationService: notif,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
      expect(notif.scheduled, isEmpty);
    });

    test('a failed arm is skipped, the run still succeeds', () async {
      final now = DateTime(2026, 3, 30, 9);
      final planner = _FakePlannerService()
        ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 4)))];
      final notif = _FakeSchedulingNotificationService()..failSchedule = true;
      final triggers = _buildTriggers(planner: planner, now: now);

      final result = await triggers.armPreLessonReminders(
        notificationService: notif,
        asOf: now,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
    });

    test('persists reminderScheduled so later runs skip the lesson', () async {
      final now = DateTime(2026, 3, 30, 9);
      final lesson = _makeLesson('l1', now.add(const Duration(hours: 4)));
      final planner = _FakePlannerService()..lessons = [lesson];
      final sessions = _FakeSessionRepository()..allSessions = [lesson];
      final notif = _FakeSchedulingNotificationService();
      final triggers = _buildTriggers(
        sessions: sessions,
        planner: planner,
        now: now,
      );

      final first = await triggers.armPreLessonReminders(
        notificationService: notif,
        asOf: now,
      );
      expect(first.data, 1);
      expect(sessions.savedSessions['l1']?.reminderScheduled, isTrue);

      // The next run reads the persisted flag and does not re-arm.
      planner.lessons = [sessions.savedSessions['l1']!];
      final second = await triggers.armPreLessonReminders(
        notificationService: notif,
        asOf: now,
      );
      expect(second.data, 0);
      expect(notif.scheduled, hasLength(1));
    });

    test('a suppressed OS alarm is not counted and not persisted', () async {
      final now = DateTime(2026, 3, 30, 9);
      final lesson = _makeLesson('l1', now.add(const Duration(hours: 4)));
      final planner = _FakePlannerService()..lessons = [lesson];
      final sessions = _FakeSessionRepository()..allSessions = [lesson];
      final notif = _FakeSchedulingNotificationService()..suppressed = true;
      final triggers = _buildTriggers(
        sessions: sessions,
        planner: planner,
        now: now,
      );

      final result = await triggers.armPreLessonReminders(
        notificationService: notif,
        asOf: now,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 0);
      expect(
        sessions.savedSessions,
        isEmpty,
        reason: 'no OS alarm exists, so the foreground path must keep '
            'notifying instead of skipping the lesson forever',
      );
    });

    test('a failed persistence keeps the armed count and succeeds', () async {
      final now = DateTime(2026, 3, 30, 9);
      final lesson = _makeLesson('l1', now.add(const Duration(hours: 4)));
      final planner = _FakePlannerService()..lessons = [lesson];
      final sessions = _FakeSessionRepository()
        ..allSessions = [lesson]
        ..failSave = true;
      final triggers = _buildTriggers(
        sessions: sessions,
        planner: planner,
        now: now,
      );

      final result = await triggers.armPreLessonReminders(
        notificationService: _FakeSchedulingNotificationService(),
        asOf: now,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
    });
  });

  group('ProactiveEngagementTriggers failure branches', () {
    test('today-session failure surfaces as Result.failure', () async {
      final sessions = _FakeSessionRepository()..failAll = true;
      final result = await _buildTriggers(
        sessions: sessions,
      ).checkStreakAtRisk();
      expect(result.isFailure, isTrue);
    });

    test('a throwing session repository is caught, never rethrown', () async {
      final sessions = _FakeSessionRepository()..throwAll = true;
      final result = await _buildTriggers(
        sessions: sessions,
      ).checkStreakAtRisk();
      expect(result.isFailure, isTrue);
    });

    test('a throwing due-review loader is caught as Result.failure', () async {
      final spaced = _FakeSpacedRepetitionService()..throwOnDue = true;
      final result = await _buildTriggers(spaced: spaced).getDueReviewCount();
      expect(result.isFailure, isTrue);
    });

    test(
      'planner failure and planner throw both fail imminent lookup',
      () async {
        final failing = _FakePlannerService()..shouldFail = true;
        expect(
          (await _buildTriggers(
            planner: failing,
          ).getImminentLessons()).isFailure,
          isTrue,
        );
        final throwing = _FakePlannerService()..throwOnGet = true;
        expect(
          (await _buildTriggers(
            planner: throwing,
          ).getImminentLessons()).isFailure,
          isTrue,
        );
      },
    );

    test(
      'evaluateAll and buildTriggerNudges fail cleanly when clock throws',
      () async {
        final triggers = _buildTriggers(clock: _ThrowingClock());
        expect((await triggers.evaluateAll()).isFailure, isTrue);
        expect((await triggers.buildTriggerNudges('s1')).isFailure, isTrue);
      },
    );

    test(
      'buildTriggerNudges catches a throw from its own clock read',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(3);
        final triggers = _buildTriggers(
          sessions: sessions,
          clock: _CountingThrowingClock(now),
        );
        final result = await triggers.buildTriggerNudges('s1');
        expect(result.isFailure, isTrue);
      },
    );

    test('defaults to the system clock when none is injected', () async {
      final triggers = ProactiveEngagementTriggers(
        sessionRepository: _FakeSessionRepository(),
        dueReviewCountLoader: ({DateTime? asOf}) async => Result.success(0),
        scheduledLessonsLoader: () async => Result.success(const []),
        l10n: lookupAppLocalizations(const Locale('en')),
      );
      final result = await triggers.checkStreakAtRisk();
      expect(result.isSuccess, isTrue);
    });

    test('arm returns failure when imminent lessons cannot load', () async {
      final now = DateTime(2026, 3, 30, 9);
      final planner = _FakePlannerService()..shouldFail = true;
      final result = await _buildTriggers(planner: planner, now: now)
          .armPreLessonReminders(
            notificationService: _FakeSchedulingNotificationService(),
            asOf: now,
          );
      expect(result.isFailure, isTrue);
    });

    test(
      'arm with only already-armed lessons needs no notification service',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final planner = _FakePlannerService()
          ..lessons = [
            _makeLesson(
              'armed',
              now.add(const Duration(hours: 4)),
              reminderScheduled: true,
            ),
          ];
        final result = await _buildTriggers(
          planner: planner,
          now: now,
        ).armPreLessonReminders(asOf: now);
        expect(result.isSuccess, isTrue);
        expect(result.data, 0);
      },
    );

    test('arm catches a throwing schedule call as Result.failure', () async {
      final now = DateTime(2026, 3, 30, 9);
      final planner = _FakePlannerService()
        ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 4)))];
      final notif = _FakeSchedulingNotificationService()
        ..throwOnSchedule = true;
      final result = await _buildTriggers(
        planner: planner,
        now: now,
      ).armPreLessonReminders(notificationService: notif, asOf: now);
      expect(result.isFailure, isTrue);
    });

    test(
      'pre-lesson nudge falls back to topicId when lesson has no title',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final plain = Session(
          id: 'plain',
          studentId: 's1',
          topicId: 'topic-plain',
          startTime: now.add(const Duration(hours: 5)),
          status: SessionStatus.planned,
        );
        final planner = _FakePlannerService()..lessons = [plain];
        final result = await _buildTriggers(
          planner: planner,
          now: now,
        ).buildTriggerNudges('s1', asOf: now);
        expect(result.isSuccess, isTrue);
        expect(result.data!.single.message, contains('topic-plain'));
      },
    );

    test('arm falls back to topicId when lesson has no title', () async {
      final now = DateTime(2026, 3, 30, 9);
      final plain = Session(
        id: 'plain',
        studentId: 's1',
        topicId: 'topic-plain',
        startTime: now.add(const Duration(hours: 5)),
        status: SessionStatus.planned,
      );
      final planner = _FakePlannerService()..lessons = [plain];
      final notif = _FakeSchedulingNotificationService();
      final result = await _buildTriggers(
        planner: planner,
        now: now,
      ).armPreLessonReminders(notificationService: notif, asOf: now);
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
      expect(notif.scheduled.single.title, 'topic-plain');
    });
  });

  group('EngagementScheduler proactive wiring', () {
    EngagementScheduler buildScheduler({
      required _FakeSessionRepository sessions,
      required _FakeSpacedRepetitionService spaced,
      required _FakePlannerService planner,
      required _FakeSchedulerNudgeRepo nudges,
      required _FakeSchedulerNotificationService notif,
      SettingsBox? settings,
      DateTime? now,
    }) {
      final clock = _FixedClock(now ?? DateTime(2026, 3, 30, 9));
      final scheduler = EngagementScheduler(
        tracker: _FakeSchedulerTracker(),
        masteryService: _FakeSchedulerMastery(),
        notificationService: notif,
        nudgeRepository: nudges,
        adherenceRepository: _FakeSchedulerAdherenceRepo(),
        sessionRepository: sessions,
        plannerService: planner,
        spacedRepetitionService: spaced,
        config: const EngagementSchedulerConfig(studentId: 's1'),
        l10n: lookupAppLocalizations(const Locale('en')),
        settingsBox: settings,
        clock: clock,
      );
      addTearDown(scheduler.dispose);
      return scheduler;
    }

    test('no proactive deps degrades to an empty list, never throws', () async {
      final scheduler = EngagementScheduler(
        tracker: _FakeSchedulerTracker(),
        masteryService: _FakeSchedulerMastery(),
        notificationService: _FakeSchedulerNotificationService(),
        nudgeRepository: _FakeSchedulerNudgeRepo(),
        adherenceRepository: _FakeSchedulerAdherenceRepo(),
        config: const EngagementSchedulerConfig(studentId: 's1'),
        l10n: lookupAppLocalizations(const Locale('en')),
      );
      addTearDown(scheduler.dispose);

      final result = await scheduler.evaluateProactiveTriggers();

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('scheduler delegates to all three trigger sources', () async {
      final now = DateTime(2026, 3, 30, 9);
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final spaced = _FakeSpacedRepetitionService()
        ..dueQuestions = [_makeQuestion('a')];
      final planner = _FakePlannerService()
        ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))];
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: spaced,
        planner: planner,
        nudges: _FakeSchedulerNudgeRepo(),
        notif: _FakeSchedulerNotificationService(),
        now: now,
      );

      final result = await scheduler.evaluateProactiveTriggers();

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(3));
    });

    test(
      'send persists + notifies once per day (no stacked duplicates)',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(2);
        final spaced = _FakeSpacedRepetitionService()
          ..dueQuestions = [_makeQuestion('a')];
        final planner = _FakePlannerService()
          ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))];
        final nudges = _FakeSchedulerNudgeRepo();
        final notif = _FakeSchedulerNotificationService();
        final scheduler = buildScheduler(
          sessions: sessions,
          spaced: spaced,
          planner: planner,
          nudges: nudges,
          notif: notif,
          now: now,
        );

        final first = await scheduler.sendProactiveTriggerNudges();
        expect(first.isSuccess, isTrue);
        expect(nudges.stored, hasLength(3));
        final notifiedAfterFirst =
            notif.mentored + notif.generic + notif.lessons.length;

        // A repeated tick the same calendar day must not re-persist/re-notify.
        final second = await scheduler.sendProactiveTriggerNudges();
        expect(second.isSuccess, isTrue);
        expect(nudges.stored, hasLength(3));
        expect(
          notif.mentored + notif.generic + notif.lessons.length,
          notifiedAfterFirst,
        );
      },
    );

    test(
      'two lessons on one topic are each notified once, not merged',
      () async {
        // #3753: the in-memory dedupe key must be per lesson, not per
        // localized message - two lessons can share topic, title and
        // minute-precision start time.
        final now = DateTime(2026, 3, 30, 9);
        final start = now.add(const Duration(hours: 5));
        Session lesson(String id) => Session(
              id: id,
              studentId: 's1',
              topicId: 'topic-shared',
              startTime: start,
              status: SessionStatus.planned,
              tutorMetadata: TutorMetadata(topicTitle: 'Shared topic'),
            );
        final planner = _FakePlannerService()
          ..lessons = [lesson('l1'), lesson('l2')];
        final nudges = _FakeSchedulerNudgeRepo();
        final notif = _FakeSchedulerNotificationService();
        final scheduler = buildScheduler(
          sessions: _FakeSessionRepository(),
          spaced: _FakeSpacedRepetitionService(),
          planner: planner,
          nudges: nudges,
          notif: notif,
          now: now,
        );

        await scheduler.sendProactiveTriggerNudges();
        expect(notif.lessons, hasLength(2));

        // A repeated tick must not stack duplicates.
        await scheduler.sendProactiveTriggerNudges();
        expect(notif.lessons, hasLength(2));
      },
    );

    test(
      'morning check fires proactive nudges without a direct send call',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(2);
        final spaced = _FakeSpacedRepetitionService()
          ..dueQuestions = [_makeQuestion('a')];
        final planner = _FakePlannerService()
          ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))];
        final nudges = _FakeSchedulerNudgeRepo();
        final notif = _FakeSchedulerNotificationService();
        final scheduler = buildScheduler(
          sessions: sessions,
          spaced: spaced,
          planner: planner,
          nudges: nudges,
          notif: notif,
          now: now,
        );

        // Master split the daily check into morning/evening; the proactive
        // triggers ride the morning check so the scheduled timer (which
        // calls runMorningChecksNow) fires them without opening chat.
        final result = await scheduler.runMorningChecksNow();

        expect(result.isSuccess, isTrue);
        final proactiveIds = nudges.stored
            .map((n) => n.id)
            .where((id) => id.startsWith('proactive_'))
            .toList();
        expect(proactiveIds.length, 3);
        expect(notif.mentored + notif.generic + notif.lessons.length, 3);
      },
    );

    test('master toggle suppresses proactive sends', () async {
      final now = DateTime(2026, 3, 30, 9);
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final spaced = _FakeSpacedRepetitionService()
        ..dueQuestions = [_makeQuestion('a')];
      final planner = _FakePlannerService()
        ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))];
      final nudges = _FakeSchedulerNudgeRepo();
      final notif = _FakeSchedulerNotificationService();
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: spaced,
        planner: planner,
        nudges: nudges,
        notif: notif,
        settings: SettingsBox(studyRemindersEnabled: false),
        now: now,
      );

      final result = await scheduler.sendProactiveTriggerNudges();

      expect(result.isSuccess, isTrue);
      expect(nudges.stored, isEmpty);
      expect(notif.mentored + notif.generic + notif.lessons.length, 0);
    });

    test('scheduling hooks start/stop without opening chat', () async {
      final scheduler = buildScheduler(
        sessions: _FakeSessionRepository(),
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: _FakeSchedulerNudgeRepo(),
        notif: _FakeSchedulerNotificationService(),
      );

      final started = await scheduler.startProactiveTriggerChecks(
        interval: const Duration(minutes: 15),
      );
      expect(started.isSuccess, isTrue);
      final stopped = await scheduler.stopProactiveTriggerChecks();
      expect(stopped.isSuccess, isTrue);
    });

    test('due-review load failure degrades to no revision trigger', () async {
      final now = DateTime(2026, 3, 30, 9);
      final scheduler = buildScheduler(
        sessions: _FakeSessionRepository(),
        spaced: _FakeSpacedRepetitionService()..shouldFail = true,
        planner: _FakePlannerService()
          ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))],
        nudges: _FakeSchedulerNudgeRepo(),
        notif: _FakeSchedulerNotificationService(),
        now: now,
      );
      final result = await scheduler.evaluateProactiveTriggers();
      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
      expect(result.data!.single.nudgeType, NudgeType.lessonReminder.name);
    });

    test('throwing clock fails evaluate and send as Result.failure', () async {
      final scheduler = EngagementScheduler(
        tracker: _FakeSchedulerTracker(),
        masteryService: _FakeSchedulerMastery(),
        notificationService: _FakeSchedulerNotificationService(),
        nudgeRepository: _FakeSchedulerNudgeRepo(),
        adherenceRepository: _FakeSchedulerAdherenceRepo(),
        sessionRepository: _FakeSessionRepository(),
        plannerService: _FakePlannerService(),
        spacedRepetitionService: _FakeSpacedRepetitionService(),
        config: const EngagementSchedulerConfig(studentId: 's1'),
        l10n: lookupAppLocalizations(const Locale('en')),
        clock: _ThrowingClock(),
      );
      addTearDown(scheduler.dispose);
      expect((await scheduler.evaluateProactiveTriggers()).isFailure, isTrue);
      expect((await scheduler.sendProactiveTriggerNudges()).isFailure, isTrue);
    });

    test('persist failure skips the notification and still succeeds', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final nudges = _FakeSchedulerNudgeRepo()..failCreate = true;
      final notif = _FakeSchedulerNotificationService();
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: nudges,
        notif: notif,
      );
      final result = await scheduler.sendProactiveTriggerNudges();
      expect(result.isSuccess, isTrue);
      expect(nudges.stored, isEmpty);
      expect(notif.mentored, 0);
    });

    test('notify failure keeps the persisted nudge and succeeds', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final nudges = _FakeSchedulerNudgeRepo();
      final notif = _FakeSchedulerNotificationService()..failNotify = true;
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: nudges,
        notif: notif,
      );
      final result = await scheduler.sendProactiveTriggerNudges();
      expect(result.isSuccess, isTrue);
      expect(nudges.stored, hasLength(1));
      expect(notif.mentored, 0);
    });

    test(
      'a throwing notification is caught per-nudge, run still succeeds',
      () async {
        final sessions = _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(2);
        final nudges = _FakeSchedulerNudgeRepo();
        final notif = _FakeSchedulerNotificationService()..throwOnNotify = true;
        final scheduler = buildScheduler(
          sessions: sessions,
          spaced: _FakeSpacedRepetitionService(),
          planner: _FakePlannerService(),
          nudges: nudges,
          notif: notif,
        );
        final result = await scheduler.sendProactiveTriggerNudges();
        expect(result.isSuccess, isTrue);
        expect(nudges.stored, hasLength(1));
      },
    );

    test(
      'pre-lesson fallback notifies generically when lesson lookup fails',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final nudges = _FakeSchedulerNudgeRepo();
        final notif = _FakeSchedulerNotificationService();
        final scheduler = buildScheduler(
          sessions: _FakeSessionRepository(),
          spaced: _FakeSpacedRepetitionService(),
          planner: _FakePlannerService()
            ..failAfterFirst = true
            ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))],
          nudges: nudges,
          notif: notif,
          now: now,
        );
        final result = await scheduler.sendProactiveTriggerNudges();
        expect(result.isSuccess, isTrue);
        expect(nudges.stored, hasLength(1));
        expect(notif.generic, 1);
        expect(notif.lessons, isEmpty);
      },
    );

    test(
      'pre-lesson notification falls back to topicId as the title',
      () async {
        final now = DateTime(2026, 3, 30, 9);
        final plain = Session(
          id: 'plain',
          studentId: 's1',
          topicId: 'topic-plain',
          startTime: now.add(const Duration(hours: 5)),
          status: SessionStatus.planned,
        );
        final notif = _FakeSchedulerNotificationService();
        final scheduler = buildScheduler(
          sessions: _FakeSessionRepository(),
          spaced: _FakeSpacedRepetitionService(),
          planner: _FakePlannerService()..lessons = [plain],
          nudges: _FakeSchedulerNudgeRepo(),
          notif: notif,
          now: now,
        );
        final result = await scheduler.sendProactiveTriggerNudges();
        expect(result.isSuccess, isTrue);
        expect(notif.lessons.single.title, 'topic-plain');
      },
    );

    test('scheduler arm delegates and reports the armed count', () async {
      final now = DateTime(2026, 3, 30, 9);
      final notif = _FakeSchedulerNotificationService();
      final scheduler = buildScheduler(
        sessions: _FakeSessionRepository(),
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService()
          ..lessons = [_makeLesson('l1', now.add(const Duration(hours: 5)))],
        nudges: _FakeSchedulerNudgeRepo(),
        notif: notif,
        now: now,
      );
      final result = await scheduler.armProactiveLessonReminders();
      expect(result.isSuccess, isTrue);
      expect(result.data, 1);
      expect(notif.scheduledLessonIds, ['l1']);
    });

    test('throwing injected triggers fail evaluate/send/arm cleanly', () async {
      final scheduler = EngagementScheduler(
        tracker: _FakeSchedulerTracker(),
        masteryService: _FakeSchedulerMastery(),
        notificationService: _FakeSchedulerNotificationService(),
        nudgeRepository: _FakeSchedulerNudgeRepo(),
        adherenceRepository: _FakeSchedulerAdherenceRepo(),
        config: const EngagementSchedulerConfig(studentId: 's1'),
        l10n: lookupAppLocalizations(const Locale('en')),
        proactiveTriggers: _StubTriggers(const [], throwOnUpdate: true),
      );
      addTearDown(scheduler.dispose);
      expect((await scheduler.evaluateProactiveTriggers()).isFailure, isTrue);
      expect((await scheduler.sendProactiveTriggerNudges()).isFailure, isTrue);
      expect((await scheduler.armProactiveLessonReminders()).isFailure, isTrue);
    });

    test('over-long mentor message is truncated when notified', () async {
      final now = DateTime(2026, 3, 30, 9);
      final stub = _StubTriggers([
        TriggerNudgeSpec(
          id: 'proactive_streak_long_s1',
          studentId: 's1',
          nudgeType: 'planAdjustment',
          message: 'x' * 200,
          severity: 'medium',
          sentAt: now,
        ),
      ]);
      final nudges = _FakeSchedulerNudgeRepo();
      final notif = _FakeSchedulerNotificationService();
      final scheduler = EngagementScheduler(
        tracker: _FakeSchedulerTracker(),
        masteryService: _FakeSchedulerMastery(),
        notificationService: notif,
        nudgeRepository: nudges,
        adherenceRepository: _FakeSchedulerAdherenceRepo(),
        config: const EngagementSchedulerConfig(studentId: 's1'),
        l10n: lookupAppLocalizations(const Locale('en')),
        proactiveTriggers: stub,
      );
      addTearDown(scheduler.dispose);
      final result = await scheduler.sendProactiveTriggerNudges();
      expect(result.isSuccess, isTrue);
      expect(nudges.stored.single.message, hasLength(200));
      expect(notif.mentored, 1);
    });

    test('starting again does not postpone the next check (#3758)', () async {
      final nudges = _FakeSchedulerNudgeRepo();
      final scheduler = buildScheduler(
        sessions: _FakeSessionRepository()
          ..allSessions = _streakEndingYesterday(2),
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: nudges,
        notif: _FakeSchedulerNotificationService(),
      );
      const interval = Duration(milliseconds: 400);
      await scheduler.startProactiveTriggerChecks(interval: interval);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await scheduler.startProactiveTriggerChecks(interval: interval);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(nudges.stored, isNotEmpty);
      } finally {
        await scheduler.stopProactiveTriggerChecks();
      }
    });

    test('periodic timer fires a send without opening chat', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final nudges = _FakeSchedulerNudgeRepo();
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: nudges,
        notif: _FakeSchedulerNotificationService(),
      );
      final started = await scheduler.startProactiveTriggerChecks(
        interval: const Duration(milliseconds: 50),
      );
      expect(started.isSuccess, isTrue);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      } finally {
        await scheduler.stopProactiveTriggerChecks();
      }
      expect(nudges.stored, isNotEmpty);
    });

    test('overlapping sends share one run (in-flight guard)', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final nudges = _FakeSchedulerNudgeRepo(
        createDelay: const Duration(milliseconds: 5),
      );
      final notif = _FakeSchedulerNotificationService();
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: nudges,
        notif: notif,
      );

      // Two triggers firing at once (timer tick + morning check/run-now):
      // the second caller must join the first run instead of racing the
      // check-then-await-then-record dedupe.
      final first = scheduler.sendProactiveTriggerNudges();
      final second = scheduler.sendProactiveTriggerNudges();
      final results = await Future.wait([first, second]);

      expect(results.every((r) => r.isSuccess), isTrue);
      expect(nudges.stored, hasLength(1));
      expect(notif.mentored, 1);
    });

    test('a disposed scheduler drops proactive sends', () async {
      final sessions = _FakeSessionRepository()
        ..allSessions = _streakEndingYesterday(2);
      final nudges = _FakeSchedulerNudgeRepo();
      final scheduler = buildScheduler(
        sessions: sessions,
        spaced: _FakeSpacedRepetitionService(),
        planner: _FakePlannerService(),
        nudges: nudges,
        notif: _FakeSchedulerNotificationService(),
      );
      scheduler.dispose();

      final result = await scheduler.sendProactiveTriggerNudges();

      expect(result.isSuccess, isTrue);
      expect(nudges.stored, isEmpty);
    });
  });
}

class _FakeSchedulerAttemptRepo extends AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success([]);
}

class _FakeSchedulerTracker extends StudyProgressTracker {
  _FakeSchedulerTracker()
    : super(
        attemptRepo: _FakeSchedulerAttemptRepo(),
        l10n: lookupAppLocalizations(const Locale('en')),
      );

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async {
    return Result.success({
      'accuracy': 80,
      'totalStudyTimeHours': 1.0,
      'weeklyActivity': 5,
      'topicsStudied': 2,
      'correctAttempts': 4,
      'totalAttempts': 5,
    });
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(
    String studentId,
  ) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    return Result.success([]);
  }
}

class _FakeSchedulerMastery extends MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(
    String studentId,
  ) async {
    return Result.success([]);
  }
}

class _FakeSchedulerAdherenceRepo extends PlanAdherenceRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<int>> getConsecutiveLowAdherenceDays(
    String studentId, {
    double threshold = 0.5,
    Set<DateTime> restDays = const {},
  }) async {
    return Result.success(0);
  }

  @override
  Future<Result<List<PlanAdherenceModel>>> getByStudent(
    String studentId,
  ) async {
    return Result.success([]);
  }
}

class _FakeSchedulerNudgeRepo extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> stored = [];
  bool failCreate = false;
  final Duration createDelay;

  _FakeSchedulerNudgeRepo({this.createDelay = Duration.zero});

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(EngagementNudgeModel model) async {
    if (createDelay > Duration.zero) {
      await Future<void>.delayed(createDelay);
    }
    if (failCreate) return Result.failure('persist boom');
    stored.add(model);
    return Result.success(null);
  }

  @override
  Future<Result<List<EngagementNudgeModel>>> getByStudent(
    String studentId,
  ) async {
    return Result.success(
      stored.where((n) => n.studentId == studentId).toList(),
    );
  }
}

/// Scheduler-seam stub: lets scheduler tests drive the injected-triggers
/// path (throwing localization update, over-long mentor message) without
/// a Hive-backed session repository.
class _StubTriggers extends ProactiveEngagementTriggers {
  final List<TriggerNudgeSpec> specs;
  final bool throwOnUpdate;
  _StubTriggers(this.specs, {this.throwOnUpdate = false})
    : super(
        sessionRepository: _FakeSessionRepository(),
        dueReviewCountLoader: ({DateTime? asOf}) async => Result.success(0),
        scheduledLessonsLoader: () async => Result.success(const []),
        l10n: lookupAppLocalizations(const Locale('en')),
        clock: _FixedClock(DateTime(2026, 3, 30, 9)),
      );

  @override
  Future<Result<void>> updateLocalization(AppLocalizations l10n) {
    if (throwOnUpdate) throw StateError('l10n throw');
    return super.updateLocalization(l10n);
  }

  @override
  Future<Result<List<TriggerNudgeSpec>>> buildTriggerNudges(
    String studentId, {
    int preLessonWindowDays = 1,
    DateTime? asOf,
  }) async => Result.success(specs);
}

class _FakeSchedulerNotificationService extends NotificationService {
  int mentored = 0;
  int generic = 0;
  bool failNotify = false;
  bool throwOnNotify = false;
  bool suppressedLessonAlarm = false;
  final List<({String title, DateTime at})> lessons = [];
  final List<String> scheduledLessonIds = [];

  @override
  Future<Result<void>> showMentorMessage({
    required int id,
    required String title,
    required String body,
  }) async {
    if (throwOnNotify) throw StateError('notify throw');
    if (failNotify) return Result.failure('notify boom');
    mentored++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
    String? channelId,
    String? channelName,
    String? channelDescription,
  }) async {
    if (throwOnNotify) throw StateError('notify throw');
    if (failNotify) return Result.failure('notify boom');
    generic++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showLessonReminder({
    required int id,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    if (throwOnNotify) throw StateError('notify throw');
    if (failNotify) return Result.failure('notify boom');
    lessons.add((title: lessonTitle, at: startTime));
    return Result.success(null);
  }

  @override
  Future<Result<int?>> scheduleLessonReminder({
    required String sessionId,
    required String lessonTitle,
    required DateTime startTime,
  }) async {
    if (suppressedLessonAlarm) return Result.success(null);
    scheduledLessonIds.add(sessionId);
    return Result.success(1);
  }

  @override
  Future<Result<void>> showRevisionNudge({
    required int id,
    required String topicName,
    String? topicId,
    required int daysSinceLastPractice,
  }) async {
    generic++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showOverworkWarning({
    required int id,
    required double hoursStudied,
  }) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> showPlanAdjustmentSuggestion({
    required int id,
    required int consecutiveLowDays,
  }) async {
    generic++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> showWeeklyDigest({
    required int id,
    required String body,
  }) async {
    return Result.success(null);
  }

  @override
  Future<Result<void>> showLowMasteryWarning({
    required int id,
    required List<String> weakTopics,
  }) async {
    return Result.success(null);
  }
}
