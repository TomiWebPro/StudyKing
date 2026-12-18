import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Single source of truth for agent-memory Hive keys.
///
/// Every key is built, parsed and matched here so student identity is never
/// decided by string containment (`contains(studentId)` made clearing `s1`
/// also wipe `s10`, and an empty id match every key — issues #402, #2431).
///
/// Composite keys join segments with `_`, so each student-id segment is
/// escaped (`\` -> `\\`, `_` -> `\_`). An escaped segment never contains a
/// bare `_`, which keeps the key unambiguous: student `a` with fact `b_c` and
/// student `a_b` with fact `c` no longer share one entry.
class AgentMemoryKeySchema {
  AgentMemoryKeySchema._();

  static const String profilePrefix = 'agent_profile_';
  static const String sessionIndexPrefix = 'agent_sessions_';
  static const String factPrefix = 'agent_fact_';
  static const String sessionSummaryPrefix = 'agent_session_';

  static String profile(String studentId) =>
      '$profilePrefix${_escape(studentId)}';

  static String sessionIndex(String studentId) =>
      '$sessionIndexPrefix${_escape(studentId)}';

  static String fact(String studentId, String key) =>
      '$factPrefix${_escape(studentId)}_$key';

  static String sessionSummary(String studentId, String sessionId) =>
      '$sessionSummaryPrefix${_escape(studentId)}_$sessionId';

  /// The student id [boxKey] belongs to, or null when [boxKey] is not an
  /// agent-memory key of a known shape.
  static String? studentIdOf(Object? boxKey) {
    if (boxKey is! String) return null;
    if (boxKey.startsWith(profilePrefix)) {
      return _unescape(boxKey.substring(profilePrefix.length));
    }
    if (boxKey.startsWith(sessionIndexPrefix)) {
      return _unescape(boxKey.substring(sessionIndexPrefix.length));
    }
    for (final prefix in [factPrefix, sessionSummaryPrefix]) {
      if (!boxKey.startsWith(prefix)) continue;
      final rest = boxKey.substring(prefix.length);
      final end = _segmentEnd(rest);
      if (end <= 0) return null;
      return _unescape(rest.substring(0, end));
    }
    return null;
  }

  /// True when [boxKey] is exactly one of [studentId]'s entries.
  ///
  /// An empty id owns nothing: it must never match every key.
  static bool belongsToStudent(Object? boxKey, String studentId) =>
      studentId.isNotEmpty && studentIdOf(boxKey) == studentId;

  /// Rewrites the student-id segment of [boxKey] from [previousId] to
  /// [currentId]; unknown shapes are returned unchanged. Used by backups when
  /// a restore happens on a device with a different student id.
  static String remapStudentId(
    String boxKey, {
    required String previousId,
    required String currentId,
  }) {
    if (previousId.isEmpty) return boxKey;
    final previous = _escape(previousId);
    final current = _escape(currentId);
    if (boxKey == '$profilePrefix$previous') return '$profilePrefix$current';
    if (boxKey == '$sessionIndexPrefix$previous') {
      return '$sessionIndexPrefix$current';
    }
    for (final prefix in [factPrefix, sessionSummaryPrefix]) {
      if (!boxKey.startsWith(prefix)) continue;
      final rest = boxKey.substring(prefix.length);
      final end = _segmentEnd(rest);
      if (end > 0 && rest.substring(0, end) == previous) {
        return '$prefix$current${rest.substring(end)}';
      }
    }
    return boxKey;
  }

  static String _escape(String segment) =>
      segment.replaceAll('\\', '\\\\').replaceAll('_', '\\_');

  static String _unescape(String segment) {
    final buffer = StringBuffer();
    for (var i = 0; i < segment.length; i++) {
      final char = segment[i];
      if (char == '\\' && i + 1 < segment.length) {
        buffer.write(segment[++i]);
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }

  /// Index of the first unescaped `_` in [text], or -1.
  static int _segmentEnd(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text[i] == '\\') {
        i++;
        continue;
      }
      if (text[i] == '_') return i;
    }
    return -1;
  }
}

class AgentMemoryStore {
  static final Logger _logger = const Logger('AgentMemoryStore');

  /// Maximum session summaries kept per student. Older ids are evicted from
  /// the index and their summary is deleted from the box (#2403).
  static const int _maxSessionsPerStudent = 100;

  Box? _box;
  bool _migrated = false;

  /// Trailing write future: serializes read-modify-write sequences (session
  /// index updates, clears) so overlapping stores cannot lose an id
  /// (#1927, #2139).
  Future<void> _writeChain = Future<void>.value();

  /// Whether [init] has opened the backing Hive box.
  ///
  /// Writes before initialization used to vanish silently (`_box?.put` is a
  /// no-op on null). All write methods now fail loudly when this is false.
  bool get isInitialized => _box != null && _box!.isOpen;

  Future<void> init() async {
    _box = await HiveInitializer.box<dynamic>(HiveBoxNames.agentMemory);
    await _migrateFromProfileBox();
  }

  /// One-shot copy of `agent_*` keys from the legacy profile box.
  ///
  /// [_migrated] is only set after a successful pass: when the profile box is
  /// not open yet or a write throws, the next [init] retries instead of the
  /// migration being lost forever (#1422). A key already present in the agent
  /// box is newer and is never overwritten by the stale profile-box value.
  Future<void> _migrateFromProfileBox() async {
    if (_migrated) return;
    final box = _box;
    if (box == null || !box.isOpen) return;
    if (!Hive.isBoxOpen(HiveBoxNames.profile)) return;
    try {
      final profileBox = Hive.box(HiveBoxNames.profile);
      final agentKeys = profileBox.keys.where(
        (k) => k.toString().startsWith('agent_'),
      ).toList();
      if (agentKeys.isEmpty) {
        _migrated = true;
        return;
      }
      var migrated = 0;
      for (final key in agentKeys) {
        final value = profileBox.get(key);
        if (value == null) continue;
        if (box.containsKey(key)) continue;
        await box.put(key, value);
        migrated++;
      }
      for (final key in agentKeys) {
        await profileBox.delete(key);
      }
      _migrated = true;
      _logger.d('Migrated $migrated agent memory keys from profile box');
    } catch (e) {
      _logger.w(
        'Failed to migrate agent memory from profile box; will retry on next init',
        e,
      );
    }
  }

  Future<Result<void>> rememberFact(String studentId, String key, String value) async {
    return _put(AgentMemoryKeySchema.fact(studentId, key), value,
        context: 'rememberFact');
  }

  String? recallFact(String studentId, String key) {
    return _box?.get(AgentMemoryKeySchema.fact(studentId, key)) as String?;
  }

  Future<Result<void>> storeSessionSummary(String studentId, String sessionId, String summary) {
    return _serializedWrite(() async {
      final putResult = await _put(
        AgentMemoryKeySchema.sessionSummary(studentId, sessionId),
        summary,
        context: 'storeSessionSummary',
      );
      if (putResult.isFailure) return putResult;

      final existing = _getSessionList(studentId);
      if (existing.contains(sessionId)) return Result.success(null);

      existing.add(sessionId);
      String? evicted;
      if (existing.length > _maxSessionsPerStudent) {
        evicted = existing.removeAt(0);
      }
      final listResult = await _put(
        AgentMemoryKeySchema.sessionIndex(studentId),
        jsonEncode(existing),
        context: 'storeSessionSummary/index',
      );
      if (listResult.isFailure) return listResult;

      if (evicted != null) {
        // The index no longer references the evicted summary: delete it so
        // the box cannot grow with unreachable blobs (#2403). Cleanup is best
        // effort because the new summary is already stored and indexed.
        final evictResult = await _delete(
          AgentMemoryKeySchema.sessionSummary(studentId, evicted),
          context: 'storeSessionSummary/evict',
        );
        if (evictResult.isFailure) {
          _logger.w(
            'Evicted session summary left orphaned for $studentId/$evicted',
            evictResult.error,
          );
        }
      }
      return Result.success(null);
    });
  }

  String? getSessionSummary(String studentId, String sessionId) {
    return _box?.get(AgentMemoryKeySchema.sessionSummary(studentId, sessionId))
        as String?;
  }

  List<String> getSessionIds(String studentId) {
    return _getSessionList(studentId);
  }

  List<String> _getSessionList(String studentId) {
    final raw = _box?.get(AgentMemoryKeySchema.sessionIndex(studentId)) as String?;
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } catch (e) {
      // Data written by older versions was a comma-joined string; fall back to it
      // so existing installs keep working.
      _logger.w('Agent session list is not JSON; falling back to legacy comma split', e);
    }
    return raw.split(',');
  }

  Future<Result<void>> storeStudentProfile(String studentId, Map<String, dynamic> profile) async {
    return _put(AgentMemoryKeySchema.profile(studentId), jsonEncode(profile),
        context: 'storeStudentProfile');
  }

  Map<String, dynamic>? getStudentProfile(String studentId) {
    final raw = _box?.get(AgentMemoryKeySchema.profile(studentId)) as String?;
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      _logger.w('Failed to decode student profile', e);
      return null;
    }
  }

  Future<Result<void>> clearStudentMemory(String studentId) {
    return _serializedWrite(() async {
      final box = _box;
      if (box == null || !box.isOpen) {
        _logger.w('clearStudentMemory dropped: AgentMemoryStore not initialized');
        return Result.failure('AgentMemoryStore not initialized; call init() first');
      }
      if (studentId.isEmpty) {
        _logger.w('clearStudentMemory skipped: empty student id matches nothing');
        return Result.success(null);
      }
      try {
        final keys = box.keys
            .where((k) => AgentMemoryKeySchema.belongsToStudent(k, studentId))
            .toList();
        for (final key in keys) {
          await box.delete(key);
        }
        return Result.success(null);
      } catch (e) {
        _logger.w('clearStudentMemory failed', e);
        return Result.failure(e.toString());
      }
    });
  }

  /// Runs [action] after every previously scheduled write, keeping the chain
  /// alive even if an action throws (the error still reaches the caller
  /// through the returned future).
  Future<Result<void>> _serializedWrite(Future<Result<void>> Function() action) {
    final next = _writeChain.then((_) => action());
    _writeChain = next.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        _logger.w('Serialized agent memory write failed', error, stack);
      },
    );
    return next;
  }

  /// Shared write path: fails loudly (logged + [Result.failure]) when the
  /// store was never initialized, instead of the previous silent `_box?.put`
  /// no-op that discarded facts, summaries and profiles while reporting
  /// success to callers.
  Future<Result<void>> _put(String key, Object value, {required String context}) async {
    final box = _box;
    if (box == null || !box.isOpen) {
      _logger.w('$context dropped: AgentMemoryStore not initialized');
      return Result.failure('AgentMemoryStore not initialized; call init() first');
    }
    try {
      await box.put(key, value);
      return Result.success(null);
    } catch (e) {
      _logger.w('$context failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> _delete(String key, {required String context}) async {
    final box = _box;
    if (box == null || !box.isOpen) {
      _logger.w('$context dropped: AgentMemoryStore not initialized');
      return Result.failure('AgentMemoryStore not initialized; call init() first');
    }
    try {
      await box.delete(key);
      return Result.success(null);
    } catch (e) {
      _logger.w('$context failed', e);
      return Result.failure(e.toString());
    }
  }
}
