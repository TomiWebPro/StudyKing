import 'dart:math';

import 'package:studyking/core/constants/spaced_repetition_config.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Best-effort numeric coercion for persisted SR payloads.
///
/// Legacy payloads may encode integral fields (`r`, `pi`, `lr`, `grade`,
/// `intervalMs`) as doubles (e.g. `3.0` via JSON round-trips through other
/// tools), so a plain `as int` cast throws. Numeric strings are also
/// tolerated. Returns null for anything unparseable instead of throwing.
int? _numToIntOrNull(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return num.tryParse(value)?.toInt();
  return null;
}

double? _numToDoubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

/// Calendar-day difference `a - b` in whole days. Both
/// arguments are local timestamps; the computation is done
/// on UTC-normalized dates so a DST transition (a 23h or
/// 25h calendar day) cannot shift the result the way
/// elapsed-time `difference().inDays` does.
int _calendarDayDiff(DateTime a, DateTime b) {
  final utcA = DateTime.utc(a.year, a.month, a.day);
  final utcB = DateTime.utc(b.year, b.month, b.day);
  return utcA.difference(utcB).inDays;
}

class ReviewLogEntry {
  final String questionId;
  final DateTime timestamp;
  final int grade;
  final double easeFactor;
  final Duration interval;
  final DateTime nextReview;

  ReviewLogEntry({
    required this.questionId,
    required this.timestamp,
    required this.grade,
    required this.easeFactor,
    required this.interval,
    required this.nextReview,
  });

  Map<String, dynamic> toJson() => {
    'questionId': questionId,
    'timestamp': timestamp.toIso8601String(),
    'grade': grade,
    'easeFactor': easeFactor,
    'intervalMs': interval.inMilliseconds,
    'nextReview': nextReview.toIso8601String(),
  };

  /// Parses one persisted entry. Integral fields accept int, double, or
  /// numeric-string encodings (legacy payloads); a missing/unparseable
  /// essential field (questionId, timestamps, grade) yields a failure
  /// [Result] so callers such as [QuestionSRData.fromJson] can skip just
  /// this entry instead of discarding the whole payload.
  static Result<ReviewLogEntry> fromJson(Map<String, dynamic> json) {
    final rawQuestionId = json['questionId'];
    if (rawQuestionId == null) {
      return Result.failure('ReviewLogEntry missing questionId');
    }
    final grade = _numToIntOrNull(json['grade']);
    if (grade == null) {
      return Result.failure(
        'ReviewLogEntry grade is not numeric: ${json['grade']}',
      );
    }
    final rawTimestamp = json['timestamp'];
    final timestamp = rawTimestamp is String
        ? DateTime.tryParse(rawTimestamp)
        : null;
    if (timestamp == null) {
      return Result.failure(
        'ReviewLogEntry timestamp is unparseable: $rawTimestamp',
      );
    }
    final rawNextReview = json['nextReview'];
    final nextReview = rawNextReview is String
        ? DateTime.tryParse(rawNextReview)
        : null;
    if (nextReview == null) {
      return Result.failure(
        'ReviewLogEntry nextReview is unparseable: $rawNextReview',
      );
    }
    return Result.success(ReviewLogEntry(
      questionId: rawQuestionId.toString(),
      timestamp: timestamp,
      grade: grade,
      easeFactor: _numToDoubleOrNull(json['easeFactor']) ?? 2.5,
      interval: Duration(
        milliseconds: _numToIntOrNull(json['intervalMs']) ?? 0,
      ),
      nextReview: nextReview,
    ));
  }
}

class QuestionSRData {
  static final Logger _logger = const Logger('QuestionSRData');

  final int repetitions;
  final double easeFactor;
  final Duration? previousInterval;
  final DateTime? lastReview;
  final List<ReviewLogEntry> reviewLog;

  const QuestionSRData({
    this.repetitions = 0,
    this.easeFactor = 2.5,
    this.previousInterval,
    this.lastReview,
    this.reviewLog = const [],
  });

  QuestionSRData copyWith({
    int? repetitions,
    double? easeFactor,
    Duration? previousInterval,
    DateTime? lastReview,
    List<ReviewLogEntry>? reviewLog,
    bool clearPreviousInterval = false,
  }) {
    return QuestionSRData(
      repetitions: repetitions ?? this.repetitions,
      easeFactor: easeFactor ?? this.easeFactor,
      previousInterval: clearPreviousInterval
          ? null
          : (previousInterval ?? this.previousInterval),
      lastReview: lastReview ?? this.lastReview,
      reviewLog: reviewLog ?? this.reviewLog,
    );
  }

  /// The tail of [reviewLog] that is persisted: scheduling only ever reads
  /// `.last`, so keep at most [SpacedRepetitionEngine.maxReviewLogEntries]
  /// entries to bound the `srDataJson` payload per question.
  List<ReviewLogEntry> get _persistedLog {
    const cap = SpacedRepetitionEngine.maxReviewLogEntries;
    if (reviewLog.length <= cap) return reviewLog;
    return reviewLog.sublist(reviewLog.length - cap);
  }

  /// Serialises every field, including the bounded [reviewLog], so that
  /// scheduling decisions survive an app restart.
  ///
  /// The abbreviated keys (`r`, `ef`, `pi`, `lr`) are retained for backward
  /// compatibility with previously persisted payloads; `log` is additive, so
  /// legacy data without it deserialises to an empty log.

  Map<String, dynamic> toJson() => {
    'r': repetitions,
    'ef': easeFactor,
    if (previousInterval != null) 'pi': previousInterval!.inMilliseconds,
    if (lastReview != null) 'lr': lastReview!.millisecondsSinceEpoch,
    'log': _persistedLog.map((e) => e.toJson()).toList(),
  };

  /// Deserialises a payload produced by [toJson] (or a legacy payload lacking
  /// a `log` key). Never throws: malformed log entries are skipped (with a
  /// warning) while the remaining entries and the `r`/`ef`/`pi`/`lr` fields
  /// survive, and numeric fields tolerate int/double encodings.
  factory QuestionSRData.fromJson(Map<String, dynamic> json) {
    final log = <ReviewLogEntry>[];
    final rawLog = json['log'];
    if (rawLog is List) {
      for (final entry in rawLog) {
        if (entry is! Map) {
          _logger.w(
            'Skipping malformed SR review log entry (not a map): $entry',
          );
          continue;
        }
        final entryResult =
            ReviewLogEntry.fromJson(Map<String, dynamic>.from(entry));
        if (entryResult.isSuccess) {
          log.add(entryResult.data!);
        } else {
          _logger.w(
            'Skipping malformed SR review log entry: ${entryResult.error}',
          );
        }
      }
    } else if (rawLog != null) {
      _logger.w(
        'Ignoring malformed SR review log (expected a list, '
        'got ${rawLog.runtimeType})',
      );
    }
    const cap = SpacedRepetitionEngine.maxReviewLogEntries;
    final boundedLog = log.length > cap ? log.sublist(log.length - cap) : log;

    final piMs = _numToIntOrNull(json['pi']);
    final lrRaw = json['lr'];
    final lrMs = _numToIntOrNull(lrRaw);
    DateTime? lastReview;
    if (lrMs != null) {
      lastReview = DateTime.fromMillisecondsSinceEpoch(lrMs);
    } else if (lrRaw is String) {
      lastReview = DateTime.tryParse(lrRaw);
    }

    return QuestionSRData(
      repetitions: _numToIntOrNull(json['r']) ?? 0,
      easeFactor: _numToDoubleOrNull(json['ef']) ?? 2.5,
      previousInterval: piMs != null ? Duration(milliseconds: piMs) : null,
      lastReview: lastReview,
      reviewLog: boundedLog,
    );
  }
}

class SM2Result {
  final DateTime nextReview;
  final QuestionSRData updatedData;

  SM2Result({required this.nextReview, required this.updatedData});
}

class SpacedRepetitionEngine {
  static const double defaultEaseFactor = 2.5;
  static const Duration initialInterval = Duration(days: 1);
  static const Duration secondInterval = Duration(days: 6);

  /// User-configurable SM-2 bounds (#2773). Defaults mirror [SrConfig] so
  /// an engine built without settings behaves exactly as before; the
  /// practice providers pass the values the user picked in Settings.
  ///
  /// [minInterval] floors every scheduled interval; [maxInterval] caps the
  /// growth branch (SM-2 intervals grow by `prev × EF` with no inherent
  /// upper bound, so without a cap a well-known item drifts to multi-year
  /// gaps and effectively stops being reviewed — vision §86). The 200-day
  /// default keeps every item revisited at least ~twice a year.
  /// [minEaseFactor] floors the ease factor after grade adjustments.
  final Duration minInterval;
  final Duration maxInterval;
  final double minEaseFactor;

  /// Maximum number of [ReviewLogEntry]s retained per question.
  ///
  /// Scheduling only ever reads the latest entry (`reviewLog.last`), so the
  /// persisted log is kept to the last [maxReviewLogEntries] entries;
  /// otherwise every answer re-serialises an ever-growing history into
  /// `Question.srDataJson` for the lifetime of the question.
  static const int maxReviewLogEntries = 50;

  const SpacedRepetitionEngine({
    this.minInterval = SrConfig.defaultMinInterval,
    this.maxInterval = SrConfig.defaultMaxInterval,
    this.minEaseFactor = SrConfig.defaultMinEaseFactor,
  });

  /// Effective bounds, defensively ordered in case stored settings ever
  /// put the minimum above the maximum.
  Duration get _effectiveMinInterval => minInterval;
  Duration get _effectiveMaxInterval =>
      maxInterval < minInterval ? minInterval : maxInterval;

  /// Clamps [interval] into the configured `[minInterval, maxInterval]`
  /// window so no scheduling branch can escape the user's settings.
  Duration _clampInterval(Duration interval) {
    if (interval < _effectiveMinInterval) return _effectiveMinInterval;
    if (interval > _effectiveMaxInterval) return _effectiveMaxInterval;
    return interval;
  }

  SM2Result scheduleReview({
    required String questionId,
    required int grade,
    QuestionSRData? currentData,
    DateTime? now,
  }) {
    final reviewTime = now ?? DateTime.now();
    final data = currentData ?? const QuestionSRData();
    final clampedGrade = grade.clamp(0, 5);

    int newRepetitions;
    Duration newInterval;
    double newEaseFactor;

    if (clampedGrade >= 3) {
      newRepetitions = data.repetitions + 1;
      if (data.repetitions == 0) {
        newInterval = initialInterval;
      } else if (data.repetitions == 1) {
        newInterval = secondInterval;
      } else {
        final prevMs = data.previousInterval?.inMilliseconds.toDouble() ??
            initialInterval.inMilliseconds.toDouble();
        newInterval = Duration(
          milliseconds: (prevMs * data.easeFactor).round(),
        );
      }
    } else {
      newRepetitions = 0;
      newInterval = initialInterval;
    }

    // Apply the user's [minInterval]/[maxInterval] settings to every
    // branch (#2773): the growth cap, the first/second-review steps and
    // the failure reset all respect the same configured window.
    newInterval = _clampInterval(newInterval);

    newEaseFactor = data.easeFactor +
        (0.1 - (5 - clampedGrade) * (0.08 + (5 - clampedGrade) * 0.02));
    newEaseFactor = newEaseFactor.clamp(minEaseFactor, 5.0);

    final nextReview = reviewTime.add(newInterval);

    final logEntry = ReviewLogEntry(
      questionId: questionId,
      timestamp: reviewTime,
      grade: clampedGrade,
      easeFactor: newEaseFactor,
      interval: newInterval,
      nextReview: nextReview,
    );

    final appendedLog = [...data.reviewLog, logEntry];
    final updatedLog = appendedLog.length > maxReviewLogEntries
        ? appendedLog.sublist(appendedLog.length - maxReviewLogEntries)
        : appendedLog;

    final updatedData = QuestionSRData(
      repetitions: newRepetitions,
      easeFactor: newEaseFactor,
      previousInterval: newInterval,
      lastReview: reviewTime,
      reviewLog: updatedLog,
    );

    return SM2Result(nextReview: nextReview, updatedData: updatedData);
  }

  SM2Result migrateFromLegacy({
    required String questionId,
    required DateTime? legacyNextReview,
    required DateTime? legacyLastReview,
    required int totalAttempts,
    required double accuracy,
    DateTime? now,
  }) {
    final reviewTime = now ?? DateTime.now();

    int initialRepetitions;
    double initialEaseFactor;
    Duration? initialInterval;

    if (legacyNextReview != null && legacyNextReview.isAfter(reviewTime)) {
      // Calendar-day count: elapsed-time `difference().inDays`
      // truncates a 23h/25h DST day, so a window spanning a
      // spring-forward transition counts one day short and
      // seeds the wrong SM-2 branch (and interval).
      final daysUntilReview =
          _calendarDayDiff(legacyNextReview, reviewTime);
      if (daysUntilReview >= 7) {
        initialRepetitions = max(3, totalAttempts);
        initialEaseFactor = 2.5;
        initialInterval = Duration(days: daysUntilReview);
      } else if (daysUntilReview >= 3) {
        initialRepetitions = max(2, totalAttempts ~/ 2);
        initialEaseFactor = 2.2;
        initialInterval = Duration(days: daysUntilReview);
      } else if (daysUntilReview >= 1) {
        initialRepetitions = max(1, totalAttempts ~/ 3);
        initialEaseFactor = 2.0;
        initialInterval = Duration(days: daysUntilReview);
      } else if (daysUntilReview == 0) {
        // Due later today: preserve the remaining schedule (at least one
        // day out) instead of resetting to due-immediately.
        initialRepetitions = max(1, totalAttempts ~/ 3);
        initialEaseFactor = 2.0;
        final remaining = legacyNextReview.difference(reviewTime);
        initialInterval = remaining > const Duration(days: 1)
            ? remaining
            : const Duration(days: 1);
      } else {
        initialRepetitions = 0;
        initialEaseFactor = defaultEaseFactor;
        initialInterval = null;
      }
    } else {
      initialRepetitions = 0;
      initialEaseFactor = defaultEaseFactor;
      initialInterval = null;
    }

    if (accuracy < 0.5 && initialRepetitions > 0) {
      initialRepetitions = 0;
      initialEaseFactor = defaultEaseFactor;
      initialInterval = null;
    }

    // Clamp legacy intervals to the same ceiling as live scheduling so a
    // migrated item does not start with a multi-year gap.
    if (initialInterval != null && initialInterval > maxInterval) {
      initialInterval = maxInterval;
    }

    final nextReview = initialInterval != null
        ? reviewTime.add(initialInterval)
        : reviewTime;

    final logEntry = ReviewLogEntry(
      questionId: questionId,
      timestamp: reviewTime,
      grade: accuracy >= 0.9
          ? 5
          : accuracy >= 0.7
              ? 4
              : accuracy >= 0.5
                  ? 3
                  : accuracy >= 0.3
                      ? 2
                      : 1,
      easeFactor: initialEaseFactor,
      interval: initialInterval ?? Duration.zero,
      nextReview: nextReview,
    );

    final updatedData = QuestionSRData(
      repetitions: initialRepetitions,
      easeFactor: initialEaseFactor,
      previousInterval: initialInterval,
      lastReview: legacyLastReview ?? reviewTime,
      reviewLog: [logEntry],
    );

    return SM2Result(nextReview: nextReview, updatedData: updatedData);
  }

  double computeRecallProbability({
    required QuestionSRData data,
    DateTime? now,
  }) {
    if (data.lastReview == null || data.previousInterval == null) return 1.0;
    final currentTime = now ?? DateTime.now();
    final elapsed = currentTime.difference(data.lastReview!);
    final intervalMs = data.previousInterval!.inMilliseconds.toDouble();
    if (intervalMs <= 0) return 1.0;

    final elapsedMs = elapsed.inMilliseconds.toDouble();
    final stability = intervalMs / log(2);
    final retrievability = exp(-elapsedMs / stability);

    return retrievability.clamp(0.0, 1.0);
  }

  int mapConfidenceToGrade({
    required bool isCorrect,
    required int confidence,
  }) {
    if (!isCorrect) {
      if (confidence <= 2) return 0;
      if (confidence <= 3) return 1;
      return 2;
    }
    switch (confidence) {
      case 1:
        return 3;
      case 2:
        return 3;
      case 3:
        return 4;
      case 4:
        return 5;
      case 5:
        return 5;
      default:
        return isCorrect ? 4 : 1;
    }
  }

  /// Recall probability for a whole variant family.
  ///
  /// A concept should be re-tested when *any* of its surface forms is at risk of
  /// being forgotten, so this returns the **lowest** recall probability across
  /// the supplied per-variant [QuestionSRData] (i.e. the most vulnerable
  /// variant drives review priority). Returns 1.0 when [datas] is empty (no
  /// scheduling data yet).
  double variantGroupRecallProbability(
    List<QuestionSRData> datas, {
    DateTime? now,
  }) {
    if (datas.isEmpty) return 1.0;
    var lowest = 1.0;
    for (final data in datas) {
      final recall = computeRecallProbability(data: data, now: now);
      if (recall < lowest) lowest = recall;
    }
    return lowest;
  }

  /// The earliest next-review time across a variant family.
  ///
  /// Use this to schedule the next practice of the underlying concept: the
  /// family becomes due as soon as its most urgent variant is due.
  DateTime variantGroupNextReview(List<QuestionSRData> datas, {DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    if (datas.isEmpty) return currentTime;
    DateTime? earliest;
    for (final data in datas) {
      final review = data.reviewLog.isNotEmpty
          ? data.reviewLog.last.nextReview
          : _nextReviewWithoutLog(data, fallback: currentTime);
      if (earliest == null || review.isBefore(earliest)) earliest = review;
    }
    return earliest!;
  }

  /// Next-review for log-less data (e.g. legacy `{"r","ef","pi","lr"}`
  /// payloads): the stored interval still applies, so derive the review from
  /// `lastReview + previousInterval` and fall back to +1 day only when no
  /// interval was ever recorded. Data with no scheduling info at all is due
  /// immediately ([fallback]).
  DateTime _nextReviewWithoutLog(
    QuestionSRData data, {
    required DateTime fallback,
  }) {
    final last = data.lastReview;
    if (last == null) return fallback;
    return last.add(data.previousInterval ?? const Duration(days: 1));
  }

  /// Whether a variant family needs review now.
  ///
  /// Returns true when any variant is past its [QuestionSRData] last review
  /// interval (due for review) or has no scheduling data yet (never practiced).
  bool isConceptDue(List<QuestionSRData> datas, {DateTime? now}) {
    final currentTime = now ?? DateTime.now();
    if (datas.isEmpty) return true;
    for (final data in datas) {
      final next = data.reviewLog.isNotEmpty
          ? data.reviewLog.last.nextReview
          : _nextReviewWithoutLog(data, fallback: currentTime);
      if (!next.isAfter(currentTime)) return true;
    }
    return false;
  }
}
