import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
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

  static Future<Result<void>> migrateIfNeeded({
    @visibleForTesting Box<int>? versionsBox,
  }) => Result.capture(() async {
    final versions =
        versionsBox ?? await HiveInitializer.box<int>(HiveBoxNames.dbVersion);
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
      // put() only hands the frame to the OS: flush so a crash cannot bring
      // back the drained legacy rows while the flag is already on disk (#1384).
      await versions.flush();
    } else {
      _logger.w(
        'Session migration incomplete; retrying on next start: $retryable',
      );
    }
  }, context: 'migrate sessions');

  /// Moves one legacy [source] box's rows into [target].
  ///
  /// Exposed for tests that need to observe the flush-before-delete ordering
  /// with box spies (#1384); production goes through [migrateIfNeeded].
  @visibleForTesting
  static Future<Result<void>> moveLegacyRows(
    Box<String> source,
    Box<Session> target, {
    bool focus = true,
  }) => Result.capture(
    () async {
      await _move(source, target, focus: focus);
    },
    context: 'move legacy sessions',
  );

  /// Moves every migratable row and returns the source keys kept because
  /// their row could not be decoded/mapped (retryable on the next start).
  static Future<List<String>> _move(
    Box<String> source,
    Box<Session> target, {
    required bool focus,
  }) async {
    final retryable = <String>[];
    final alreadyMigrated = <String>[];
    // Source rows are deleted only after the target box is flushed: Hive's
    // put() just hands the frame to the OS, so deleting first could lose a
    // session permanently if the process dies before writeback (#1384).
    final migratedKeys = <dynamic>[];
    // Iterate keys instead of source.toMap(): Hive's toMap() casts every
    // value to E up front, so one mistyped legacy frame would abort the whole
    // migration before the per-entry guard below could skip it.
    for (final key in source.keys) {
      final keyLabel = '$key';
      late final Session session;
      late final bool keepDetails;
      try {
        final raw = source.get(key);
        if (raw is! String) {
          _logger.w(
            'Skipping legacy session $key with unexpected value type '
            '${raw.runtimeType}',
          );
          retryable.add(keyLabel);
          continue;
        }
        final row = jsonDecode(raw) as Map<String, dynamic>;
        final id = row['id'];
        final start = row['startTime'];
        if (id is! String ||
            id.trim().isEmpty ||
            start is! String ||
            DateTime.tryParse(start) == null) {
          retryable.add(keyLabel);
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
        alreadyMigrated.add(keyLabel);
        continue;
      }
      await target.put(session.id, session);
      if (!keepDetails) migratedKeys.add(key);
    }
    await target.flush();
    for (final key in migratedKeys) {
      await source.delete(key);
    }
    // Flushed before the one-shot flag is: otherwise a crash could keep the
    // flag and bring the drained rows back for good (#3935).
    await source.flush();
    if (retryable.isNotEmpty) {
      _logger.w('Kept ${retryable.length} invalid session rows: $retryable');
    }
    }
    if (alreadyMigrated.isNotEmpty) {
      _logger.w(
        'Kept ${alreadyMigrated.length} session rows already present in '
        '${HiveBoxNames.sessionsTyped}: $alreadyMigrated',
      );
    }
    return retryable;
  }

  /// Maps a production focus row (`FocusSession.toJson`) onto a [Session].
  ///
  /// The focus store keeps subjects as a list and topics inside
  /// `topicBreakdown`; the recorded elapsed time is `durationMinutes`. The
  /// schema has no planned duration, so none is fabricated (#789).
  static Session _focus(Map<String, dynamic> row, String id, DateTime start) {
    DateTime? date(dynamic value) =>
        value is String ? DateTime.tryParse(value) : null;
    final end = date(row['endTime']);
    final subjectIds = row['subjectIds'];
    final subjectId = subjectIds is List && subjectIds.isNotEmpty
        ? subjectIds.first?.toString()
        : null;
    final breakdown = row['topicBreakdown'];
    final topicId = breakdown is Map && breakdown.isNotEmpty
        ? breakdown.keys.first.toString()
        : null;
    final minutes = row['durationMinutes'];
    final completed = end != null;
    return Session(
      id: id,
      studentId: row['studentId'] as String? ?? '',
      subjectId: subjectId,
      topicId: topicId,
      type: SessionType.focus,
      startTime: start,
      endTime: end,
      actualDurationMs: minutes is int && minutes >= 0
          ? minutes * msPerMinute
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
