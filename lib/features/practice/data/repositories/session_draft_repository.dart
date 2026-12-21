import 'package:hive_flutter/hive_flutter.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/hive_initializer.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';

/// Persists in-progress practice/exam sessions so process death never
/// silently drops a study period (#3437, #3482).
///
/// Entries are plain maps in a dynamic Hive box, keyed by draft id: saving
/// the same session twice overwrites its row instead of appending a
/// duplicate. Drafts are transient by nature, so the box is part of the
/// study data cleared on a data reset but not of a backup.
class SessionDraftRepository {
  static final Logger _logger = const Logger('SessionDraftRepository');
  Box<dynamic>? _box;

  bool get isOpen => _box?.isOpen == true;

  /// Replaces the Hive box used by this repository.
  ///
  /// Only for tests that need a box without the encrypted app startup;
  /// production boxes come from [init].
  @visibleForTesting
  void attachBox(Box<dynamic> box) {
    _box = box;
  }

  Future<Result<void>> init() async {
    try {
      _box = await HiveInitializer.box<dynamic>(HiveBoxNames.sessionDrafts);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to open the session drafts box', e);
      return Result.failure(e.toString());
    }
  }

  Result<Box<dynamic>> _requireBox() {
    final box = _box;
    if (box == null || !box.isOpen) {
      return Result.failure('SessionDraftRepository: box is not open');
    }
    return Result.success(box);
  }

  Future<Result<void>> save(SessionDraft draft) async {
    try {
      final boxResult = _requireBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      await boxResult.data!.put(draft.id, draft.toJson());
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save session draft ${draft.id}', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<SessionDraft?>> get(String id) async {
    try {
      final boxResult = _requireBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      final raw = boxResult.data!.get(id);
      if (raw is! Map) return Result.success(null);
      return Result.success(SessionDraft.fromJson(raw));
    } catch (e) {
      _logger.w('Failed to read session draft $id', e);
      return Result.failure(e.toString());
    }
  }

  /// Drafts of one student, newest first, optionally narrowed to a session
  /// [kind] and [subjectId] so a practice screen only offers its own.
  Future<Result<List<SessionDraft>>> getForStudent(
    String studentId, {
    SessionDraftKind? kind,
    String? subjectId,
  }) async {
    try {
      final boxResult = _requireBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      final drafts = <SessionDraft>[];
      for (final raw in boxResult.data!.values) {
        if (raw is! Map) continue;
        final draft = SessionDraft.fromJson(raw);
        if (draft == null) {
          _logger.w('Skipping unreadable session draft entry');
          continue;
        }
        if (draft.studentId != studentId) continue;
        if (kind != null && draft.kind != kind) continue;
        if (subjectId != null && draft.subjectId != subjectId) continue;
        drafts.add(draft);
      }
      drafts.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return Result.success(drafts);
    } catch (e) {
      _logger.w('Failed to list session drafts for $studentId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> delete(String id) async {
    try {
      final boxResult = _requireBox();
      if (boxResult.isFailure) return Result.failure(boxResult.error);
      await boxResult.data!.delete(id);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to delete session draft $id', e);
      return Result.failure(e.toString());
    }
  }
}
