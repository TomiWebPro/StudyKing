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

  static Future<Result<void>> migrateIfNeeded() => Result.capture(() async {
    final versions = await HiveInitializer.box<int>(HiveBoxNames.dbVersion);
    if (versions.get(flag) == 1) return;
    HiveInitializer.registerAdapters();
    final target = await HiveInitializer.box<Session>(
      HiveBoxNames.sessionsTyped,
    );
    final retryable = <String>[];
    for (final source in [HiveBoxNames.sessions, HiveBoxNames.focusSessions]) {
      final box = await HiveInitializer.box<String>(source);
      retryable.addAll(
        await _move(box, target, focus: source == HiveBoxNames.focusSessions),
      );
    }
    // A row kept because it could not be decoded is not migrated: leaving the
    // flag unset retries it on the next start, so a later, fixed decoder can
    // still rescue it instead of it being stranded forever (#1645).
    if (retryable.isEmpty) {
      await versions.put(flag, 1);
    } else {
      _logger.w(
        'Session migration incomplete; retrying on next start: $retryable',
      );
    }
  }, context: 'migrate sessions');

  /// Moves every migratable row and returns the source keys kept because
  /// their row could not be decoded/mapped (retryable on the next start).
  static Future<List<String>> _move(
    Box<String> source,
    Box<Session> target, {
    required bool focus,
  }) async {
    final retryable = <String>[];
    final alreadyMigrated = <String>[];
    for (final entry in source.toMap().entries) {
      final key = '${entry.key}';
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
          retryable.add(key);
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
        retryable.add(key);
        continue;
      }
      // Never discard an existing ID collision or swallow a storage error.
      // The session is already in the typed box (the row survived a crash
      // between `target.put` and `source.delete`), so it is not retryable.
      if (target.containsKey(session.id)) {
        alreadyMigrated.add(key);
        continue;
      }
      await target.put(session.id, session);
      if (!keepDetails) await source.delete(entry.key);
    }
    if (retryable.isNotEmpty) {
      _logger.w('Kept ${retryable.length} invalid session rows: $retryable');
    }
    if (alreadyMigrated.isNotEmpty) {
      _logger.w(
        'Kept ${alreadyMigrated.length} session rows already present in '
        '${HiveBoxNames.sessionsTyped}: $alreadyMigrated',
      );
    }
    return retryable;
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
