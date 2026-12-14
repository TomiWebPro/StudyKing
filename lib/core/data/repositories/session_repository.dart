import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';

class SessionRepository extends Repository<Session> {
  static final Logger _logger = const Logger('SessionRepository');
  final Clock _clock;

  SessionRepository({Clock? clock}) : _clock = clock ?? SystemClock(), super(boxName: HiveBoxNames.sessionsTyped);

  Future<Result<void>> init() async {
    return Result.capture(() async {
      await openBox(HiveBoxNames.sessionsTyped);
    }, context: 'SessionRepository.init');
  }

  @override
  Future<Result<void>> save(String key, Session item) async {
    return super.put(key, item);
  }

  @override
  Future<Result<List<Session>>> getAll() async {
    return Result.capture(() async {
      final sessions = box.values.toList();
      sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
      return sessions;
    }, context: 'getAll');
  }

  Future<Result<List<Session>>> getByDate(DateTime date) async {
    return Result.capture(() async {
      final start = date.dateOnly;
      // Calendar-day bound: DST-transition days are 23h/25h long, so a fixed
      // 24h span (`start.add(Timeouts.day)`) is not the next local midnight.
      final end = DateTime(start.year, start.month, start.day + 1);
      final all = box.values.toList();
      final filtered = all.where((s) =>
          !s.startTime.isBefore(start) &&
          s.startTime.isBefore(end)).toList();
      return filtered;
    }, context: 'getByDate');
  }

  Future<Result<List<Session>>> getByType(SessionType type) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.type == type).toList();
    }, context: 'getByType');
  }

  Future<Result<List<Session>>> getByStudent(String studentId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.studentId == studentId).toList();
    }, context: 'getByStudent');
  }

  Future<Result<List<Session>>> getBySubject(String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.subjectId == subjectId).toList();
    }, context: 'getBySubject');
  }

  Future<Result<List<Session>>> getByStudentAndSubject(
      String studentId, String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all
          .where((s) => s.studentId == studentId && s.subjectId == subjectId)
          .toList();
    }, context: 'getByStudentAndSubject');
  }

  Future<Result<List<Session>>> getRecentSessionsForSubject(String subjectId,
      {int limit = 10}) async {
    return Result.capture(() async {
      final all = box.values.toList();
      final filtered = all.where((s) => s.subjectId == subjectId).toList();
      filtered.sort((a, b) =>
          b.startTime.millisecondsSinceEpoch
              .compareTo(a.startTime.millisecondsSinceEpoch));
      return filtered.take(limit).toList();
    }, context: 'getRecentSessionsForSubject');
  }

  Future<Result<int>> getTotalStudyTimeForSubject(String subjectId) async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all
          .where((s) => s.subjectId == subjectId)
          .fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    }, context: 'getTotalStudyTimeForSubject');
  }

  Future<Result<List<Session>>> getActive() async {
    return Result.capture(() async {
      final all = box.values.toList();
      return all.where((s) => s.isActive).toList();
    }, context: 'getActive');
  }

  Future<Result<int>> getTodayDurationMs() async {
    final todayResult = await getByDate(_clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(todayResult.data!.fold<int>(0, (sum, s) => sum + s.actualDurationMs));
  }

  /// Returns per-subject study time (in milliseconds) for today, keyed by
  /// `subjectId`. Sessions without a `subjectId` are omitted from the map.
  /// This powers the per-subject study-time breakdown injected into the mentor
  /// context (Vision Next-Term §3.1, `scenario_multisubject_juggling.md`).
  Future<Result<Map<String, int>>> getTodayDurationBySubject() async {
    final todayResult = await getByDate(_clock.now());
    return todayResult.map((sessions) {
      final bySubject = <String, int>{};
      for (final s in sessions) {
        final subjectId = s.subjectId;
        if (subjectId != null && subjectId.isNotEmpty) {
          bySubject[subjectId] = (bySubject[subjectId] ?? 0) + s.actualDurationMs;
        }
      }
      return bySubject;
    });
  }

  Future<Result<bool>> hasSchedulingConflict({
    required DateTime startTime,
    required int durationMinutes,
    String? excludeSessionId,
  }) async {
    try {
      final proposedEnd = startTime.add(Duration(minutes: durationMinutes));
      final all = box.values.toList();
      for (final s in all) {
        if (s.isCancelled) continue;
        if (excludeSessionId != null && s.id == excludeSessionId) continue;
        final sEnd = s.endTime ??
            (s.plannedDurationMinutes != null
                ? s.startTime.add(Duration(minutes: s.plannedDurationMinutes!))
                : null);
        if (sEnd == null) continue;
        if (s.startTime.isBefore(proposedEnd) && sEnd.isAfter(startTime)) {
          return Result.success(true);
        }
      }
      return Result.success(false);
    } catch (e) {
      _logger.w('Error checking time conflict', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Session>>> getScheduledLessons() async {
    try {
      final all = box.values.toList();
      return Result.success(all.where((s) => s.status == SessionStatus.planned).toList());
    } catch (e) {
      _logger.w('Error getting scheduled lessons', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getTodaySessionCount() async {
    final todayResult = await getByDate(_clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(todayResult.data!.length);
  }

  Future<Result<int>> getTodayCompletedSessionCount() async {
    final todayResult = await getByDate(_clock.now());
    if (todayResult.isFailure) return Result.failure(todayResult.error);
    return Result.success(
      todayResult.data!.where((s) => s.isCompletedForStats).length,
    );
  }

  Future<Result<int>> getWeeklyDurationMs() async {
    return Result.capture(() async {
      final now = _clock.now();
      final weekAgo = now.subtract(Timeouts.week);
      final all = box.values.toList();
      return all
          .where((s) => s.startTime.isAfter(weekAgo))
          .fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    }, context: 'getWeeklyDurationMs');
  }

  Future<Result<Map<String, dynamic>>> getTodayStats() async {
    final now = _clock.now();
    final sessionsResult = await getByDate(now);
    if (sessionsResult.isFailure) return Result.failure(sessionsResult.error);
    final sessions = sessionsResult.data!;
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final completed = sessions.where((s) => s.isCompletedForStats).length;
    final plannedMinutes = sessions.fold<int>(0, (sum, s) =>
        sum + (s.plannedDurationMinutes ?? 0));

    return Result.success({
      'totalMs': totalMs,
      'totalSeconds': totalMs ~/ msPerSecond,
      'completedSessions': completed,
      'totalSessions': sessions.where((s) => !s.isCancelled).length,
      'plannedMinutes': plannedMinutes,
    });
  }

  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async {
    final sessionsResult = await getBySubject(subjectId);
    if (sessionsResult.isFailure) return Result.failure(sessionsResult.error);
    final sessions =
        sessionsResult.data!.where((s) => !s.isCancelled).toList();
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    final totalQuestions = sessions.fold<int>(0, (sum, s) => sum + s.questionsAnswered);
    final totalCorrect = sessions.fold<int>(0, (sum, s) => sum + s.correctAnswers);
    return Result.success({
      'totalSessions': sessions.length,
      'totalDurationMs': totalMs,
      'totalQuestions': totalQuestions,
      'totalCorrect': totalCorrect,
      'avgScore': totalQuestions > 0 ? (totalCorrect / totalQuestions * 100) : 0.0,
    });
  }

  Future<Result<List<Session>>> getStaleOrphaned() async {
    return Result.capture(() async {
      final now = DateTime.now();
      final all = box.values.toList();
      return all
          .where((s) =>
              s.endTime == null &&
              !s.completed &&
              !s.isCancelled &&
              s.startTime.isBefore(now.subtract(Timeouts.recentSessionWindow)))
          .toList();
    }, context: 'getStaleOrphaned');
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }

  Future<Result<int>> getConsecutiveStudyDays() async {
    return Result.capture(() async {
      final allResult = await getAll();
      if (allResult.isFailure) return 0;
      final all = allResult.data!;
      if (all.isEmpty) return 0;
      final studyDays = all.where((s) =>
        !s.isCancelled && (s.isCompletedForStats || s.actualDurationMs > 0)
      ).map((s) =>
        s.startTime.dateOnly
      ).toSet().toList()..sort((a, b) => b.compareTo(a));
      int consecutive = 0;
      final now = _clock.now();
      final today = now.dateOnly;
      for (var i = 0; i < studyDays.length; i++) {
        // Calendar-day step: `Duration(days: i)` is an absolute 24h×i
        // span, which lands on 23:00/01:00 across a DST transition and
        // can never equal the calendar midnights stored in studyDays.
        final expected = DateTime(today.year, today.month, today.day - i);
        if (studyDays[i] == expected) {
          consecutive++;
        } else {
          break;
        }
      }
      return consecutive;
    }, context: 'getConsecutiveStudyDays');
  }
}
