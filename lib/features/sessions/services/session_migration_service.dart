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
      if (!keepDetails) await source.delete(entry.key);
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
    // `FocusSession.toJson` writes `subjectIds` (a list) and
    // `durationMinutes`; older rows wrote a single `subjectId` and
    // `actualDurationSeconds`. Reading only the old keys silently dropped
    // subject attribution and the recorded duration for every migrated
    // focus session (FocusSession.toJson never wrote them).
    final subjectIds = row['subjectIds'] is List
        ? (row['subjectIds'] as List).whereType<String>().toList()
        : const <String>[];
    final subjectId = (row['subjectId'] as String?) ??
        (subjectIds.isNotEmpty ? subjectIds.first : null);
    final durationMinutes = row['durationMinutes'];
    return Session(
      id: id,
      studentId: row['studentId'] as String? ?? '',
      subjectId: subjectId,
      topicId: row['topicId'] as String?,
      type: SessionType.focus,
      startTime: start,
      endTime: end,
      plannedDurationMinutes: minutes is int && minutes >= 0 ? minutes : 25,
      actualDurationMs: seconds is int && seconds >= 0
          ? seconds * msPerSecond
          : durationMinutes is int && durationMinutes >= 0
          ? durationMinutes * msPerMinute
          : end != null && end.isAfter(start)
          ? end.difference(start).inMilliseconds
          : 0,
      // A focus session can span several subjects. `Session.subjectId` holds
      // the first one; when more exist, keep them all in sourceIds instead of
      // dropping them: the source row is deleted after migration.
      sourceIds: subjectIds.length > 1 ? subjectIds : const [],
      questionsAnswered: row['questionsAnswered'] as int? ?? 0,
      correctAnswers: row['correctAnswers'] as int? ?? 0,
      completed: completed,
      status: completed ? SessionStatus.completed : SessionStatus.inProgress,
      createdAt: date(row['createdAt']) ?? start,
    );
  }
}
