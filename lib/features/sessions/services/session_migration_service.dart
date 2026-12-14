import 'dart:convert';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/study_utils.dart';

/// Collision-visible report for [SessionMigrationService.migrateIfNeeded].
class SessionMigrationReport {
  const SessionMigrationReport({
    this.moved = 0,
    this.skippedInvalid = 0,
    this.collisions = const [],
  });

  final int moved;
  final int skippedInvalid;
  final List<String> collisions;

  int get skipped => skippedInvalid + collisions.length;
  bool get hasCollisions => collisions.isNotEmpty;
}

class SessionMigrationService {
  static final Logger _logger = const Logger('SessionMigrationService');

  static const flag = 'focus_migrated_v1';

  static Future<Result<SessionMigrationReport>> migrateIfNeeded() =>
      Result.capture(() async {
        final versions = await HiveInitializer.box<int>(HiveBoxNames.dbVersion);
        if (versions.get(flag) == 1) {
          return const SessionMigrationReport();
        }
        HiveInitializer.registerAdapters();
        final target = await HiveInitializer.box<Session>(
          HiveBoxNames.sessionsTyped,
        );
        var moved = 0;
        var skippedInvalid = 0;
        final collisions = <String>[];
        for (final source
            in [HiveBoxNames.sessions, HiveBoxNames.focusSessions]) {
          final box = await HiveInitializer.box<String>(source);
          final partial = await _move(
            box,
            target,
            focus: source == HiveBoxNames.focusSessions,
          );
          moved += partial.moved;
          skippedInvalid += partial.skippedInvalid;
          collisions.addAll(partial.collisions);
        }
        await versions.put(flag, 1);
        if (collisions.isNotEmpty) {
          _logger.w(
            'Session migration collisions: ${collisions.length} '
            'key(s) already present [${collisions.join(', ')}]; '
            'existing records preserved, sources retained for review',
          );
        }
        if (skippedInvalid > 0) {
          _logger.w('Kept $skippedInvalid invalid session row(s)');
        }
        return SessionMigrationReport(
          moved: moved,
          skippedInvalid: skippedInvalid,
          collisions: List.unmodifiable(collisions),
        );
      }, context: 'migrate sessions');

  static Future<SessionMigrationReport> _move(
    Box<String> source,
    Box<Session> target, {
    required bool focus,
  }) async {
    var moved = 0;
    var skippedInvalid = 0;
    final collisions = <String>[];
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
          _logger.w('Skipping invalid legacy session row ${entry.key}: missing id/startTime');
          skippedInvalid++;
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
        _logger.w('Skipping invalid legacy session ${entry.key}', e);
        skippedInvalid++;
        continue;
      }
      // Never discard an existing ID collision or swallow a storage error.
      if (target.containsKey(session.id)) {
        _logger.w(
          'Session migration collision: ${session.id} already present; '
          'preserving target and retaining source ${entry.key}',
        );
        collisions.add(session.id);
        continue;
      }
      try {
        await target.put(session.id, session);
      } catch (e) {
        _logger.w('Failed to migrate session ${session.id}', e);
        skippedInvalid++;
        continue;
      }
      if (!keepDetails) {
        try {
          await source.delete(entry.key);
        } catch (e) {
          _logger.w('Failed to clean migrated source ${entry.key}', e);
        }
      }
      moved++;
    }
    return SessionMigrationReport(
      moved: moved,
      skippedInvalid: skippedInvalid,
      collisions: List.unmodifiable(collisions),
    );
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
