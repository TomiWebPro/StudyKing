import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class LessonRecapRepository extends Repository<LessonRecapModel> {
  static final Logger _logger = const Logger('LessonRecapRepository');

  LessonRecapRepository() : super(boxName: HiveBoxNames.lessonRecaps);

  Future<void> init() async {
    await openBox(HiveBoxNames.lessonRecaps);
  }

  Future<Result<void>> create(LessonRecapModel recap) async {
    return super.put(recap.id, recap);
  }

  Future<Result<void>> saveRecap(LessonRecapModel recap) async {
    return create(recap);
  }

  Future<Result<LessonRecapModel?>> getRecap(String id) async {
    return super.get(id);
  }

  Future<Result<LessonRecapModel?>> getBySession(String sessionId) async {
    // #567: a failed box read must not look like "no recap for this session".
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w(
        'Failed to load recaps while looking up session $sessionId',
        allResult.error,
      );
      return Result.failure(allResult.error ?? 'Failed to load recaps');
    }
    final all = allResult.data ?? const <LessonRecapModel>[];
    for (final recap in all) {
      if (recap.sessionId == sessionId) return Result.success(recap);
    }
    return Result.success(null);
  }

  Future<Result<LessonRecapModel?>> getByLesson(String lessonId) async {
    // #567: propagate a failed read instead of returning "not found".
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w(
        'Failed to load recaps while looking up lesson $lessonId',
        allResult.error,
      );
      return Result.failure(allResult.error ?? 'Failed to load recaps');
    }
    final all = allResult.data ?? const <LessonRecapModel>[];
    for (final recap in all) {
      if (recap.lessonId == lessonId) return Result.success(recap);
    }
    return Result.success(null);
  }

  Future<Result<List<LessonRecapModel>>> getStudentRecaps(
      String studentId) async {
    // #567: an outage must not render as "this student has no recaps".
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w(
        'Failed to load recaps while filtering for student $studentId',
        allResult.error,
      );
      return Result.failure(allResult.error ?? 'Failed to load recaps');
    }
    final all = allResult.data ?? const <LessonRecapModel>[];
    final matching = all.where((r) => r.studentId == studentId).toList();
    matching.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    return Result.success(matching);
  }

  Future<Result<void>> deleteForSession(String sessionId) async {
    // #333: a failed lookup is not "nothing to delete", and a failed delete
    // must not be discarded and reported as success.
    final existing = await getBySession(sessionId);
    if (existing.isFailure) {
      _logger.w(
        'Failed to look up recap for session $sessionId before delete',
        existing.error,
      );
      return Result.failure(existing.error ?? 'Failed to look up recap');
    }
    final recap = existing.data;
    if (recap == null) return Result.success(null);
    final deleted = await delete(recap.id);
    if (deleted.isFailure) {
      _logger.w(
        'Failed to delete recap ${recap.id} for session $sessionId',
        deleted.error,
      );
      return Result.failure(deleted.error ?? 'Failed to delete recap');
    }
    return Result.success(null);
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }
}
