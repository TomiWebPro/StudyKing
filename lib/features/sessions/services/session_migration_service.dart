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

  static const flag = 'focus_migrated_v1';

  /// Re-runs the legacy session migration after a backup restore.
  ///
  /// `db_version` is device state and is not part of a backup, so a
  /// restored v1 backup can leave the one-shot flag set while its legacy
  /// `sessions`/`focus_sessions` rows sit unmigrated. Clearing the flag
  /// and re-running is collision-safe: rows whose IDs already exist in
  /// `sessions_typed` are kept as-is.
  static Future<Result<void>> migrateRestoredLegacySessions() async {
    final cleared = await Result.capture(() async {
      final versions = await HiveInitializer.box<int>(HiveBoxNames.dbVersion);
      await versions.delete(flag);
    }, context: 'migrate restored legacy sessions');
    if (cleared.isFailure) return cleared;
    final migrated = await migrateIfNeeded();
    if (migrated.isFailure) {
      _logger.w('Restored legacy session migration failed: ${migrated.error}');
      return Result<void>.failure(
        migrated.error ?? 'Restored legacy session migration failed',
      );
    }
    return Result<void>.success(null);
  }

  static Future<Result<void>> migrateIfNeeded() => Result.capture(() async {
    final versions = await HiveInitializer.box<int>(HiveBoxNames.dbVersion);
    if (versions.get(flag) == 1) return;
    HiveInitializer.registerAdapters();
    final target = await HiveInitializer.box<Session>(
      HiveBoxNames.sessionsTyped,
    );
    for (final source in [HiveBoxNames.sessions, HiveBoxNames.focusSessions]) {
      final box = await HiveInitializer.box<String>(source);
      await _move(box, target, focus: source == HiveBoxNames.focusSessions);
    }
    await versions.put(flag, 1);
  }, context: 'migrate sessions');

  static Future<void> _move(
    Box<String> source,
    Box<Session> target, {
    required bool focus,
  }) async {
    var skipped = 0;
    // Iterate keys instead of source.toMap(): Hive's toMap() casts every
    // value to E up front, so one mistyped legacy frame would abort the whole
    // migration before the per-entry guard below could skip it.
    for (final key in source.keys) {
      late final Session session;
      late final bool keepDetails;
      try {
        final raw = source.get(key);
        if (raw is! String) {
          _logger.w(
            'Skipping legacy session $key with unexpected value type '
            '${raw.runtimeType}',
          );
          skipped++;
          continue;
        }
        final row = jsonDecode(raw) as Map<String, dynamic>;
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
        // unified Session cannot represent. Retain those original records
        // only when they actually carry per-topic data: FocusSession.toJson
        // always emits both keys, even for empty maps.
        bool hasNonEmptyMap(String key) {
          final value = row[key];
          return value is Map && value.isNotEmpty;
        }

        final hasTopicBreakdown = hasNonEmptyMap('topicBreakdown');
        final hasMasteryChanges = hasNonEmptyMap('masteryChanges');
        keepDetails = focus && (hasTopicBreakdown || hasMasteryChanges);
        session = focus
            ? _focus(row, id, DateTime.parse(start))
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
      if (!keepDetails) await source.delete(key);
    }
    if (skipped > 0) {
      _logger.w('Kept $skipped invalid or duplicate session rows');
    }
  }

  static Session _focus(Map<String, dynamic> row, String id, DateTime start) {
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
