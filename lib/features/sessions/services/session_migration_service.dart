import 'dart:convert';
import 'package:flutter/foundation.dart' show visibleForTesting;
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
    this.skippedKeys = const [],
  });

  final int moved;
  final int skippedInvalid;
  final List<String> collisions;

  /// Source keys kept because their row could not be decoded/mapped
  /// (#1645); the done flag stays unset while this is non-empty.
  final List<String> skippedKeys;

  int get skipped => skippedInvalid + collisions.length;
  bool get hasCollisions => collisions.isNotEmpty;
}

class SessionMigrationService {
  static final Logger _logger = const Logger('SessionMigrationService');

  static const flag = 'focus_migrated_v1';

  static Future<Result<SessionMigrationReport>> migrateIfNeeded({
    @visibleForTesting Box<int>? versionsBox,
  }) => Result.capture(() async {
    final versions =
        versionsBox ?? await HiveInitializer.box<int>(HiveBoxNames.dbVersion);
    HiveInitializer.registerAdapters();
    final target = await HiveInitializer.box<Session>(
      HiveBoxNames.sessionsTyped,
    );
    final report = versions.get(flag) == 1
        ? const SessionMigrationReport()
        : await _migrateLegacy(versions, target);
    // The flag covers the legacy rows only. Focus mode keeps writing to its
    // own box, so its new rows are unified on every start (#1724).
    final copied = await _copyFocusRows(
      await HiveInitializer.box<String>(HiveBoxNames.focusSessions),
      target,
      versions,
    );
    return SessionMigrationReport(
      moved: report.moved + copied,
      skippedInvalid: report.skippedInvalid,
      collisions: report.collisions,
      skippedKeys: report.skippedKeys,
    );
  }, context: 'migrate sessions');

  /// Brings focus rows saved since startup into the unified store right away,
  /// so today's focus time and the daily cap count them. Does nothing before
  /// the boxes are open; the next start catches up.
  static Future<Result<void>> unifyFocusRows() => Result.capture(() async {
    if (!Hive.isBoxOpen(HiveBoxNames.dbVersion) ||
        !Hive.isBoxOpen(HiveBoxNames.sessionsTyped) ||
        !Hive.isBoxOpen(HiveBoxNames.focusSessions)) {
      return;
    }
    await _copyFocusRows(
      Hive.box<String>(HiveBoxNames.focusSessions),
      Hive.box<Session>(HiveBoxNames.sessionsTyped),
      Hive.box<int>(HiveBoxNames.dbVersion),
    );
  }, context: 'unify focus sessions');

  static const _focusRowPrefix = 'focus_row:';

  /// Copies each focus row into [target] once and returns how many were new.
  ///
  /// The source rows stay: the focus screen and the dashboard read them. The
  /// marker per row keeps a session the student deleted from its history from
  /// coming back on the next start.
  static Future<int> _copyFocusRows(
    Box<String> source,
    Box<Session> target,
    Box<int> versions,
  ) async {
    var copied = 0;
    final done = <String>[];
    for (final key in source.keys) {
      final marker = '$_focusRowPrefix$key';
      if (versions.get(marker) == 1) continue;
      try {
        final row = jsonDecode(source.get(key)!) as Map<String, dynamic>;
        final id = row['id'] as String;
        if (!target.containsKey(id)) {
          await target.put(
            id,
            _focus(row, id, DateTime.parse(row['startTime'] as String)),
          );
          copied++;
        }
        done.add(marker);
      } catch (e) {
        _logger.w('Focus session $key is not in the history yet', e);
      }
    }
    if (done.isEmpty) return copied;
    // Same order as the move below: the session first, its marker second.
    await target.flush();
    await versions.putAll({for (final marker in done) marker: 1});
    // The focus box is capped; markers of pruned rows go with them.
    await versions.deleteAll([
      for (final marker in versions.keys.whereType<String>())
        if (marker.startsWith(_focusRowPrefix) &&
            !source.containsKey(marker.substring(_focusRowPrefix.length)))
          marker,
    ]);
    await versions.flush();
    return copied;
  }

  static Future<SessionMigrationReport> _migrateLegacy(
    Box<int> versions,
    Box<Session> target,
  ) async {
    var moved = 0;
    var skippedInvalid = 0;
    final collisions = <String>[];
    final skippedKeys = <String>[];
    for (final source in [HiveBoxNames.sessions, HiveBoxNames.focusSessions]) {
      final box = await HiveInitializer.box<String>(source);
      final partial = await _move(
        box,
        target,
        focus: source == HiveBoxNames.focusSessions,
      );
      moved += partial.moved;
      skippedInvalid += partial.skippedInvalid;
      collisions.addAll(partial.collisions);
      skippedKeys.addAll(partial.skippedKeys);
    }
    // A row kept because it could not be decoded is not migrated: leaving
    // the flag unset retries it on the next start, so a later, fixed decoder
    // can still rescue it instead of it being stranded forever (#1645).
    // Collisions do not block the flag: the session already exists in the
    // typed box, so nothing is stranded by marking the migration done.
    if (skippedInvalid == 0) {
      await versions.put(flag, 1);
      // put() only hands the frame to the OS: flush so a crash cannot bring
      // back the drained legacy rows while the flag is already on disk (#1384).
      await versions.flush();
    } else {
      _logger.w(
        'Session migration incomplete; retrying on next start: $skippedKeys',
      );
    }
    if (collisions.isNotEmpty) {
      _logger.w(
        'Session migration collisions: ${collisions.length} '
        'key(s) already present [${collisions.join(', ')}]; '
        'existing records preserved, sources retained for review',
      );
    }
    if (skippedInvalid > 0) {
      _logger.w(
        'Kept $skippedInvalid invalid session row(s): $skippedKeys',
      );
    }
    return SessionMigrationReport(
      moved: moved,
      skippedInvalid: skippedInvalid,
      collisions: List.unmodifiable(collisions),
      skippedKeys: List.unmodifiable(skippedKeys),
    );
  }

  /// Moves one legacy [source] box's rows into [target].
  ///
  /// Exposed for tests that need to observe the flush-before-delete ordering
  /// with box spies (#1384); production goes through [migrateIfNeeded].
  @visibleForTesting
  static Future<Result<void>> moveLegacyRows(
    Box<String> source,
    Box<Session> target, {
    bool focus = true,
  }) async {
    final result = await Result.capture(
      () => _move(source, target, focus: focus),
      context: 'move legacy sessions',
    );
    return result.map<void>((_) {});
  }

  static Future<SessionMigrationReport> _move(
    Box<String> source,
    Box<Session> target, {
    required bool focus,
  }) async {
    var moved = 0;
    var skippedInvalid = 0;
    final collisions = <String>[];
    final skippedKeys = <String>[];
    // Source rows are deleted only after the target box is flushed: Hive's
    // put() just hands the frame to the OS, so deleting first could lose a
    // session permanently if the process dies before writeback (#1384).
    final migratedKeys = <dynamic>[];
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
          skippedInvalid++;
          skippedKeys.add('$key');
          continue;
        }
        final row = jsonDecode(raw) as Map<String, dynamic>;
        final id = row['id'];
        final start = row['startTime'];
        if (id is! String ||
            id.trim().isEmpty ||
            start is! String ||
            DateTime.tryParse(start) == null) {
          _logger.w(
            'Skipping invalid legacy session row $key: missing id/startTime',
          );
          skippedInvalid++;
          skippedKeys.add('$key');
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
        _logger.w('Skipping invalid legacy session $key', e);
        skippedInvalid++;
        skippedKeys.add('$key');
        continue;
      }
      // Never discard an existing ID collision or swallow a storage error.
      if (target.containsKey(session.id)) {
        _logger.w(
          'Session migration collision: ${session.id} already present; '
          'preserving target and retaining source $key',
        );
        collisions.add(session.id);
        continue;
      }
      await target.put(session.id, session);
      moved++;
      if (!keepDetails) migratedKeys.add(key);
    }
    await target.flush();
    for (final key in migratedKeys) {
      await source.delete(key);
    }
    // Flushed before the one-shot flag is: otherwise a crash could keep the
    // flag and bring the drained rows back for good (#3935). The caller logs
    // the invalid rows and collisions from the report this returns.
    await source.flush();
    return SessionMigrationReport(
      moved: moved,
      skippedInvalid: skippedInvalid,
      collisions: List.unmodifiable(collisions),
      skippedKeys: List.unmodifiable(skippedKeys),
    );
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
    // `FocusSession.toJson` writes `subjectIds` (a list) and
    // `durationMinutes`; older rows wrote a single `subjectId` and
    // `actualDurationSeconds`. Keep the legacy keys as fallbacks so
    // neither format loses attribution or duration (#2411).
    final subjectIds = row['subjectIds'] is List
        ? (row['subjectIds'] as List).whereType<String>().toList()
        : const <String>[];
    final legacySubjectId = row['subjectId'];
    final subjectId = legacySubjectId is String
        ? legacySubjectId
        : (subjectIds.isNotEmpty ? subjectIds.first : null);
    final breakdown = row['topicBreakdown'];
    final topicId = breakdown is Map && breakdown.isNotEmpty
        ? breakdown.keys.first.toString()
        : null;
    final seconds = row['actualDurationSeconds'];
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
      actualDurationMs: seconds is int && seconds >= 0
          ? seconds * msPerSecond
          : minutes is int && minutes >= 0
          ? minutes * msPerMinute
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
