import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:convert';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class AgentMemoryStore {
  static final Logger _logger = const Logger('AgentMemoryStore');
  Box? _box;
  bool _migrated = false;

  /// Whether [init] has opened the backing Hive box.
  ///
  /// Writes before initialization used to vanish silently (`_box?.put` is a
  /// no-op on null). All write methods now fail loudly when this is false.
  bool get isInitialized => _box != null && _box!.isOpen;

  Future<void> init() async {
    _box = await HiveInitializer.box<dynamic>(HiveBoxNames.agentMemory);
    await _migrateFromProfileBox();
  }

  Future<void> _migrateFromProfileBox() async {
    if (_migrated) return;
    _migrated = true;
    try {
      if (!Hive.isBoxOpen(HiveBoxNames.profile)) return;
      final profileBox = Hive.box(HiveBoxNames.profile);
      final agentKeys = profileBox.keys.where(
        (k) => k.toString().startsWith('agent_'),
      ).toList();
      if (agentKeys.isEmpty) return;
      for (final key in agentKeys) {
        final value = profileBox.get(key);
        if (value != null) {
          await _box?.put(key, value);
        }
      }
      for (final key in agentKeys) {
        await profileBox.delete(key);
      }
      _logger.d('Migrated ${agentKeys.length} agent memory keys from profile box');
    } catch (e) {
      _logger.w('Failed to migrate agent memory from profile box', e);
    }
  }

  Future<Result<void>> rememberFact(String studentId, String key, String value) async {
    final storeKey = 'agent_fact_${studentId}_$key';
    return _put(storeKey, value, context: 'rememberFact');
  }

  String? recallFact(String studentId, String key) {
    final storeKey = 'agent_fact_${studentId}_$key';
    return _box?.get(storeKey) as String?;
  }

  Future<Result<void>> storeSessionSummary(String studentId, String sessionId, String summary) async {
    final storeKey = 'agent_session_${studentId}_$sessionId';
    final putResult = await _put(storeKey, summary, context: 'storeSessionSummary');
    if (putResult.isFailure) return putResult;

    final listKey = 'agent_sessions_$studentId';
    final existing = _getSessionList(studentId);
    if (!existing.contains(sessionId)) {
      existing.add(sessionId);
      if (existing.length > 100) {
        existing.removeAt(0);
      }
      return _put(listKey, jsonEncode(existing), context: 'storeSessionSummary/list');
    }
    return Result.success(null);
  }

  String? getSessionSummary(String studentId, String sessionId) {
    final storeKey = 'agent_session_${studentId}_$sessionId';
    return _box?.get(storeKey) as String?;
  }

  List<String> getSessionIds(String studentId) {
    return _getSessionList(studentId);
  }

  List<String> _getSessionList(String studentId) {
    final listKey = 'agent_sessions_$studentId';
    final raw = _box?.get(listKey) as String?;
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
    final storeKey = 'agent_profile_$studentId';
    return _put(storeKey, jsonEncode(profile), context: 'storeStudentProfile');
  }

  Map<String, dynamic>? getStudentProfile(String studentId) {
    final storeKey = 'agent_profile_$studentId';
    final raw = _box?.get(storeKey) as String?;
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      _logger.w('Failed to decode student profile', e);
      return null;
    }
  }

  Future<Result<void>> clearStudentMemory(String studentId) async {
    final box = _box;
    if (box == null || !box.isOpen) {
      _logger.w('clearStudentMemory dropped: AgentMemoryStore not initialized');
      return Result.failure('AgentMemoryStore not initialized; call init() first');
    }
    try {
      final keys = box.keys.where((k) => k.toString().contains(studentId)).toList();
      for (final key in keys) {
        await box.delete(key);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('clearStudentMemory failed', e);
      return Result.failure(e.toString());
    }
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
}
