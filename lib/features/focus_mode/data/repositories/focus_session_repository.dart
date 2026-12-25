import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/focus_mode/data/models/focus_session_model.dart';

class FocusSessionRepository {
  FocusSessionRepository({this.maxSessionsPerStudent = 500});

  /// Retention cap: the newest N sessions per student are kept; older ones
  /// are pruned on save so the box (and every backup containing it) stays
  /// bounded. Set to 0 or less to disable pruning.
  final int maxSessionsPerStudent;

  static final Logger _logger = const Logger('FocusSessionRepository');
  Box<String>? _box;

  Future<Result<void>> init() async {
    return Result.capture(() async {
      _box = await HiveInitializer.box<String>(HiveBoxNames.focusSessions);
    }, context: 'FocusSessionRepository.init');
  }

  Box<String> get _ensureBox {
    if (_box == null) {
      throw StateError('FocusSessionRepository not initialized. Call init() first.');
    }
    return _box!;
  }

  Future<Result<void>> save(FocusSession session) async {
    try {
      final box = _ensureBox;
      final json = jsonEncode(session.toJson());
      await box.put(session.id, json);
      try {
        await _prune(box, session.studentId);
      } catch (e) {
        // The session itself is persisted; a failed prune must not turn the
        // save into a failure (the next save retries the prune).
        _logger.w('Failed to prune focus sessions for ${session.studentId}: $e');
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save FocusSession: $e');
      return Result.failure('FocusSessionRepository.save: $e');
    }
  }

  /// Deletes the oldest sessions of [studentId] beyond [maxSessionsPerStudent].
  ///
  /// Entries that cannot be decoded are left untouched: their student is
  /// unknown, so pruning them could delete another student's history.
  Future<void> _prune(Box<String> box, String studentId) async {
    if (maxSessionsPerStudent <= 0) return;
    final mine = <MapEntry<String, DateTime>>[];
    for (final entry in box.toMap().entries) {
      try {
        final decoded = jsonDecode(entry.value) as Map<String, dynamic>;
        final session = FocusSession.fromJson(decoded);
        if (session.studentId == studentId) {
          mine.add(MapEntry(entry.key.toString(), session.startTime));
        }
      } catch (e) {
        _logger.w(
          'Skipping undecodable focus session ${entry.key} while pruning: $e',
        );
      }
    }
    if (mine.length <= maxSessionsPerStudent) return;
    mine.sort((a, b) => b.value.compareTo(a.value));
    for (final stale in mine.skip(maxSessionsPerStudent)) {
      await box.delete(stale.key);
    }
  }

  Future<Result<FocusSession?>> get(String key) async {
    try {
      final json = _ensureBox.get(key);
      if (json == null) return Result.success(null);
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      return Result.success(FocusSession.fromJson(decoded));
    } catch (e) {
      _logger.w('Failed to get FocusSession: $e');
      return Result.failure('FocusSessionRepository.get: $e');
    }
  }

  /// Decodes every stored session, newest first.
  ///
  /// Undecodable entries are skipped but not hidden: their Hive keys are
  /// returned in [PartialResult.failedKeys] so callers can tell a partial
  /// read from an empty one.
  Future<Result<PartialResult<List<FocusSession>>>> getAll() async {
    try {
      final sessions = <FocusSession>[];
      final failedKeys = <String>[];
      for (final entry in _ensureBox.toMap().entries) {
        try {
          final decoded = jsonDecode(entry.value) as Map<String, dynamic>;
          sessions.add(FocusSession.fromJson(decoded));
        } catch (e) {
          failedKeys.add(entry.key.toString());
          _logger.w('Failed to decode focus session ${entry.key}: $e');
        }
      }
      sessions.sort((a, b) => b.startTime.compareTo(a.startTime));
      return Result.success(
        PartialResult(sessions, failedKeys: failedKeys),
      );
    } catch (e) {
      _logger.w('Failed to get all FocusSessions: $e');
      return Result.failure('FocusSessionRepository.getAll: $e');
    }
  }

  void attachBox(Box<String> box) {
    _box = box;
  }

  /// Returns the student's latest readable session.
  ///
  /// [PartialResult.failedKeys] is non-empty when some stored sessions could
  /// not be decoded: the returned session is then the latest *readable* one,
  /// not necessarily the latest overall. In particular, `data == null` with
  /// failed keys means "the newest session may be unreadable", which is
  /// different from having no sessions at all ("data == null, no failures").
  Future<Result<PartialResult<FocusSession?>>> getLatest(
    String studentId,
  ) async {
    try {
      final all = await getAll();
      if (all.isFailure) return Result.failure(all.error);
      final partial = all.data!;
      // getAll() is sorted newest-first, so the first match for this
      // student is that student's latest readable session.
      final sessions = partial.data.where((s) => s.studentId == studentId);
      return Result.success(
        PartialResult(
          sessions.isNotEmpty ? sessions.first : null,
          failedKeys: partial.failedKeys,
        ),
      );
    } catch (e) {
      _logger.w('Failed to get latest FocusSession: $e');
      return Result.failure('FocusSessionRepository.getLatest: $e');
    }
  }
}
