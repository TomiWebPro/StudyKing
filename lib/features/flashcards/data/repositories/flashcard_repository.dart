import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';

class FlashcardRepository extends Repository<Flashcard> {
  static final Logger _logger = const Logger('FlashcardRepository');

  FlashcardRepository() : super(boxName: HiveBoxNames.flashcards);

  Future<Result<void>> init() async {
    try {
      await openBox(HiveBoxNames.flashcards);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to initialize flashcards box', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> create(Flashcard flashcard) async {
    return super.put(flashcard.id, flashcard);
  }

  Future<Result<List<Flashcard>>> getBySource(String sourceId) async {
    return Result.captureSync(
      () => filterBy((f) => f.sourceId, sourceId),
      context: 'getBySource',
    );
  }

  Future<Result<List<Flashcard>>> getByTopic(String topicId) async {
    return Result.captureSync(
      () => filterBy((f) => f.topicId, topicId),
      context: 'getByTopic',
    );
  }

  Future<Result<List<Flashcard>>> getBySubject(String subjectId) async {
    return Result.captureSync(
      () => filterBy((f) => f.subjectId, subjectId),
      context: 'getBySubject',
    );
  }

  Future<Result<List<Flashcard>>> getDueForReview({DateTime? asOf}) async {
    final reviewDate = asOf ?? DateTime.now();
    final allResult = await getAll();
    // A failed read must not masquerade as "no cards due": a closed or
    // corrupt box is indistinguishable from an empty deck otherwise.
    if (allResult.isFailure) {
      _logger.w('Failed to load flashcards for due review: ${allResult.error}');
      return Result.failure(allResult.error ?? 'Failed to load flashcards');
    }
    final all = allResult.data ?? const <Flashcard>[];
    return Result.success(
      all.where((f) {
        final nextReview = f.nextReview;
        return nextReview == null || nextReview.isBefore(reviewDate);
      }).toList(),
    );
  }

  Future<Result<int>> getDueCount(String subjectId, {DateTime? asOf}) async {
    return Result.capture(() async {
      final reviewDate = asOf ?? DateTime.now();
      final all = box.values.toList();
      return all.where((f) =>
          f.subjectId == subjectId &&
          (f.nextReview == null || f.nextReview!.isBefore(reviewDate))
      ).length;
    }, context: 'getDueCount');
  }
}
