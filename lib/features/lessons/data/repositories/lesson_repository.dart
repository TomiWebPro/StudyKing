import 'dart:async';

import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

class LessonRepository extends Repository<Lesson> {
  LessonRepository() : super(boxName: HiveBoxNames.lessons);
  static final Logger _logger = const Logger('LessonRepository');

  /// Per-lesson write chains: `addBlock` is a read-modify-write of the whole
  /// [Lesson], so overlapping appends must be serialized or the later save
  /// overwrites the earlier block list with a stale copy (lost update).
  static final Map<String, Future<void>> _writeChains = {};

  Future<void> init() async {
    await openBox(HiveBoxNames.lessons);
  }

  Future<Result<void>> create(Lesson lesson) async {
    try {
      final saved = await save(lesson.id, lesson);
      return saved;
    } catch (e) {
      _logger.w('Error creating lesson', e);
      return Result.failure(e.toString());
    }
  }

  /// Marks an AI-generated lesson as reviewed ([ValidationStatus.approved]) or
  /// returns it to the review queue ([ValidationStatus.pending]).
  ///
  /// Vision Next-Term §4.3: generated artefacts stay flagged until a
  /// human/validator approves them. This is the only transition path.
  Future<Result<void>> setValidationStatus(
    String lessonId,
    ValidationStatus status,
  ) async {
    try {
      if (!box.isOpen) {
        return Result.failure('Lesson_box_not_open');
      }
      final lesson = box.get(lessonId);
      if (lesson == null) {
        return Result.failure('Lesson_not_found');
      }
      final updated = lesson.copyWith(validationStatus: status);
      return await save(lessonId, updated);
    } catch (e) {
      _logger.w('Error updating validation status for $lessonId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Lesson>>> getBySubject(String subjectId) async {
    try {
      return Result.success(filterBy((l) => l.subjectId, subjectId));
    } catch (e) {
      _logger.w('Error getting lessons by subject', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Lesson>>> getByTopic(String topicId) async {
    try {
      return Result.success(filterBy((l) => l.topicId, topicId));
    } catch (e) {
      _logger.w('Error getting lessons by topic', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Lesson>>> getBySubjectAndTopic(
      String subjectId, String topicId) async {
    try {
      final bySubject = filterBy((l) => l.subjectId, subjectId);
      return Result.success(bySubject.where((l) => l.topicId == topicId).toList());
    } catch (e) {
      _logger.w('Error getting lessons by subject and topic', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> addBlock(LessonBlock block) async {
    final lessonId = block.lessonId;
    final previous = _writeChains[lessonId];
    final completer = Completer<void>();
    _writeChains[lessonId] = completer.future;
    try {
      if (previous != null) await previous;
      final lessonResult = await get(lessonId);
      if (lessonResult.isFailure) {
        return Result.failure(lessonResult.error);
      }
      final lesson = lessonResult.data;
      if (lesson == null) {
        return Result.failure('Lesson_not_found: $lessonId');
      }
      final updated = lesson.copyWith(blocks: [...lesson.blocks, block]);
      return await save(lesson.id, updated);
    } catch (e) {
      _logger.w('Error adding block to lesson', e);
      return Result.failure(e.toString());
    } finally {
      // Always release the next append in the chain, even on failure, and
      // drop the entry once no one is queued behind this write.
      completer.complete();
      if (identical(_writeChains[lessonId], completer.future)) {
        _writeChains.remove(lessonId);
      }
    }
  }

  Future<Result<List<LessonBlock>>> getBlocksForLesson(String lessonId) async {
    try {
      final lessonResult = await get(lessonId);
      if (lessonResult.isFailure) {
        return Result.failure(lessonResult.error);
      }
      final lesson = lessonResult.data;
      if (lesson == null) {
        return Result.success([]);
      }
      return Result.success(lesson.blocks);
    } catch (e) {
      _logger.w('Error getting blocks for lesson', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<LessonBlock>>> getBlocksBySubject(String subjectId) async {
    try {
      final lessonsResult = await getAll();
      if (lessonsResult.isFailure) {
        return Result.failure(lessonsResult.error);
      }
      final lessons = lessonsResult.data ?? [];
      final blocks = lessons
          .expand((l) => l.blocks)
          .where((b) => b.subjectId == subjectId)
          .toList();
      return Result.success(blocks);
    } catch (e) {
      _logger.w('Error getting blocks by subject', e);
      return Result.failure(e.toString());
    }
  }
}
