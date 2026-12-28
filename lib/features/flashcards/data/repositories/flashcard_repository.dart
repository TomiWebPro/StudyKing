import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';

class FlashcardRepository extends Repository<Flashcard> {
  static final Logger _logger = const Logger('FlashcardRepository');

  /// The per-student state this repository's due queries judge against, so
  /// there is exactly one due-date source shared with
  /// [FlashcardReviewService] (#1666).
  final FlashcardReviewStateRepository _reviewStates;

  FlashcardRepository({FlashcardReviewStateRepository? reviewStateRepository})
    : _reviewStates =
          reviewStateRepository ?? FlashcardReviewStateRepository(),
      super(boxName: HiveBoxNames.flashcards);

  Future<Result<void>> init() async {
    final result = await openBox(HiveBoxNames.flashcards);
    if (result.isFailure) {
      _logger.w('Failed to initialize flashcards box', result.error);
    }
    return result;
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

  /// Deletes every flashcard generated from [sourceId] and returns how many
  /// were removed (#1201): generated cards must not outlive their source.
  Future<Result<int>> deleteBySource(String sourceId) =>
      _deleteWhere((f) => f.sourceId == sourceId, 'source $sourceId');

  /// Deletes every flashcard attached to [topicId] and returns how many were
  /// removed (#1201).
  Future<Result<int>> deleteByTopic(String topicId) =>
      _deleteWhere((f) => f.topicId == topicId, 'topic $topicId');

  Future<Result<int>> _deleteWhere(
    bool Function(Flashcard) matches,
    String label,
  ) async {
    try {
      final box = this.box;
      final keys = box.keys.where((key) {
        final card = box.get(key);
        return card != null && matches(card);
      }).toList();
      for (final key in keys) {
        await box.delete(key);
      }
      _logger.d('Deleted ${keys.length} flashcards for $label');
      return Result.success(keys.length);
    } catch (e) {
      _logger.w('Failed to delete flashcards for $label', e);
      return Result.failure(e.toString());
    }
  }

  /// Cards due for [studentId], optionally scoped to a subject/topic and
  /// sorted most-overdue first.
  ///
  /// The per-student state is the only schedule source: a card with no
  /// record for this student has never been reviewed by them and is due.
  Future<Result<List<Flashcard>>> getDueForReview({
    required String studentId,
    String? subjectId,
    String? topicId,
    DateTime? asOf,
  }) async {
    final reviewDate = asOf ?? DateTime.now();
    final allResult = await getAll();
    // A failed read must not masquerade as "no cards due": a closed or
    // corrupt box is indistinguishable from an empty deck otherwise.
    if (allResult.isFailure) {
      _logger.w('Failed to load flashcards for due review: ${allResult.error}');
      return Result.failure(allResult.error ?? 'Failed to load flashcards');
    }
    final statesResult = await _reviewStates.getAllForStudent(studentId);
    if (statesResult.isFailure) {
      _logger.w(
        'Failed to load review states for due review: ${statesResult.error}',
      );
      return Result.failure(
        statesResult.error ?? 'Failed to load review states',
      );
    }
    final states =
        statesResult.data ?? const <String, FlashcardReviewState>{};
    final all = allResult.data ?? const <Flashcard>[];
    final due = all.where((f) {
      if (subjectId != null && f.subjectId != subjectId) return false;
      if (topicId != null && f.topicId != topicId) return false;
      final nextReview = states[f.id]?.nextReview;
      return nextReview == null || nextReview.isBefore(reviewDate);
    }).toList()
      ..sort(
        (a, b) => (states[a.id]?.nextReview ?? DateTime(0)).compareTo(
          states[b.id]?.nextReview ?? DateTime(0),
        ),
      );
    return Result.success(due);
  }

  Future<Result<int>> getDueCount({
    required String studentId,
    String? subjectId,
    DateTime? asOf,
  }) async {
    final result = await getDueForReview(
      studentId: studentId,
      subjectId: subjectId,
      asOf: asOf,
    );
    return result.map((list) => list.length);
  }
}
