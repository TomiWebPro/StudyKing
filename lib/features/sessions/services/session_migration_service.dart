import 'dart:convert';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';

class SessionMigrationService {
  static final Logger _logger = const Logger('SessionMigrationService');

  /// Retained for compatibility with boxes from older builds. The flag
  /// no longer gates the drain below and is no longer written: the
  /// focus feature keeps appending rows to `focus_sessions` after the
  /// first launch, so a permanent one-shot flag made every later row
  /// unreachable in `sessions_typed` (and a fresh install burned the
  /// flag while both boxes were still empty).
  static const flag = 'focus_migrated_v1';

  /// Drains the legacy `sessions` and live `focus_sessions` boxes into
  /// `sessions_typed`. Runs on every startup (via `DatabaseMigration`)
  /// in addition to migration step 2: the move is idempotent (existing
  /// ids are skipped, moved rows are deleted from their source box, and
  /// focus rows carrying per-topic details are retained in the live
  /// store but never duplicated).
  static Future<Result<void>> migrateIfNeeded() => Result.capture(() async {
    HiveInitializer.registerAdapters();
    final target = await HiveInitializer.box<Session>(
      HiveBoxNames.sessionsTyped,
    );
    for (final source in [HiveBoxNames.sessions, HiveBoxNames.focusSessions]) {
      final box = await HiveInitializer.box<String>(source);
      await _move(box, target, focus: source == HiveBoxNames.focusSessions);
    }
  }, context: 'migrate sessions');

  static Future<void> _move(
    Box<String> source,
    Box<Session> target, {
    required bool focus,
  }) async {
    var skipped = 0;
    for (final entry in source.toMap().entries) {
      late final Session session;
      late final bool keepDetails;
      try {
        final row = jsonDecode(entry.value) as Map<String, dynamic>;
        final id = row['id'];
        final start = row['startTime'];
        if (id is! String ||
            id.trim().isEmpty ||
            start is! String ||
            DateTime.tryParse(start) == null) {
          skipped++;
          continue;
        }
        // The live focus store also has per-topic statistics that the
        // unified Session cannot represent. Retain those original records.
        keepDetails =
            focus &&
            (row.containsKey('topicBreakdown') ||
                row.containsKey('masteryChanges'));
        session = focus
            ? focusToSession(row, id, DateTime.parse(start))
            : Session.fromJson(row);
      } catch (e) {
        _logger.w('Skipping invalid legacy session', e);
        skipped++;
        continue;
      }
      // Never discard an existing ID collision or swallow a storage error.
      if (target.containsKey(session.id)) {
        skipped++;
        continue;
      }
      await target.put(session.id, session);
      if (!keepDetails) await source.delete(entry.key);
    }
    if (skipped > 0) {
      _logger.w('Kept $skipped invalid or duplicate session rows');
    }
  }

  /// Maps a legacy/live focus-session JSON row onto the unified
  /// [Session] shape. Shared by the startup drain above and by
  /// `FocusSessionRepository.save`, which mirrors each new focus row
  /// into `sessions_typed` immediately.
  static Session focusToSession(
    Map<String, dynamic> row,
    String id,
    DateTime start,
  ) {
    DateTime? date(dynamic value) =>
        value is String ? DateTime.tryParse(value) : null;
    final end = date(row['endTime']);
    final seconds = row['actualDurationSeconds'];
    final minutes = row['plannedDurationMinutes'] ?? row['durationMinutes'];
    final completed = row['completed'] as bool? ?? end != null;
    return Session(
      id: id,
      studentId: row['studentId'] as String? ?? '',
      subjectId: row['subjectId'] as String?,
      topicId: row['topicId'] as String?,
      type: SessionType.focus,
      startTime: start,
      endTime: end,
      plannedDurationMinutes: minutes is int && minutes >= 0 ? minutes : 25,
      actualDurationMs: seconds is int && seconds >= 0
          ? seconds * msPerSecond
          : end != null && end.isAfter(start)
          ? end.difference(start).inMilliseconds
          : 0,
      questionsAnswered: row['questionsAnswered'] as int? ?? 0,
      correctAnswers: row['correctAnswers'] as int? ?? 0,
      completed: completed,
      status: completed ? SessionStatus.completed : SessionStatus.inProgress,
      createdAt: date(row['createdAt']) ?? start,
    );
  }
}
