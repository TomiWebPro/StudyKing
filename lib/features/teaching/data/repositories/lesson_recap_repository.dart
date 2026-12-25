import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/lesson_recap_model.dart';

class LessonRecapRepository extends Repository<LessonRecapModel> {
  static final Logger _logger = const Logger('LessonRecapRepository');

  LessonRecapRepository() : super(boxName: HiveBoxNames.lessonRecaps);

  Future<Result<void>> init() async {
    final result = await Result.capture(
      () => openBox(HiveBoxNames.lessonRecaps),
      context: 'LessonRecapRepository.init',
    );
    if (result.isFailure) {
      _logger.w('Failed to initialize lesson recaps box', result.error);
    }
    return result;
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

  // Newest first; id tie-break keeps selection deterministic when
  // generatedAt values are equal.
  static int _newestFirst(LessonRecapModel a, LessonRecapModel b) {
    final byTime = b.generatedAt.compareTo(a.generatedAt);
    if (byTime != 0) return byTime;
    return b.id.compareTo(a.id);
  }

  Future<Result<LessonRecapModel?>> getBySession(String sessionId) async {
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w('Failed to load lesson recaps: ${allResult.error}');
      return Result.failure(allResult.error ?? 'Failed to load lesson recaps');
    }
    final all = allResult.data ?? [];
    final matching = all.where((r) => r.sessionId == sessionId).toList()
      ..sort(_newestFirst);
    return Result.success(matching.isEmpty ? null : matching.first);
  }

  Future<Result<LessonRecapModel?>> getByLesson(String lessonId) async {
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w('Failed to load lesson recaps: ${allResult.error}');
      return Result.failure(allResult.error ?? 'Failed to load lesson recaps');
    }
    final all = allResult.data ?? [];
    final matching = all.where((r) => r.lessonId == lessonId).toList()
      ..sort(_newestFirst);
    return Result.success(matching.isEmpty ? null : matching.first);
  }

  Future<Result<List<LessonRecapModel>>> getStudentRecaps(
      String studentId) async {
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w('Failed to load lesson recaps: ${allResult.error}');
      return Result.failure(allResult.error ?? 'Failed to load lesson recaps');
    }
    final all = allResult.data ?? [];
    final matching = all.where((r) => r.studentId == studentId).toList()
      ..sort(_newestFirst);
    return Result.success(matching);
  }

  Future<Result<void>> deleteForSession(String sessionId) async {
    final allResult = await getAll();
    if (allResult.isFailure) {
      _logger.w('Failed to load lesson recaps: ${allResult.error}');
      return Result.failure(allResult.error ?? 'Failed to load lesson recaps');
    }
    final all = allResult.data ?? [];
    final matching = all.where((r) => r.sessionId == sessionId).toList();
    for (final recap in matching) {
      final deleteResult = await delete(recap.id);
      if (deleteResult.isFailure) {
        return Result.failure(deleteResult.error);
      }
    }
    return Result.success(null);
  }

  Future<Result<void>> clearAll() async {
    return Result.capture(() async {
      await box.clear();
    }, context: 'clearAll');
  }
}
