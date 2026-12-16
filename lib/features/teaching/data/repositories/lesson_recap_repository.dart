import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class LessonRecapRepository extends Repository<LessonRecapModel> {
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
    final allResult = await getAll();
    // A failed read is not "no recap": propagating it keeps callers from
    // regenerating a recap that may already exist on disk.
    if (allResult.isFailure) return Result.failure(allResult.error);
    for (final recap in allResult.data ?? const <LessonRecapModel>[]) {
      if (recap.sessionId == sessionId) return Result.success(recap);
    }
    return Result.success(null);
  }

  Future<Result<LessonRecapModel?>> getByLesson(String lessonId) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.failure(allResult.error);
    for (final recap in allResult.data ?? const <LessonRecapModel>[]) {
      if (recap.lessonId == lessonId) return Result.success(recap);
    }
    return Result.success(null);
  }

  Future<Result<List<LessonRecapModel>>> getStudentRecaps(
      String studentId) async {
    final allResult = await getAll();
    if (allResult.isFailure) return Result.failure(allResult.error);
    final matching = (allResult.data ?? const <LessonRecapModel>[])
        .where((r) => r.studentId == studentId)
        .toList();
    matching.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
    return Result.success(matching);
  }

  Future<Result<void>> deleteForSession(String sessionId) async {
    return Result.capture(() async {
      final existing = await getBySession(sessionId);
      if (existing.data != null) {
        await delete(existing.data!.id);
      }
    }, context: 'deleteForSession');
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }
}
