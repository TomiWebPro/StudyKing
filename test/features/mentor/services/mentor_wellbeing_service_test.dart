import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/engagement_nudge_repository.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/mentor/services/mentor_wellbeing_service.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';

class _FakeSessionRepo extends SessionRepository {
  List<Session> _allSessions = [];
  List<Session> _todaySessions = [];
  int _todayDurationMs = 0;
  int? _consecutiveDays;
  bool _failTodayDuration = false;
  bool _failConsecutiveDays = false;
  bool _failTodaySessions = false;
  bool _failYesterdaySessions = false;
  Set<DateTime> lastRestDays = const {};

  void setAllSessions(List<Session> sessions) => _allSessions = sessions;
  void setTodaySessions(List<Session> sessions) => _todaySessions = sessions;
  void setTodayDurationMs(int ms) => _todayDurationMs = ms;
  void setConsecutiveDays(int days) => _consecutiveDays = days;
  void setFailTodayDuration() => _failTodayDuration = true;
  // Optional arg: master's rest-days test passes `true`, the #1940 tests
  // call it bare.
  void setFailConsecutiveDays([bool fail = true]) => _failConsecutiveDays = fail;
  void setFailTodaySessions() => _failTodaySessions = true;
  void setFailYesterdaySessions() => _failYesterdaySessions = true;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_allSessions);

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    final now = DateTime.now();
    final day = _dateOnly(date);
    if (day == _dateOnly(now) && _failTodaySessions) {
      return Result.failure('Simulated today session read failure');
    }
    if (day == _dateOnly(now.subtract(const Duration(days: 1))) &&
        _failYesterdaySessions) {
      return Result.failure('Simulated yesterday session read failure');
    }
    return Result.success(_todaySessions);
  }

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async =>
      _failTodayDuration
          ? Result.failure('Simulated duration read failure')
          : Result.success(_todayDurationMs);

  @override
  Future<Result<int>> getStudentStudyStreak(
    String studentId, {
    Set<DateTime> restDays = const {},
  }) async {
    lastRestDays = restDays;
    if (_failConsecutiveDays) {
      return Result.failure('simulated streak read failure');

    }
    if (_consecutiveDays != null) return Result.success(_consecutiveDays!);
    return super.getStudentStudyStreak(studentId, restDays: restDays);
  }
}

/// Session repo stub that answers per calendar date, used to verify the
/// late-night check sees last night's sessions on the morning after.
class _DateAwareSessionRepo extends _FakeSessionRepo {
  List<Session> yesterdaySessions = [];

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    if (day == today) return Result.success(_todaySessions);
    if (day == today.subtract(const Duration(days: 1))) {
      return Result.success(yesterdaySessions);
    }
    return Result.success([]);
  }
}

class _FixedClock implements Clock {
  _FixedClock(this._now);
  final DateTime _now;

  @override
  DateTime now() => _now;
}

/// Leaves streak and student scope to the real repository, on a fixed clock.
class _ClockedSessionRepo extends SessionRepository {
  _ClockedSessionRepo(this._sessions, Clock clock) : super(clock: clock);
  final List<Session> _sessions;

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_sessions);

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async =>
      Result.success(const []);

  @override
  Future<Result<int>> getTodayDurationMs(String studentId) async =>
      Result.success(0);
}

/// Files each session under its own calendar day and records which days the
/// check asked for.
class _CalendarSessionRepo extends _FakeSessionRepo {
  _CalendarSessionRepo(List<Session> sessions) {
    setAllSessions(sessions);
  }

  final List<DateTime> askedDays = [];

  @override
  Future<Result<List<Session>>> getByDate(String studentId, DateTime date) async {
    askedDays.add(date.dateOnly);
    return Result.success(_allSessions
        .where((s) => s.studentId == studentId && s.startTime.isSameDay(date))
        .toList());
  }
}

/// Faithful stand-in for the real repository's write path: records are
/// keyed by id (Hive `put` semantics, so a deterministic per-day id is a
/// duplicate rather than a second record), `getTodayCount` reflects what
/// was actually created today on top of any seeded baseline, and `create`
/// enforces the same per-day cap as the real repository (#1865/#1866).
class _FakeNudgeRepo extends EngagementNudgeRepository {
  final Map<String, EngagementNudgeModel> _nudgesById = {};
  int _todayCountBaseline = 0;
  bool _throwOnCreate = false;
  bool _throwOnGetTodayCount = false;
  bool _failOnCreate = false;

  void setTodayCount(int count) => _todayCountBaseline = count;
  void setThrowOnCreate() => _throwOnCreate = true;
  void setThrowOnGetTodayCount() => _throwOnGetTodayCount = true;
  void setFailOnCreate() => _failOnCreate = true;

  List<EngagementNudgeModel> get createdNudges =>
      List.unmodifiable(_nudgesById.values.toList());

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<int>> getTodayCount(String studentId) async {
    if (_throwOnGetTodayCount) return Result.failure('Simulated error');
    final today = DateTime.now();
    final createdToday =
        _nudgesById.values.where((n) => n.sentAt.isSameDay(today)).length;
    return Result.success(_todayCountBaseline + createdToday);
  }

  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async {
    if (_throwOnCreate) throw Exception('Simulated error');
    if (_failOnCreate) return Result.failure('Simulated write failure');
    if (_nudgesById.containsKey(nudge.id)) {
      return Result.failure('Duplicate nudge ${nudge.id}');
    }
    final today = _nudgesById.values
        .where((n) => n.sentAt.isSameDay(nudge.sentAt))
        .toList();
    final rejection = EngagementNudgeRepository.writeRejection(today, nudge);
    if (rejection != null) return Result.failure(rejection);
    final countResult = await getTodayCount(nudge.studentId);
    if (countResult.isFailure) {
      // A storage read error must never lift the cap (#1347).
      return Result.failure('count read failed: ${countResult.error}');
    }
    // The seeded baseline models nudges written by other surfaces; the
    // overwork alert has its reserved slot outside the shared budget.
    if ((countResult.data ?? 0) >=
            EngagementNudgeRepository.maxPerStudentPerDay &&
        nudge.id.split('_').first != 'overwork') {
      return Result.failure('Daily nudge cap reached');
    }
    _nudgesById[nudge.id] = nudge;
    return Result.success(null);
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  List<QuestionMasteryState> _atRisk = [];

  void setAtRiskQuestions(List<QuestionMasteryState> questions) => _atRisk = questions;

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async => Result.success(_atRisk);
}

MentorWellbeingService _createService({
  SessionRepository? sessionRepository,
  EngagementNudgeRepository? nudgeRepo,
  MasteryGraphService? masteryService,
  String localeName = 'en',
  String studentId = 'test-student',
  Future<Result<Set<DateTime>>> Function()? restDaysLoader,
  Clock? clock,
}) {
  return MentorWellbeingService(
    sessionRepository: sessionRepository ?? _FakeSessionRepo(),
    nudgeRepo: nudgeRepo ?? _FakeNudgeRepo(),
    masteryService: masteryService ?? _FakeMasteryGraphService(),
    localeName: localeName,
    studentId: studentId,
    restDaysLoader: restDaysLoader,
    clock: clock,
  );
}

/// A late-night session that actually happened (completed, with a recorded
/// duration) — the only kind the late-night check may count (#880).
Session completedLateSession(String id, DateTime startTime) => Session(
      id: id,
      studentId: 'test-student',
      startTime: startTime,
      endTime: startTime.add(const Duration(hours: 1)),
      actualDurationMs: 3600000,
      completed: true,
      status: SessionStatus.completed,
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  group('MentorWellbeingService', () {
    group('checkWellbeingAndGenerateNudges', () {
      test('returns empty list with normal activity', () async {
        final service = _createService();
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isEmpty);
      });

      test('streak nudge forwards the plan rest days (#3958)', () async {
        final sessionRepo = _FakeSessionRepo()..setConsecutiveDays(7);
        final service = _createService(
          sessionRepository: sessionRepo,
          restDaysLoader: () async =>
              Result.success({DateTime(2026, 3, 20)}),
        );

        await service.checkWellbeingAndGenerateNudges();

        expect(sessionRepo.lastRestDays, {DateTime(2026, 3, 20)});
      });

      test('a failed rest-day read falls back to no rest days (#3958)',
          () async {
        final sessionRepo = _FakeSessionRepo()..setConsecutiveDays(3);
        final service = _createService(
          sessionRepository: sessionRepo,
          restDaysLoader: () async => Result.failure('plan boom'),
        );

        await service.checkWellbeingAndGenerateNudges();

        expect(sessionRepo.lastRestDays, isEmpty);
      });

      test('creates overwork nudge when daily cap exceeded', () async {
        Hive.init(Directory.systemTemp.path);
        final box = await Hive.openBox(HiveBoxNames.settings);
        await box.put('dailyCapMinutes', 60);

        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodayDurationMs(3600000 * 2);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(nudgeRepo.createdNudges, isNotEmpty);
        expect(nudgeRepo.createdNudges.first.nudgeType, equals(NudgeType.overwork.name));

        await box.clear();
        await box.close();
      });

      test('creates wellbeing nudge for late-night sessions', () async {
        final now = DateTime.now();
        final lateNightSession = completedLateSession(
          'late-1',
          DateTime(now.year, now.month, now.day, 23, 0),
        );
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([lateNightSession]);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(nudgeRepo.createdNudges, isNotEmpty);
        expect(nudgeRepo.createdNudges.first.message, contains('late-night'));
      });

      test('creates late-night nudge for yesterday sessions on the morning after',
          () async {
        // A 23:00 session belongs to yesterday's calendar date, so the
        // 09:00 automatic check would miss it if only today's sessions
        // were evaluated.
        final yesterday = DateTime.now().subtract(const Duration(days: 1));
        final lateNightSession = completedLateSession(
          'late-yesterday',
          DateTime(
            yesterday.year,
            yesterday.month,
            yesterday.day,
            23,
            0,
          ),
        );
        final sessionRepo = _DateAwareSessionRepo();
        sessionRepo.setTodaySessions([]);
        sessionRepo.yesterdaySessions = [lateNightSession];

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(nudgeRepo.createdNudges, hasLength(1));
        expect(
          nudgeRepo.createdNudges.first.message,
          contains('1 late-night study session'),
        );
      });

      test('does not double-count a session visible on both dates', () async {
        // A date-agnostic repository returns the same late session for
        // both the today and yesterday queries; it must still count once.
        final now = DateTime.now();
        final lateNightSession = completedLateSession(
          'late-1',
          DateTime(now.year, now.month, now.day, 23, 0),
        );
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([lateNightSession]);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(nudgeRepo.createdNudges, hasLength(1));
        expect(
          nudgeRepo.createdNudges.first.message,
          contains('1 late-night study session'),
        );
      });

      group('late-night window (#1596, #1588)', () {
        Future<List<WellbeingNudgeMessage>> check(
          DateTime now,
          List<DateTime> starts, {
          _CalendarSessionRepo? repo,
        }) async {
          final service = _createService(
            sessionRepository: repo ??
                _CalendarSessionRepo([
                  for (final (i, start) in starts.indexed)
                    completedLateSession('s$i', start),
                ]),
            clock: _FixedClock(now),
          );
          return (await service.checkWellbeingAndGenerateNudges()).data!;
        }

        bool lateNight(List<WellbeingNudgeMessage> nudges) =>
            nudges.any((n) => n.id.startsWith('wellbeing_'));

        test('a start after midnight counts, 21:30 and 06:00 do not', () async {
          final now = DateTime(2026, 3, 10, 9);
          expect(lateNight(await check(now, [DateTime(2026, 3, 10, 0, 30)])),
              isTrue);
          expect(lateNight(await check(now, [DateTime(2026, 3, 9, 21, 30)])),
              isFalse);
          expect(lateNight(await check(now, [DateTime(2026, 3, 10, 6)])),
              isFalse);
        });

        test('the small hours of yesterday do not warn a second time',
            () async {
          final nudges = await check(
              DateTime(2026, 3, 11, 9), [DateTime(2026, 3, 10, 0, 30)]);
          expect(lateNight(nudges), isFalse);
        });

        test('asks for the calendar day before on both clock changes',
            () async {
          // Europe: 23-hour day on 29 March, 25-hour day on 25 October 2026.
          for (final (now, yesterday) in [
            (DateTime(2026, 3, 30, 0, 30), DateTime(2026, 3, 29)),
            (DateTime(2026, 10, 25, 23, 30), DateTime(2026, 10, 24)),
          ]) {
            final repo = _CalendarSessionRepo([
              completedLateSession(
                'late',
                DateTime(yesterday.year, yesterday.month, yesterday.day, 23),
              ),
            ]);
            final nudges = await check(now, const [], repo: repo);
            expect(repo.askedDays, [now.dateOnly, yesterday]);
            expect(lateNight(nudges), isTrue);
          }
        });
      });

      test('does not warn for a planned lesson booked later tonight', () async {
        // Regression (#880): a lesson merely booked for 23:00 (planned, no
        // recorded duration, no endTime) has not happened yet — the morning
        // check must not warn about "late-night study sessions" for it.
        final now = DateTime.now();
        final plannedSession = Session(
          id: 'planned-late',
          studentId: 'test-student',
          startTime: DateTime(now.year, now.month, now.day, 23, 0),
          status: SessionStatus.planned,
        );
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([plannedSession]);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(
          result.data!.where((m) => m.message.contains('late-night')),
          isEmpty,
        );
        expect(nudgeRepo.createdNudges, isEmpty);
      });

      test('does not warn for a cancelled late-night session', () async {
        // Regression (#880): a cancelled session never happened as booked,
        // so it must not count toward the late-night warning either.
        final now = DateTime.now();
        final cancelledSession = Session(
          id: 'cancelled-late',
          studentId: 'test-student',
          startTime: DateTime(now.year, now.month, now.day, 23, 0),
          status: SessionStatus.cancelled,
        );
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([cancelledSession]);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(
          result.data!.where((m) => m.message.contains('late-night')),
          isEmpty,
        );
        expect(nudgeRepo.createdNudges, isEmpty);
      });

      test('creates revision nudge when 3+ at-risk questions', () async {
        final now = DateTime.now();
        final atRiskQuestions = List.generate(3, (i) => QuestionMasteryState(
          studentId: 'test-student',
          questionId: 'q-$i',
          lastAttempt: now,
        ));
        final mastery = _FakeMasteryGraphService();
        mastery.setAtRiskQuestions(atRiskQuestions);

        final service = _createService(masteryService: mastery);
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(result.data!.first.message, contains('revision'));
      });

      test('does not create revision nudge with fewer than 3 at-risk questions', () async {
        final now = DateTime.now();
        final atRiskQuestions = List.generate(2, (i) => QuestionMasteryState(
          studentId: 'test-student',
          questionId: 'q-$i',
          lastAttempt: now,
        ));
        final mastery = _FakeMasteryGraphService();
        mastery.setAtRiskQuestions(atRiskQuestions);

        final service = _createService(masteryService: mastery);
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data!.where((m) => m.message.contains('revision')), isEmpty);
      });

      test('handles repository errors gracefully', () async {
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodayDurationMs(0);

        final service = _createService(sessionRepository: sessionRepo);
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isA<List<WellbeingNudgeMessage>>());
      });

      // Issue #1940: a failed duration read must be distinguishable from an
      // honest 0 minutes (logged, overwork skipped), not silently become 0.
      test('skips the overwork check when getTodayDurationMs fails', () async {
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setFailTodayDuration();
        sessionRepo.setConsecutiveDays(0);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.isSuccess, isTrue);
        expect(result.data, isEmpty);
        expect(nudgeRepo.createdNudges, isEmpty);
      });

      // Issue #1940: a failed streak read must skip the streak/inactivity
      // checks instead of falling through to "0 days" inactivity warnings.
      test('skips inactivity nudge when the streak read fails', () async {
        final old = DateTime.now().subtract(const Duration(hours: 72));
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setAllSessions([
          Session(id: 'old-1', studentId: 'test-student', startTime: old, completed: true),
        ]);
        sessionRepo.setFailConsecutiveDays();

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.isSuccess, isTrue);
        expect(nudgeRepo.createdNudges, isEmpty);
        expect(result.data!.where((m) => m.message.contains('48 hours')), isEmpty);
      });

      // Issue #1940: with yesterday's sessions unreadable the late-night
      // check is skipped (not run on half the data) and logged.
      test('skips late-night nudge when yesterday session read fails', () async {
        final now = DateTime.now();
        final lateSession = completedLateSession(
          'late-today',
          DateTime(now.year, now.month, now.day, 23, 0),
        );
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([lateSession]);
        sessionRepo.setFailYesterdaySessions();
        sessionRepo.setConsecutiveDays(1);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.isSuccess, isTrue);
        expect(nudgeRepo.createdNudges, isEmpty);
        expect(result.data!.where((m) => m.message.contains('late-night')), isEmpty);
      });

      group('inactivity nudges', () {
        late DateTime oldDate;

        setUp(() {
          oldDate = DateTime.now().subtract(const Duration(hours: 72));
        });

        Session completedSession(String id, DateTime startTime) {
          return Session(
            id: id,
            studentId: 'test-student',
            startTime: startTime,
            completed: true,
            actualDurationMs: 1800000,
          );
        }

        test('creates 48h inactivity nudge', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions([completedSession('s1', oldDate)]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(result.data!.first.message, contains('48 hours'));
        });

        test('creates 7-day inactivity nudge', () async {
          final date7d = DateTime.now().subtract(const Duration(days: 8));
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions([completedSession('s1', date7d)]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(result.data!.first.message, contains('days'));
        });

        test('creates 14-day inactivity nudge', () async {
          final date14d = DateTime.now().subtract(const Duration(days: 15));
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions([completedSession('s1', date14d)]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(result.data!.first.message, contains('days'));
        });

        test('creates 30-day inactivity nudge', () async {
          final date30d = DateTime.now().subtract(const Duration(days: 31));
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions([completedSession('s1', date30d)]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isNotEmpty);
        expect(result.data!.first.message, contains('days'));
        });
      });

      group('whose study and what counts (#1245, #4222)', () {
        final now = DateTime(2026, 3, 20, 12);

        Session studied(
          String student,
          DateTime start, {
          bool completed = false,
          int minutes = 30,
        }) =>
            Session(
              id: '$student-$start',
              studentId: student,
              startTime: start,
              completed: completed,
              actualDurationMs: minutes * 60000,
            );

        Future<List<String>> nudgeIds(List<Session> sessions) async {
          final service = _createService(
            sessionRepository: _ClockedSessionRepo(sessions, _FixedClock(now)),
            studentId: 'b',
            clock: _FixedClock(now),
          );
          return [
            for (final nudge
                in (await service.checkWellbeingAndGenerateNudges()).data!)
              nudge.id.split('_').first,
          ];
        }

        List<Session> sevenDays(String student) => [
              for (var i = 0; i < 7; i++)
                studied(student, DateTime(2026, 3, 20 - i, 10)),
            ];

        test('another student\'s streak earns no milestone', () async {
          expect(await nudgeIds(sevenDays('a')), isEmpty);
          expect(await nudgeIds(sevenDays('b')), ['streak']);
        });

        test('another student\'s study does not hide inactivity', () async {
          final own = studied('b', now.subtract(const Duration(hours: 72)));
          expect(await nudgeIds([own, studied('a', DateTime(2026, 3, 20, 9))]),
              ['inactive']);
        });

        test('practice without the completed flag is study', () async {
          final old = studied('b', DateTime(2026, 2, 1), completed: true);
          expect(await nudgeIds([old]), ['inactive']);
          expect(await nudgeIds([old, studied('b', DateTime(2026, 3, 19, 9))]),
              isEmpty);
          // Not part of a streak any more, but the latest study all the same.
          final nudges = await _createService(
            sessionRepository: _ClockedSessionRepo(
              [old, studied('b', DateTime(2026, 3, 17, 9))],
              _FixedClock(now),
            ),
            studentId: 'b',
            clock: _FixedClock(now),
          ).checkWellbeingAndGenerateNudges();
          expect(nudges.data!.single.message, contains('48 hours'));
        });

        test('a dismissed or future lesson does not hide inactivity',
            () async {
          final old = studied('b', DateTime(2026, 2, 1));
          expect(
            await nudgeIds([
              old,
              studied('b', DateTime(2026, 3, 19), completed: true, minutes: 0),
              studied('b', DateTime(2026, 3, 25), completed: true),
            ]),
            ['inactive'],
          );
        });
      });

      group('inactivity nudge types (#1799)', () {
        Session completedAt(String id, DateTime startTime) => Session(
              id: id,
              studentId: 'test-student',
              startTime: startTime,
              completed: true,
              actualDurationMs: 1800000,
            );

        // Every inactivity branch (48h / 7d / 14d / 30d) must persist
        // as planAdjustment — never overwork — so disabling overwork
        // alerts cannot silence re-engagement nudges.
        for (final (label, daysAgo) in [
          ('48h', 3),
          ('7d', 8),
          ('14d', 15),
          ('30d', 31),
        ]) {
          test('$label inactivity nudge is planAdjustment, not overwork',
              () async {
            final sessionRepo = _FakeSessionRepo();
            sessionRepo.setAllSessions([
              completedAt(
                  's1', DateTime.now().subtract(Duration(days: daysAgo))),
            ]);

            final nudgeRepo = _FakeNudgeRepo();
            final service = _createService(
              sessionRepository: sessionRepo,
              nudgeRepo: nudgeRepo,
            );

            final result = await service.checkWellbeingAndGenerateNudges();
            expect(result.data, isNotEmpty);
            final inactivity = nudgeRepo.createdNudges.where(
              (n) => n.id.startsWith('inactive_'),
            );
            expect(inactivity, hasLength(1));
            expect(inactivity.single.nudgeType,
                equals(NudgeType.planAdjustment.name));
            expect(nudgeRepo.createdNudges
                .where((n) => n.nudgeType == NudgeType.overwork.name), isEmpty);
          });
        }

        test('late-night nudge intentionally stays overwork', () async {
          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          await service.checkWellbeingAndGenerateNudges();
          final lateNight = nudgeRepo.createdNudges
              .where((n) => n.message.contains('late-night'));
          expect(lateNight, hasLength(1));
          expect(lateNight.single.nudgeType, equals(NudgeType.overwork.name));
        });
      });

      group('nudge cap limit', () {
        test('prevents additional nudges at max per day with default settings', () async {
          // Default configuration: no daily study cap configured, so
          // getDailyCapMinutes() == 0. The throttle must still apply.
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.delete('dailyCapMinutes');

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setTodayCount(5);

          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);

          await box.clear();
          await box.close();
        });

        test('still creates nudges under the limit with default settings', () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.delete('dailyCapMinutes');

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setTodayCount(3);

          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isNotEmpty);
          expect(nudgeRepo.createdNudges, isNotEmpty);

          await box.clear();
          await box.close();
        });

        test('at max per day only the reserved overwork alert persists',
            () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodayDurationMs(3600000 * 2);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setTodayCount(5);

          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          // The shared budget is spent by other writers, but the overwork
          // safety alert owns a reserved slot (#2799): it must be recorded
          // before it is shown.
          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, hasLength(1));
          expect(nudgeRepo.createdNudges, hasLength(1));
          expect(nudgeRepo.createdNudges.single.id, startsWith('overwork_'));

          // A repeat check neither stacks a second record nor re-reports.
          final repeat = await service.checkWellbeingAndGenerateNudges();
          expect(repeat.data, isEmpty);
          expect(nudgeRepo.createdNudges, hasLength(1));

          await box.clear();
          await box.close();
        });

        test('allows nudge when under daily cap limit', () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodayDurationMs(3600000 * 2);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setTodayCount(3);

          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isNotEmpty);

          await box.clear();
          await box.close();
        });

        test('handles getTodayCount failure gracefully', () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setThrowOnGetTodayCount();

          final service = _createService(nudgeRepo: nudgeRepo);

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isA<List<WellbeingNudgeMessage>>());

          await box.clear();
          await box.close();
        });

        test('creates no nudges when the count read fails (fail closed, #1347)',
            () async {
          // A failed count read used to be treated as zero, lifting the
          // daily cap: a storage error could create up to four nudges.
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.delete('dailyCapMinutes');

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setThrowOnGetTodayCount();

          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.isSuccess, isTrue);
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);

          await box.clear();
          await box.close();
        });
      });

      group('per-category enabled predicate (#2800)', () {
        test('disabling overwork drops the overwork candidate but keeps '
            'revision', () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodayDurationMs(3600000 * 2);
          final mastery = _FakeMasteryGraphService();
          mastery.setAtRiskQuestions(List.generate(3, (i) =>
              QuestionMasteryState(
                  studentId: 'test-student',
                  questionId: 'q-$i',
                  lastAttempt: now)));

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
            masteryService: mastery,
          );

          final settings = SettingsBox(overworkAlertsEnabled: false);
          final result = await service.checkWellbeingAndGenerateNudges(
            isNudgeEnabled: (nudge) =>
                settings.allowsNudge(nudge.nudgeType, nudgeId: nudge.id),
          );

          expect(result.data, hasLength(1));
          expect(result.data!.single.message, contains('revision'));
          expect(nudgeRepo.createdNudges, hasLength(1));
          expect(nudgeRepo.createdNudges.single.nudgeType,
              equals(NudgeType.revision.name));

          await box.clear();
          await box.close();
        });

        test('disabling revision drops the revision candidate', () async {
          final now = DateTime.now();
          final mastery = _FakeMasteryGraphService();
          mastery.setAtRiskQuestions(List.generate(3, (i) =>
              QuestionMasteryState(
                  studentId: 'test-student',
                  questionId: 'q-$i',
                  lastAttempt: now)));

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            nudgeRepo: nudgeRepo,
            masteryService: mastery,
          );

          final settings = SettingsBox(revisionRemindersEnabled: false);
          final result = await service.checkWellbeingAndGenerateNudges(
            isNudgeEnabled: (nudge) =>
                settings.allowsNudge(nudge.nudgeType, nudgeId: nudge.id),
          );

          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);
        });

        test('a gate that rejects every candidate persists and delivers '
            'nothing', () async {
          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges(
            isNudgeEnabled: (_) => false,
          );

          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);
        });

        test('disabling overwork or plan adjustments keeps late-night and '
            'streak nudges', () async {
          // Cause-based gate, not type-based: late-night shares the
          // overwork type and streak shares the plan-adjustment type, so a
          // type gate would silence them (architect nudge-budget-dedupe).
          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);
          sessionRepo.setConsecutiveDays(7);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );
          final settings = SettingsBox(
            overworkAlertsEnabled: false,
            planAdjustmentNotificationsEnabled: false,
          );

          final result = await service.checkWellbeingAndGenerateNudges(
            isNudgeEnabled: (nudge) =>
                settings.allowsNudge(nudge.nudgeType, nudgeId: nudge.id),
          );

          final ids = nudgeRepo.createdNudges.map((n) => n.id).toList();
          expect(ids.any((id) => id.startsWith('wellbeing_')), isTrue,
              reason: 'the overwork switch must not silence late-night '
                  'wellbeing messages');
          expect(ids.any((id) => id.startsWith('streak_')), isTrue,
              reason: 'the plan-adjustment switch must not silence streak '
                  'celebrations');
          expect(result.data, hasLength(2));
        });
      });

      group('streak messages', () {
        test('adds congratulatory streak message for 7+ consecutive days', () async {
          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions(List.generate(7, (i) => Session(
            id: 's$i', studentId: 'test-student',
            startTime: now.subtract(Duration(days: i)),
            completed: true,
            actualDurationMs: 1800000,
          )));

          final service = _createService(sessionRepository: sessionRepo);
          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isNotEmpty);
          expect(result.data!.any((m) => m.message.contains('study streak')), isTrue);
        });

        test('persists streak nudge to repository for 7+ consecutive days', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setConsecutiveDays(7);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isNotEmpty);
          expect(result.data!.any((m) => m.message.contains('study streak')), isTrue);
          expect(nudgeRepo.createdNudges, isNotEmpty);
          final persisted = nudgeRepo.createdNudges.firstWhere(
            (n) => n.message.contains('study streak'),
          );
          expect(persisted.nudgeType, equals(NudgeType.planAdjustment.name));
          expect(persisted.severity, equals(NudgeSeverity.low.name));
          expect(persisted.studentId, equals('test-student'));
        });

        test('persists streak nudge at the 14-day milestone', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setConsecutiveDays(14);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          await service.checkWellbeingAndGenerateNudges();
          expect(nudgeRepo.createdNudges, isNotEmpty);
          expect(nudgeRepo.createdNudges.any((n) => n.nudgeType == NudgeType.planAdjustment.name), isTrue);
          expect(nudgeRepo.createdNudges.first.dayCount, equals(14));
        });

        test('does not persist a streak nudge on a non-milestone day (#1865)', () async {
          // Days 8/10 are past the 7-day milestone but not a new one:
          // celebrating every day >= 7 re-fired the same nudge daily.
          for (final days in [8, 10, 13]) {
            final sessionRepo = _FakeSessionRepo();
            sessionRepo.setConsecutiveDays(days);

            final nudgeRepo = _FakeNudgeRepo();
            final service = _createService(
              sessionRepository: sessionRepo,
              nudgeRepo: nudgeRepo,
            );

            final result = await service.checkWellbeingAndGenerateNudges();
            expect(result.data!.any((m) => m.message.contains('study streak')), isFalse,
                reason: 'day $days is not a streak milestone');
            expect(nudgeRepo.createdNudges, isEmpty);
          }
        });

        test('does not persist streak nudge for fewer than 7 days', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setConsecutiveDays(3);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          await service.checkWellbeingAndGenerateNudges();
          expect(nudgeRepo.createdNudges.where((n) => n.message.contains('study streak')), isEmpty);
        });

        test('a failed streak read is unknown, not a 0-day streak '
            '(architect-marker: failure-as-empty)', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setConsecutiveDays(7);
          sessionRepo.setFailConsecutiveDays(true);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.isSuccess, isTrue);
          expect(
            nudgeRepo.createdNudges.where((n) => n.message.contains('study streak')),
            isEmpty,
          );
          // The inactivity fallback must not fire either: it is reserved
          // for a known zero streak.
          expect(
            nudgeRepo.createdNudges.where((n) => n.dayCount != null),
            isEmpty,
          );
        });
      });

      group('nudge idempotency and daily budget (#1865/#1866)', () {
        test('calling the check twice in one day creates no duplicate nudge',
            () async {
          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final first = await service.checkWellbeingAndGenerateNudges();
          expect(first.data, isNotEmpty);
          expect(nudgeRepo.createdNudges, hasLength(1));

          final second = await service.checkWellbeingAndGenerateNudges();
          expect(second.data, isEmpty,
              reason: 'the same-day repeat check must not re-report the '
                  'already-recorded nudge');
          expect(nudgeRepo.createdNudges, hasLength(1));
        });

        test('remaining budget goes to the highest-severity candidate',
            () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodayDurationMs(3600000 * 2);
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);
          final mastery = _FakeMasteryGraphService();
          mastery.setAtRiskQuestions(List.generate(
            3,
            (i) => QuestionMasteryState(
              studentId: 'test-student',
              questionId: 'q-$i',
              lastAttempt: now,
            ),
          ));

          final nudgeRepo = _FakeNudgeRepo();
          // One budget slot left of five, three candidates competing:
          // overwork (medium), late-night (low), revision (low).
          nudgeRepo.setTodayCount(EngagementNudgeRepository.maxPerStudentPerDay - 1);
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
            masteryService: mastery,
          );

          final result = await service.checkWellbeingAndGenerateNudges();

          expect(nudgeRepo.createdNudges, hasLength(1));
          expect(nudgeRepo.createdNudges.single.severity,
              equals(NudgeSeverity.medium.name),
              reason: 'the medium-severity overwork nudge must win the '
                  'last budget slot over the low-severity ones');
          expect(result.data, hasLength(1));

          await box.clear();
          await box.close();
        });

        test('duplicate-rejected first candidate backfills from the next '
            'candidate (#2802)', () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          // Overwork candidate (medium severity, tried first)…
          sessionRepo.setTodayDurationMs(3600000 * 2);
          // …and a late-night candidate (low) behind it.
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          // Seed the exact deterministic per-day overwork id so the
          // first candidate is rejected as a duplicate.
          final dayKey = '${now.year.toString().padLeft(4, '0')}'
              '${now.month.toString().padLeft(2, '0')}'
              '${now.day.toString().padLeft(2, '0')}';
          final seedResult = await nudgeRepo.create(EngagementNudgeModel(
            id: 'overwork_${dayKey}_test-student',
            studentId: 'test-student',
            nudgeType: NudgeType.overwork.name,
            message: 'seeded duplicate',
            severity: NudgeSeverity.medium.name,
          ));
          expect(seedResult.isSuccess, isTrue);
          // Seeded record (1) + baseline (3) leaves exactly ONE slot:
          // the duplicate overwork attempt must not waste it (#2802).
          nudgeRepo.setTodayCount(
              EngagementNudgeRepository.maxPerStudentPerDay - 2);
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();

          expect(result.data, hasLength(1));
          expect(result.data!.single.message, contains('late-night'));
          expect(
            nudgeRepo.createdNudges.any((n) => n.id.startsWith('wellbeing_')),
            isTrue,
            reason: 'the new late-night candidate must be persisted '
                'into the slot the duplicate left unused',
          );
          expect(nudgeRepo.createdNudges, hasLength(2),
              reason: 'seeded overwork record + backfilled late-night one');

          await box.clear();
          await box.close();
        });

        test('all four triggers with four nudges already today write exactly one',
            () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.put('dailyCapMinutes', 60);

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodayDurationMs(3600000 * 2);
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);
          sessionRepo.setConsecutiveDays(7);
          final mastery = _FakeMasteryGraphService();
          mastery.setAtRiskQuestions(List.generate(
            3,
            (i) => QuestionMasteryState(
              studentId: 'test-student',
              questionId: 'q-$i',
              lastAttempt: now,
            ),
          ));

          final nudgeRepo = _FakeNudgeRepo();
          // One budget slot left, all four creators (overwork, late-night,
          // revision, streak) have a candidate: exactly one may be written.
          nudgeRepo.setTodayCount(
              EngagementNudgeRepository.maxPerStudentPerDay - 1);
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
            masteryService: mastery,
          );

          final result = await service.checkWellbeingAndGenerateNudges();

          expect(nudgeRepo.createdNudges, hasLength(1));
          expect(result.data, hasLength(1));

          await box.clear();
          await box.close();
        });

        test('a full day budget persists nothing even with candidates',
            () async {
          Hive.init(Directory.systemTemp.path);
          final box = await Hive.openBox(HiveBoxNames.settings);
          await box.delete('dailyCapMinutes');

          final now = DateTime.now();
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([
            completedLateSession(
              'late-1',
              DateTime(now.year, now.month, now.day, 23, 0),
            ),
          ]);
          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setTodayCount(EngagementNudgeRepository.maxPerStudentPerDay);
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          // A first run spends nothing (budget already full); a second
          // run must not exceed the cap either.
          await service.checkWellbeingAndGenerateNudges();
          final second = await service.checkWellbeingAndGenerateNudges();

          expect(second.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);

          await box.clear();
          await box.close();
        });
      });

      group('create failure handling', () {
        test('excludes late-night nudge message when create fails', () async {
          final now = DateTime.now();
          final lateNightSession = completedLateSession(
            'late-1',
            DateTime(now.year, now.month, now.day, 23, 0),
          );
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([lateNightSession]);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setFailOnCreate();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.isSuccess, isTrue);
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);
        });

        test('excludes revision nudge message when create fails', () async {
          final now = DateTime.now();
          final atRiskQuestions = List.generate(3, (i) => QuestionMasteryState(
            studentId: 'test-student',
            questionId: 'q-$i',
            lastAttempt: now,
          ));
          final mastery = _FakeMasteryGraphService();
          mastery.setAtRiskQuestions(atRiskQuestions);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setFailOnCreate();
          final service = _createService(
            nudgeRepo: nudgeRepo,
            masteryService: mastery,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.isSuccess, isTrue);
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);
        });

        test('excludes streak nudge message when create fails', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setConsecutiveDays(7);

          final nudgeRepo = _FakeNudgeRepo();
          nudgeRepo.setFailOnCreate();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.isSuccess, isTrue);
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);
        });

        test('still includes nudge message when create succeeds', () async {
          final now = DateTime.now();
          final lateNightSession = completedLateSession(
            'late-1',
            DateTime(now.year, now.month, now.day, 23, 0),
          );
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setTodaySessions([lateNightSession]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.isSuccess, isTrue);
          expect(result.data, isNotEmpty);
          expect(nudgeRepo.createdNudges, isNotEmpty);
        });
      });
    });
  });
}
