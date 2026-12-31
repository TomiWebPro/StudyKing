import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/localization_helpers.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/study_time.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import '../../l10n/generated/app_localizations.dart';
import '../errors/result.dart';
import 'mastery_graph_service.dart';
import 'student_id_service.dart';
import '../utils/logger.dart';
import 'badge_service.dart';
import '../data/repositories/question_lookup.dart';

class StudyProgressTracker {
  static final Logger _logger = const Logger('StudyProgressTracker');

  // The combined study-time projection is window-based; the lifetime figure
  // uses the full representable range so it is simply the de-duplicated
  // history total.
  static final DateTime _lifetimeStart = DateTime.utc(1970);
  static final DateTime _lifetimeEnd = DateTime.utc(2100);

  final AttemptRepository _attemptRepo;
  final MasteryGraphService _masteryService;
  final SessionRepository? _sessionRepo;
  final QuestionLookup? _questionRepo;
  final BadgeService? _badgeService;
  final Clock _clock;
  AppLocalizations _l10n;

  StudyProgressTracker({
    required AttemptRepository attemptRepo,
    MasteryGraphService? masteryService,
    SessionRepository? sessionRepo,
    QuestionLookup? questionRepo,
    BadgeService? badgeService,
    Clock? clock,
    required AppLocalizations l10n,
  })  : _attemptRepo = attemptRepo,
        _masteryService = masteryService ?? MasteryGraphService(),
        _sessionRepo = sessionRepo,
        _questionRepo = questionRepo,
        _badgeService = badgeService,
        _clock = clock ?? SystemClock(),
        _l10n = l10n;

  void updateLocalization(AppLocalizations l10n) {
    _l10n = l10n;
  }

  /// Overall statistics for [studentId].
  ///
  /// The week-scoped twins (`weeklyAccuracy`, `weeklyStudyTimeHours`,
  /// `weeklyActivity`) cover the Monday-Sunday calendar week containing the
  /// current time. Callers that report on a *completed* week (the weekly
  /// digest, #4087) pass that week's Monday midnight as [weekStart] instead
  /// of taking the current, still-running week.
  Future<Result<Map<String, dynamic>>> getOverallStats(
    String studentId, {
    DateTime? weekStart,
  }) async {
    try {
      final attemptsResult = await _attemptRepo.getByStudent(studentId);
      if (attemptsResult.isFailure) {
        _logger.w('Failed to get overall stats', attemptsResult.error);
        return Result.failure(attemptsResult.error);
      }
      final attempts = attemptsResult.data ?? [];

      final totalAttempts = attempts.length;
      final correctAttempts = attempts.where((a) => a.isCorrect).length;
      final accuracy = totalAttempts > 0 ? correctAttempts / totalAttempts : 0.0;

      final totalTimeMs = attempts.fold<int>(0, (sum, a) => sum + a.timeSpentMs);
      final avgTimePerQuestion = totalAttempts > 0
          ? totalTimeMs / totalAttempts
          : 0.0;

      // One calendar-week window (Monday midnight to the next Monday
      // midnight, from the canonical time_utils helpers) for every
      // week-scoped figure: the rolling 7×24h window drifted across DST and
      // disagreed with the adherence week, and mixing a rolling activity
      // count with lifetime accuracy/hours under a "weekly" label was
      // misleading in the digest (#1148).
      final now = _clock.now();
      final weekWindowStart = weekStart ?? startOfWeek(now);
      final weekWindowEnd = addCalendarDays(weekWindowStart, 7);
      bool inWeek(DateTime moment) =>
          !moment.isBefore(weekWindowStart) && moment.isBefore(weekWindowEnd);
      final weeklyAttemptModels =
          attempts.where((a) => inWeek(a.timestamp)).toList();
      final weeklyAttempts = weeklyAttemptModels.length;
      final weeklyCorrect =
          weeklyAttemptModels.where((a) => a.isCorrect).length;
      final weeklyAccuracy = weeklyAttempts > 0
          ? (weeklyCorrect / weeklyAttempts * 100).round()
          : 0;

      final today = now.dateOnly;
      final dailyAttempts = attempts.where((a) {
        final date = a.timestamp.dateOnly;
        return date == today;
      }).length;

      // Days with at least one attempt among today and the six before it.
      final lastSevenDays = {
        for (var i = 0; i < 7; i++)
          DateTime(today.year, today.month, today.day - i),
      };
      final activeDaysLast7 = attempts
          .map((a) => a.timestamp.dateOnly)
          .where(lastSevenDays.contains)
          .toSet()
          .length;

      var sessionCount = 0;
      var tutorSessionCount = 0;
      var focusSessionCount = 0;
      var sessions = <Session>[];

      if (_sessionRepo != null) {
        final sessionsResult = await _sessionRepo.getByStudent(studentId);
        if (sessionsResult.isSuccess) {
          sessions = sessionsResult.data!;
          sessionCount = sessions.length;
          for (final s in sessions) {
            if (s.type == SessionType.tutoring) {
              tutorSessionCount++;
            } else if (s.type == SessionType.focus) {
              focusSessionCount++;
            }
          }
        } else {
          _logger.w('getByStudent sessions failed', sessionsResult.error);
          return Result.failure(
            sessionsResult.error,
            errorKind: sessionsResult.errorKind,
          );
        }
      }

      // One projection for session and attempt time: session credit comes
      // from the canonical window rule and attempt time is only added
      // outside the sessions that already measured it (#530). The previous
      // arithmetic added raw session duration on top of every attempt, so
      // practice/exam/tutor/lesson sessions were counted twice.
      final totalStudyTimeMs = combinedStudyMs(
        sessions: sessions,
        attempts: attempts,
        windowStart: _lifetimeStart,
        windowEnd: _lifetimeEnd,
        now: now,
      );
      final weeklyStudyTimeMs = combinedStudyMs(
        sessions: sessions,
        attempts: attempts,
        windowStart: weekWindowStart,
        windowEnd: weekWindowEnd,
        now: now,
      );

      return Result.success({
        'totalAttempts': totalAttempts,
        'correctAttempts': correctAttempts,
        'accuracy': (accuracy * 100).round(),
        // Unrounded twin of `accuracy` for threshold checks: rounding first
        // let a true 89.5% satisfy the gold badge's `>= 90` (#1264).
        'accuracyExact': accuracy * 100,
        'avgTimePerQuestion': (avgTimePerQuestion / msPerSecond).round(),
        'totalStudyTimeHours': totalStudyTimeMs / 3600000,
        // Week-scoped twins of `accuracy`/`totalStudyTimeHours`: the digest
        // labels all its numbers as weekly, so it must read these instead of
        // the lifetime values (#1148).
        'weeklyAccuracy': weeklyAccuracy,
        'weeklyStudyTimeHours': weeklyStudyTimeMs / 3600000,
        'weeklyActivity': weeklyAttempts,
        'dailyActivity': dailyAttempts,
        'activeDaysLast7': activeDaysLast7,
        'topicsStudied': await _countDistinctTopicsStudied(attempts),
        'sessionCount': sessionCount,
        'tutorSessionCount': tutorSessionCount,
        'focusSessionCount': focusSessionCount,
      });
    } catch (e) {
      _logger.w('Failed to get overall stats: $e');
      return Result.failure('StudyProgressTracker.getOverallStats: $e');
    }
  }

  /// Counts the distinct topics the student has actually attempted.
  ///
  /// Production question IDs (`q_<timestamp>_<counter>`) carry no topic
  /// information, so the topic is resolved by joining attempts to their
  /// questions through [QuestionLookup]. When no repository is wired
  /// (tests, legacy call sites) or no question resolves (box not open,
  /// question deleted), falls back to the question-ID prefix heuristic.
  Future<int> _countDistinctTopicsStudied(List<StudentAttempt> attempts) async {
    if (_questionRepo == null) {
      return attempts.map((a) => a.questionId.split('_').first).toSet().length;
    }
    final topics = <String>{};
    var resolvedAny = false;
    for (final questionId in attempts.map((a) => a.questionId).toSet()) {
      final result = await _questionRepo.get(questionId);
      final question = result.data;
      if (question != null && question.topicId.isNotEmpty) {
        topics.add(question.topicId);
        resolvedAny = true;
      }
    }
    if (!resolvedAny) {
      return attempts.map((a) => a.questionId.split('_').first).toSet().length;
    }
    return topics.length;
  }

  /// Selects the attempts whose questions belong to [topicId].
  ///
  /// Production question IDs (`q_<timestamp>_<counter>`) carry no topic
  /// information, so the topic is resolved by joining attempts to their
  /// questions through [QuestionLookup] — the same join used by
  /// [_countDistinctTopicsStudied]. When no repository is wired (tests,
  /// legacy call sites) or no question resolves (box not open, question
  /// deleted), falls back to the question-ID substring heuristic.
  Future<List<StudentAttempt>> _selectTopicAttempts(
    List<StudentAttempt> attempts,
    String topicId,
  ) async {
    if (_questionRepo == null) {
      return attempts.where((a) => a.questionId.contains(topicId)).toList();
    }
    final matched = <StudentAttempt>[];
    var resolvedAny = false;
    for (final attempt in attempts) {
      final result = await _questionRepo.get(attempt.questionId);
      final question = result.data;
      if (question != null) {
        resolvedAny = true;
        if (question.topicId == topicId) {
          matched.add(attempt);
        }
      }
    }
    if (!resolvedAny) {
      return attempts.where((a) => a.questionId.contains(topicId)).toList();
    }
    return matched;
  }

  Future<Result<Map<String, dynamic>>> getTopicProgress(String studentId, String topicId) async {
    try {
      final attemptsResult = await _attemptRepo.getByStudent(studentId);
      if (attemptsResult.isFailure) {
        _logger.w('getTopicProgress failed', attemptsResult.error);
        return Result.failure(attemptsResult.error);
      }
      final attempts = attemptsResult.data ?? [];
      final topicAttempts = await _selectTopicAttempts(attempts, topicId);

      if (topicAttempts.isEmpty) {
        return Result.success({
          'topicId': topicId,
          'attempts': 0,
          'accuracy': 0.0,
          'timeSpentMinutes': 0,
          'lastAttempted': null,
        });
      }

      final correct = topicAttempts.where((a) => a.isCorrect).length;
      final totalTimeMs = topicAttempts.fold<int>(0, (sum, a) => sum + a.timeSpentMs);

      // Hive stores attempts under keys '<questionId>_<timestamp>', so the
      // repository returns them grouped by question ID, not by time. Pick the
      // chronologically latest attempt explicitly rather than `.last`.
      final latestAttempt = topicAttempts.reduce(
        (a, b) => a.timestamp.isAfter(b.timestamp) ? a : b,
      );

      return Result.success({
        'topicId': topicId,
        'attempts': topicAttempts.length,
        'accuracy': (correct / topicAttempts.length * 100).round(),
        'timeSpentMinutes': (totalTimeMs / msPerMinute).round(),
        'lastAttempted': latestAttempt.timestamp.toIso8601String(),
        'conceptsMastered': correct >= topicAttempts.length.ceil() / 2
            ? true
            : false,
      });
    } catch (e) {
      _logger.w('getTopicProgress failed: $e');
      return Result.failure('StudyProgressTracker.getTopicProgress: $e');
    }
  }

  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(int weeks,
      {String? studentId, DateTime? now}) async {
    try {
      studentId ??= StudentIdService.shared.getStudentId().data ?? '';
      final allAttemptsResult = await _attemptRepo.getByStudent(studentId);
      if (allAttemptsResult.isFailure) {
        _logger.w('getWeeklyTrend failed', allAttemptsResult.error);
        return Result.failure(allAttemptsResult.error);
      }
      final allAttempts = allAttemptsResult.data ?? [];

      // [now] is injectable so tests can pin the trend to fixed
      // dates (including DST-zone dates); production callers omit
      // it and get the injected Clock (SystemClock in production).
      final effectiveNow = now ?? _clock.now();
      // Every bucket is one calendar week anchored on the canonical
      // Monday start (startOfWeek), not a rolling 7×24h span: a rolling
      // window straddled two calendar weeks (so a week's attempts could
      // be split across buckets) and its `weekStart` was "now minus 6
      // days", which only happened to be a Monday when now was a Sunday.
      final currentWeekStart = startOfWeek(effectiveNow);

      bool hasPriorData = false;
      for (final a in allAttempts) {
        if (a.timestamp.isBefore(currentWeekStart)) {
          hasPriorData = true;
          break;
        }
      }

      final trend = <Map<String, dynamic>>[];
      // Raw per-week accuracy (0..1), parallel to [trend], kept
      // unrounded so the improvement delta is not computed from the
      // rounded integer percent stored in each entry.
      final weekAccuracies = <double>[];

      for (var i = 0; i < weeks; i++) {
        // One Monday-to-Monday calendar week per entry, walking back
        // from the week containing [effectiveNow].
        final weekStart = addCalendarDays(currentWeekStart, -7 * i);
        final windowEnd = addCalendarDays(weekStart, 7);

        // Half-open [weekStart, windowEnd) windows keep consecutive
        // weeks disjoint: an attempt on a boundary day lands in exactly
        // one bucket, and future-dated attempts (clock skew) are never
        // counted in the current week.
        final weekAttempts = allAttempts.where((a) {
          return !a.timestamp.isBefore(weekStart) &&
                 a.timestamp.isBefore(windowEnd) &&
                 !a.timestamp.isAfter(effectiveNow);
        }).toList();

        final correct = weekAttempts.where((a) => a.isCorrect).length;
        final accuracy = weekAttempts.isEmpty ? 0.0 : correct / weekAttempts.length;
        weekAccuracies.add(accuracy);

        final isGap = weekAttempts.isEmpty && hasPriorData;

        // ISO week-year, not the calendar year of weekStart:
        // ISO week 1 can start in December of the previous
        // calendar year (e.g. Monday 2025-12-29 is ISO
        // 2026-W01), so pairing weekStart.year with the ISO
        // week number mislabels the week at every year boundary.
        // The single canonical computation lives in time_utils.
        final isoWeek = isoWeekYearAndNumber(weekStart);

        trend.add({
          'week': isoWeek.year,
          'weekStart': weekStart,
          'month': weekStart.month,
          'weekNumber': isoWeek.week,
          'attempts': weekAttempts.length,
          'accuracy': (accuracy * 100).round(),
          'improvement': 0.0,
          'isGap': isGap,
        });
      }

      // Improvement is the accuracy change over the previous (older)
      // period. The loop above emits entries newest-first, so week i's
      // previous week is entry i + 1; the oldest week has no earlier
      // period to compare against and stays 0.0. Computing this in a
      // post-loop pass (rather than inline against `trend.first`,
      // which is always the current week) gives every week — including
      // the current one — a real week-over-week delta.
      for (var i = 0; i < trend.length; i++) {
        final improvement = i + 1 < weekAccuracies.length
            ? ((weekAccuracies[i] - weekAccuracies[i + 1]) * 100)
                .roundToDouble()
            : 0.0;
        trend[i]['improvement'] = improvement;
      }

      // The loop above already emits entries in strict
      // most-recent-first order (i = 0 is the current week).
      // Do NOT re-sort here: the only sane sort key would be
      // recency, which the entries do not carry, and sorting
      // by the calendar year alone makes every same-year week
      // compare equal — Dart's List.sort is not stable, so
      // same-year weeks get arbitrarily reordered (deterministically
      // for partitions of 34+ weeks), which would put the wrong
      // week's data under WeeklyChart's index-based labels
      // ("this week", "1 week ago", ...) and in CSV exports.
      return Result.success(trend);
    } catch (e) {
      _logger.w('getWeeklyTrend failed: $e');
      return Result.failure('StudyProgressTracker.getWeeklyTrend: $e');
    }
  }

  Future<Result<List<Map<String, dynamic>>>> getDailyTrend(int days,
      {String? studentId, DateTime? now}) async {
    try {
      studentId ??= StudentIdService.shared.getStudentId().data ?? '';
      final allAttemptsResult = await _attemptRepo.getByStudent(studentId);
      if (allAttemptsResult.isFailure) {
        _logger.w('getDailyTrend failed', allAttemptsResult.error);
        return Result.failure(allAttemptsResult.error);
      }
      final allAttempts = allAttemptsResult.data ?? [];

      List<Session> allSessions = [];
      if (_sessionRepo != null) {
        final sessionsResult = await _sessionRepo.getByStudent(studentId);
        if (sessionsResult.isFailure) {
          _logger.w('getDailyTrend failed', sessionsResult.error);
          return Result.failure(sessionsResult.error);
        }
        if (sessionsResult.isSuccess) {
          allSessions = sessionsResult.data ?? [];
        }
      }

      // [now] is injectable so tests can pin the trend to fixed
      // dates (including DST-zone dates); production callers omit
      // it and get the injected Clock (SystemClock in production).
      final effectiveNow = now ?? _clock.now();
      final today = effectiveNow.dateOnly;
      // Calendar-day step: `Duration(days: i)` is an absolute
      // 24h×i span, which lands on 23:00/01:00 across a DST
      // transition and can never equal the calendar midnights
      // that `dateOnly` produces for attempts and sessions —
      // every day in the transition band would be dropped.
      final cutoff =
          DateTime(today.year, today.month, today.day - (days - 1));

      final dayMap = <DateTime, Map<String, dynamic>>{};
      for (var i = 0; i < days; i++) {
        final day = DateTime(cutoff.year, cutoff.month, cutoff.day + i);
        dayMap[day] = {
          'date': day.toIso8601String(),
          'attempts': 0,
          'correct': 0,
          'focusSeconds': 0,
          'sessions': 0,
        };
      }

      for (final a in allAttempts) {
        final day = a.timestamp.dateOnly;
        if (dayMap.containsKey(day)) {
          final entry = dayMap[day]!;
          entry['attempts'] = (entry['attempts'] as int) + 1;
          if (a.isCorrect) {
            entry['correct'] = (entry['correct'] as int) + 1;
          }
        }
      }

      for (final s in allSessions) {
        final day = s.startTime.dateOnly;
        if (dayMap.containsKey(day)) {
          final entry = dayMap[day]!;
          entry['sessions'] = (entry['sessions'] as int) + 1;
          if (s.type == SessionType.focus) {
            entry['focusSeconds'] =
                (entry['focusSeconds'] as int) + (s.actualDurationMs ~/ msPerSecond);
          }
        }
      }

      final maxAttempts = dayMap.values
          .map((e) => e['attempts'] as int)
          .fold<int>(0, (a, b) => a > b ? a : b);
      final maxFocus = dayMap.values
          .map((e) => e['focusSeconds'] as int)
          .fold<int>(0, (a, b) => a > b ? a : b);
      final maxSessions = dayMap.values
          .map((e) => e['sessions'] as int)
          .fold<int>(0, (a, b) => a > b ? a : b);

      final results = <Map<String, dynamic>>[];
      for (final entry in dayMap.values) {
        final attempts = entry['attempts'] as int;
        final correct = entry['correct'] as int;
        final focusSeconds = entry['focusSeconds'] as int;
        final sessionCount = entry['sessions'] as int;
        final accuracy = attempts > 0 ? correct / attempts : 0.0;

        final attemptScore = maxAttempts > 0 ? attempts / maxAttempts : 0.0;
        final accuracyScore = accuracy;
        final focusScore = maxFocus > 0 ? focusSeconds / maxFocus : 0.0;
        final sessionScore = maxSessions > 0 ? sessionCount / maxSessions : 0.0;

        final composite = (attemptScore * 0.4 +
                accuracyScore * 0.3 +
                focusScore * 0.2 +
                sessionScore * 0.1)
            .clamp(0.0, 1.0);

        results.add({
          'date': entry['date'],
          'attempts': attempts,
          'accuracy': (accuracy * 100).round(),
          'focusSeconds': focusSeconds,
          'sessions': sessionCount,
          'compositeScore': composite,
        });
      }

      return Result.success(results);
    } catch (e) {
      _logger.w('getDailyTrend failed: $e');
      return Result.failure('StudyProgressTracker.getDailyTrend: $e');
    }
  }

  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async {
    try {
      final statsResult = await getOverallStats(studentId);
      if (statsResult.isFailure) {
        _logger.w('getRecommendations failed', statsResult.error);
        return Result.failure(statsResult.error);
      }
      final stats = statsResult.data ?? <String, dynamic>{};

      final recommendations = <Map<String, dynamic>>[];

      final totalAttempts = stats['totalAttempts'] as int? ?? 0;
      if (totalAttempts == 0) {
        recommendations.add({
          'type': 'onboarding',
          'priority': 'high',
          'message': _l10n.mentorNoPracticeData,
          'action': _l10n.mentorStartPracticing,
        });
      } else if ((stats['accuracy'] as int) < 60) {
        recommendations.add({
          'type': 'review',
          'priority': 'high',
          'message': _l10n.recommendAccuracyBelow60,
          'action': _l10n.recommendReviewBasics,
        });
      } else if ((stats['accuracy'] as int) > 85) {
        recommendations.add({
          'type': 'advanced',
          'priority': 'medium',
          'message': _l10n.recommendAccuracyExcellent,
          'action': _l10n.recommendChallengingQuestions,
        });
      }

      final totalHours = (stats['totalStudyTimeHours'] as num).toDouble();
      if (totalHours < 1) {
        recommendations.add({
          'type': 'engagement',
          'priority': 'medium',
          'message': _l10n.recommendConsistency,
          'action': _l10n.recommendSetDailyGoal,
        });
      }

      if ((stats['weeklyActivity'] as int) == 0) {
        recommendations.add({
          'type': 'reminder',
          'priority': 'high',
          'message': _l10n.recommendNoActivity,
          'action': _l10n.recommendQuickReview,
        });
      }

      final weakTopics = await _masteryService.getWeakTopics(studentId);
      if (weakTopics.isSuccess && weakTopics.data!.isNotEmpty) {
        recommendations.add({
          'type': 'weakness',
          'priority': 'high',
          'message': _l10n.recommendWeakTopics(weakTopics.data!.length),
          'action': _l10n.recommendAiTutor,
        });
      }

      return Result.success(recommendations);
    } catch (e) {
      _logger.w('getRecommendations failed: $e');
      return Result.failure('StudyProgressTracker.getRecommendations: $e');
    }
  }

  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async {
    try {
      final badgeService = _badgeService ?? BadgeService(
        getStats: getOverallStats,
      );
      final badgesResult = await badgeService.getBadges(studentId);
      if (badgesResult.isFailure) {
        _logger.w('getBadges failed', badgesResult.error);
        return Result.failure(badgesResult.error);
      }
      final badges = badgesResult.data ?? [];
      final l10n = _l10n;
      final result = badges.map((b) => {
        'id': b.id,
        'name': badgeName(b.id, l10n),
        'description': badgeDescription(b.id, l10n),
        'unlockedAt': b.unlockedAt.toIso8601String(),
      }).toList();
      return Result.success(result);
    } catch (e) {
      _logger.w('getBadges failed: $e');
      return Result.failure('StudyProgressTracker.getBadges: $e');
    }
  }

  Future<Result<String>> getTopicMasteryLevel(String topicId, {String? studentId}) async {
    try {
      final levelResult = await getTopicMasteryLevelEnum(topicId, studentId: studentId);
      if (levelResult.isFailure) return Result.failure(levelResult.error);
      return Result.success(_masteryLevelLabel(levelResult.data!));
    } catch (e) {
      _logger.w('getTopicMasteryLevel failed: $e');
      return Result.failure('StudyProgressTracker.getTopicMasteryLevel: $e');
    }
  }

  Future<Result<MasteryLevel>> getTopicMasteryLevelEnum(String topicId, {String? studentId}) async {
    try {
      studentId ??= StudentIdService.shared.getStudentId().data ?? '';
      final result = await _masteryService.getTopicMastery(studentId, topicId);
      if (result.isSuccess && result.data != null) {
        return Result.success(result.data!.masteryLevel);
      }

      final statsResult = await getTopicProgress(studentId, topicId);
      if (statsResult.isFailure) {
        _logger.w('getTopicMasteryLevelEnum failed', statsResult.error);
        return Result.failure(statsResult.error);
      }
      final stats = statsResult.data ?? <String, dynamic>{};
      final attempts = (stats['attempts'] as num? ?? 0).toInt();
      final accuracy = ((stats['accuracy'] as num? ?? 0).toDouble()) / 100.0;
      MasteryLevel level;
      if (attempts == 0) {
        level = MasteryLevel.novice;
      } else if (accuracy >= 0.9 && attempts >= 10) {
        level = MasteryLevel.expert;
      } else if (accuracy >= 0.8 && attempts >= 5) {
        level = MasteryLevel.proficient;
      } else if (accuracy >= 0.6 && attempts >= 3) {
        level = MasteryLevel.developing;
      } else if (attempts >= 1) {
        level = MasteryLevel.browsing;
      } else {
        level = MasteryLevel.novice;
      }
      return Result.success(level);
    } catch (e) {
      _logger.w('getTopicMasteryLevelEnum failed: $e');
      return Result.failure('StudyProgressTracker.getTopicMasteryLevelEnum: $e');
    }
  }

  String _masteryLevelLabel(MasteryLevel level) {
    return switch (level) {
      MasteryLevel.novice => _l10n.masteryLevelNovice,
      MasteryLevel.browsing => _l10n.masteryLevelBrowsing,
      MasteryLevel.developing => _l10n.masteryLevelDeveloping,
      MasteryLevel.proficient => _l10n.masteryLevelProficient,
      MasteryLevel.expert => _l10n.masteryLevelExpert,
    };
  }

  /// Quotes a single CSV field (RFC 4180): embedded quotes are doubled.
  ///
  /// CSV output is data, not display, so numeric/time values stay in
  /// invariant `en` format regardless of the user's locale.
  String _csvField(Object? value) {
    final text = value?.toString() ?? '';
    return '"${text.replaceAll('"', '""')}"';
  }

  Future<Result<String>> exportProgressCSV(String studentId) async {
    try {
      final statsResult = await getOverallStats(studentId);
      if (statsResult.isFailure) {
        _logger.w('exportProgressCSV failed', statsResult.error);
        return Result.failure(statsResult.error);
      }
      final stats = statsResult.data ?? <String, dynamic>{};
      final trendResult = await getWeeklyTrend(4, studentId: studentId);
      if (trendResult.isFailure) {
        _logger.w('exportProgressCSV failed', trendResult.error);
        return Result.failure(trendResult.error);
      }
      final trend = trendResult.data ?? [];
      final badgesResult = await getBadges(studentId);
      if (badgesResult.isFailure) {
        _logger.w('exportProgressCSV failed', badgesResult.error);
        return Result.failure(badgesResult.error);
      }
      final badges = badgesResult.data ?? [];

      final csvLines = <String>[];

      // Every section is padded to the same 4-field width so the whole
      // file is one rectangular CSV (RFC 4180 parsers reject ragged rows).
      // The first column is the student id (header fixed in #832).
      csvLines.add('"Student ID","Metric","Value",""');

      csvLines.add('${_csvField(studentId)},${_csvField('totalAttempts')},${_csvField(stats['totalAttempts'])},""');
      csvLines.add('${_csvField(studentId)},${_csvField('correctAttempts')},${_csvField(stats['correctAttempts'])},""');
      csvLines.add('${_csvField(studentId)},${_csvField('accuracy')},${_csvField(stats['accuracy'])},""');
      csvLines.add('${_csvField(studentId)},${_csvField('avgTimePerQuestion')},${_csvField(stats['avgTimePerQuestion'])},""');
      csvLines.add('${_csvField(studentId)},${_csvField('totalStudyTimeHours')},${_csvField((stats['totalStudyTimeHours'] as num).toStringAsFixed(1))},""');
      csvLines.add('${_csvField(studentId)},${_csvField('weeklyActivity')},${_csvField(stats['weeklyActivity'])},""');
      csvLines.add('${_csvField(studentId)},${_csvField('dailyActivity')},${_csvField(stats['dailyActivity'])},""');

      csvLines.add('"Student ID","Week","Attempts","Accuracy"');
      for (var item in trend) {
        // The week token (`2026-W12`) is generated from integers, so it
        // needs no quoting; the other fields go through _csvField.
        csvLines.add('${_csvField(studentId)},${item['week']}-W${'${item['weekNumber']}'.padLeft(2, '0')},${_csvField(item['attempts'])},${_csvField(item['accuracy'])}');
      }

      csvLines.add('"Student ID","Badge Name","Date Unlocked",""');
      for (var badge in badges) {
        csvLines.add('${_csvField(studentId)},${_csvField(badge['name'])},${_csvField(badge['unlockedAt'])},""');
      }

      return Result.success(csvLines.join('\n'));
    } catch (e) {
      _logger.w('exportProgressCSV failed: $e');
      return Result.failure('StudyProgressTracker.exportProgressCSV: $e');
    }
  }

  Future<Result<String>> exportQuestionsAndAttemptsCSV(String studentId) async {
    try {
      final attemptsResult = await _attemptRepo.getByStudent(studentId);
      if (attemptsResult.isFailure) {
        _logger.w('exportQuestionsAndAttemptsCSV failed', attemptsResult.error);
        return Result.failure(attemptsResult.error);
      }
      final attempts = attemptsResult.data ?? [];

      final csvLines = <String>[];
      csvLines.add('"Question ID","Student ID","Correct","Time (s)","Timestamp"');

      for (final attempt in attempts) {
        csvLines.add('"${attempt.questionId}","$studentId","${attempt.isCorrect}","${attempt.timeSpentMs ~/ msPerSecond}","${formatExportTimestamp(attempt.timestamp)}"');
      }

      return Result.success(csvLines.join('\n'));
    } catch (e) {
      _logger.w('exportQuestionsAndAttemptsCSV failed: $e');
      return Result.failure('StudyProgressTracker.exportQuestionsAndAttemptsCSV: $e');
    }
  }

  Future<Result<String>> exportSessionHistoryCSV(String studentId) async {
    try {
      final sessionRepo = _sessionRepo;
      if (sessionRepo == null) {
        _logger.w('exportSessionHistoryCSV failed: SessionRepository not configured');
        return Result.failure(
            'StudyProgressTracker.exportSessionHistoryCSV: SessionRepository not configured');
      }
      final sessionsResult = await sessionRepo.getByStudent(studentId);
      if (sessionsResult.isFailure) {
        _logger.w('exportSessionHistoryCSV failed', sessionsResult.error);
        return Result.failure(sessionsResult.error);
      }
      final sessions = [...(sessionsResult.data ?? [])]
        ..sort((a, b) => a.startTime.compareTo(b.startTime));

      final csvLines = <String>[];
      csvLines.add('"Session ID","Student ID","Subject ID","Type","Start Time","End Time","Duration (ms)","Questions Answered","Correct Answers","Accuracy"');

      for (final session in sessions) {
        final accuracy = session.questionsAnswered > 0
            ? (session.correctAnswers / session.questionsAnswered * 100)
                .toStringAsFixed(1)
            : '0.0';
        csvLines.add([
          _csvField(session.id),
          _csvField(session.studentId),
          _csvField(session.subjectId ?? ''),
          _csvField(session.type.toString().split('.').last),
          _csvField(formatExportTimestamp(session.startTime)),
          _csvField(session.endTime == null ? '' : formatExportTimestamp(session.endTime!)),
          _csvField(session.actualDurationMs),
          _csvField(session.questionsAnswered),
          _csvField(session.correctAnswers),
          _csvField('$accuracy%'),
        ].join(','));
      }

      return Result.success(csvLines.join('\n'));
    } catch (e) {
      _logger.w('exportSessionHistoryCSV failed: $e');
      return Result.failure('StudyProgressTracker.exportSessionHistoryCSV: $e');
    }
  }
}
