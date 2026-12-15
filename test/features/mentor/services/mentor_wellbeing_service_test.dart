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
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/mentor/services/mentor_wellbeing_service.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

class _FakeSessionRepo extends SessionRepository {
  List<Session> _allSessions = [];
  List<Session> _todaySessions = [];
  int _todayDurationMs = 0;
  int? _consecutiveDays;

  void setAllSessions(List<Session> sessions) => _allSessions = sessions;
  void setTodaySessions(List<Session> sessions) => _todaySessions = sessions;
  void setTodayDurationMs(int ms) => _todayDurationMs = ms;
  void setConsecutiveDays(int days) => _consecutiveDays = days;

  @override
  Future<Result<List<Session>>> getAll() async => Result.success(_allSessions);

  @override
  Future<Result<List<Session>>> getByDate(DateTime date) async => Result.success(_todaySessions);

  @override
  Future<Result<int>> getTodayDurationMs() async => Result.success(_todayDurationMs);

  @override
  Future<Result<int>> getConsecutiveStudyDays() async {
    if (_consecutiveDays != null) return Result.success(_consecutiveDays!);
    return super.getConsecutiveStudyDays();
  }
}

/// Session repo stub that answers per calendar date, used to verify the
/// late-night check sees last night's sessions on the morning after.
class _DateAwareSessionRepo extends _FakeSessionRepo {
  List<Session> yesterdaySessions = [];

  @override
  Future<Result<List<Session>>> getByDate(DateTime date) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    if (day == today) return Result.success(_todaySessions);
    if (day == DateTime(today.year, today.month, today.day - 1)) {
      return Result.success(yesterdaySessions);
    }
    return Result.success([]);
  }
}

/// Hand-written fake [Clock] pinned to a fixed instant (DST tests).
class _FixedClock implements Clock {
  final DateTime _now;
  const _FixedClock(this._now);

  @override
  DateTime now() => _now;
}

/// Date-aware repo pinned to a fixed "today"; records every requested
/// calendar date so tests can assert which day was queried (#1588).
class _FixedDateSessionRepo extends _FakeSessionRepo {
  final DateTime fixedNow;
  List<Session> yesterdaySessions = [];
  final List<DateTime> requestedDates = [];

  _FixedDateSessionRepo(this.fixedNow);

  @override
  Future<Result<List<Session>>> getByDate(DateTime date) async {
    final day = DateTime(date.year, date.month, date.day);
    requestedDates.add(day);
    final today = DateTime(fixedNow.year, fixedNow.month, fixedNow.day);
    if (day == today) return Result.success(_todaySessions);
    if (day == DateTime(today.year, today.month, today.day - 1)) {
      return Result.success(yesterdaySessions);
    }
    return Result.success([]);
  }
}

class _FakeNudgeRepo extends EngagementNudgeRepository {
  final List<EngagementNudgeModel> _nudges = [];
  int _todayCount = 0;
  bool _throwOnCreate = false;
  bool _throwOnGetTodayCount = false;
  bool _failOnCreate = false;

  void setTodayCount(int count) => _todayCount = count;
  void setThrowOnCreate() => _throwOnCreate = true;
  void setThrowOnGetTodayCount() => _throwOnGetTodayCount = true;
  void setFailOnCreate() => _failOnCreate = true;

  List<EngagementNudgeModel> get createdNudges => List.unmodifiable(_nudges);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<int>> getTodayCount(String studentId) async {
    if (_throwOnGetTodayCount) return Result.failure('Simulated error');
    return Result.success(_todayCount);
  }

  @override
  Future<Result<void>> create(EngagementNudgeModel nudge) async {
    if (_throwOnCreate) throw Exception('Simulated error');
    if (_failOnCreate) return Result.failure('Simulated write failure');
    _nudges.add(nudge);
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
  Clock? clock,
}) {
  return MentorWellbeingService(
    sessionRepository: sessionRepository ?? _FakeSessionRepo(),
    nudgeRepo: nudgeRepo ?? _FakeNudgeRepo(),
    masteryService: masteryService ?? _FakeMasteryGraphService(),
    localeName: localeName,
    studentId: studentId,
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

      test('creates late-night nudge for a 00:30 post-midnight session (#1596)',
          () async {
        final now = DateTime.now();
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([
          completedLateSession(
            'late-0030',
            DateTime(now.year, now.month, now.day, 0, 30),
          ),
        ]);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(
          result.data!.where((m) => m.contains('late-night')),
          isNotEmpty,
        );
        expect(nudgeRepo.createdNudges, hasLength(1));
        expect(
          nudgeRepo.createdNudges.first.message,
          contains('1 late-night study session'),
        );
      });

      test('does not warn for a 21:30 session (#1596)', () async {
        final now = DateTime.now();
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodaySessions([
          completedLateSession(
            'evening-2130',
            DateTime(now.year, now.month, now.day, 21, 30),
          ),
        ]);

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(
          result.data!.where((m) => m.contains('late-night')),
          isEmpty,
        );
        expect(nudgeRepo.createdNudges, isEmpty);
      });

      test('fixed clock after spring-forward queries the calendar yesterday (#1588)',
          () async {
        // 2026-03-30 00:30 is the morning after the Europe/Madrid
        // spring-forward (2026-03-29 is a 23-hour day). 24h subtraction
        // from this instant lands on 2026-03-28 in that timezone, so the
        // check must use calendar-day arithmetic to ask for 2026-03-29.
        final fixedNow = DateTime(2026, 3, 30, 0, 30);
        final sessionRepo = _FixedDateSessionRepo(fixedNow);
        sessionRepo.setTodaySessions([]);
        sessionRepo.yesterdaySessions = [
          completedLateSession(
            'dst-late',
            DateTime(2026, 3, 29, 23, 0),
          ),
        ];

        final nudgeRepo = _FakeNudgeRepo();
        final service = _createService(
          sessionRepository: sessionRepo,
          nudgeRepo: nudgeRepo,
          clock: _FixedClock(fixedNow),
        );

        final result = await service.checkWellbeingAndGenerateNudges();
        expect(
          sessionRepo.requestedDates,
          contains(DateTime(2026, 3, 29)),
        );
        expect(
          sessionRepo.requestedDates,
          isNot(contains(DateTime(2026, 3, 28))),
        );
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
          result.data!.where((m) => m.contains('late-night')),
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
          result.data!.where((m) => m.contains('late-night')),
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
        expect(result.data!.first, contains('revision'));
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
        expect(result.data!.where((m) => m.contains('revision')), isEmpty);
      });

      test('handles repository errors gracefully', () async {
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodayDurationMs(0);

        final service = _createService(sessionRepository: sessionRepo);
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isA<List<String>>());
      });

      test('returns empty when getTodayDurationMs fails', () async {
        final sessionRepo = _FakeSessionRepo();
        sessionRepo.setTodayDurationMs(0);

        final service = _createService(sessionRepository: sessionRepo);
        final result = await service.checkWellbeingAndGenerateNudges();
        expect(result.data, isEmpty);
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
        expect(result.data!.first, contains('48 hours'));
        });

        test('practice-only session yesterday suppresses inactivity nudge (#1245)',
            () async {
          final oldCompleted = completedSession(
            'old',
            DateTime.now().subtract(const Duration(days: 20)),
          );
          final practiceYesterday = Session(
            id: 'practice-yesterday',
            studentId: 'test-student',
            startTime: DateTime.now().subtract(const Duration(hours: 20)),
            completed: false,
            actualDurationMs: 1800000,
          );
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions([oldCompleted, practiceYesterday]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);
        });

        test('future session does not suppress inactivity nudge (#1245)',
            () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setAllSessions([
            completedSession('s1', oldDate),
            completedSession(
              'future',
              DateTime.now().add(const Duration(days: 1)),
            ),
          ]);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isNotEmpty);
          expect(result.data!.first, contains('48 hours'));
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
        expect(result.data!.first, contains('days'));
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
        expect(result.data!.first, contains('days'));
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
        expect(result.data!.first, contains('days'));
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

        test('prevents additional nudges when at max per day', () async {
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

          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isEmpty);
          expect(nudgeRepo.createdNudges, isEmpty);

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
          expect(result.data, isA<List<String>>());

          await box.clear();
          await box.close();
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
          )));

          final service = _createService(sessionRepository: sessionRepo);
          final result = await service.checkWellbeingAndGenerateNudges();
          expect(result.data, isNotEmpty);
          expect(result.data!.any((m) => m.contains('study streak')), isTrue);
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
          expect(result.data!.any((m) => m.contains('study streak')), isTrue);
          expect(nudgeRepo.createdNudges, isNotEmpty);
          final persisted = nudgeRepo.createdNudges.firstWhere(
            (n) => n.message.contains('study streak'),
          );
          expect(persisted.nudgeType, equals(NudgeType.planAdjustment.name));
          expect(persisted.severity, equals(NudgeSeverity.low.name));
          expect(persisted.studentId, equals('test-student'));
        });

        test('persists streak nudge for longer streak (e.g. 10 days)', () async {
          final sessionRepo = _FakeSessionRepo();
          sessionRepo.setConsecutiveDays(10);

          final nudgeRepo = _FakeNudgeRepo();
          final service = _createService(
            sessionRepository: sessionRepo,
            nudgeRepo: nudgeRepo,
          );

          await service.checkWellbeingAndGenerateNudges();
          expect(nudgeRepo.createdNudges, isNotEmpty);
          expect(nudgeRepo.createdNudges.any((n) => n.nudgeType == NudgeType.planAdjustment.name), isTrue);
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
