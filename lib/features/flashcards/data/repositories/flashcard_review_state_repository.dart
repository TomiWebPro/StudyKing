import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';

/// Per-student flashcard review state, one typed record per
/// (studentId, cardId) in its own box.
///
/// Card content stays shared in [HiveBoxNames.flashcards]; a review only
/// ever writes here, so one student's grade can never move another student's
/// due date or mastery (#1666). The record's storage key is authoritative:
/// ids embedded in a payload are never trusted over it.
class FlashcardReviewStateRepository
    extends Repository<FlashcardReviewState> {
  static final Logger _logger = const Logger(
    'FlashcardReviewStateRepository',
  );

  FlashcardReviewStateRepository()
    : super(boxName: HiveBoxNames.flashcardReviewStates);

  Future<Result<void>> init() async {
    try {
      await openBox(HiveBoxNames.flashcardReviewStates);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to initialize flashcard review states box', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<FlashcardReviewState?>> getState(
    String studentId,
    String cardId,
  ) => get(FlashcardReviewState.keyFor(studentId, cardId));

  Future<Result<void>> saveState(FlashcardReviewState state) =>
      put(state.storageKey, state);

  /// Every state recorded for [studentId], keyed by card id.
  Future<Result<Map<String, FlashcardReviewState>>> getAllForStudent(
    String studentId,
  ) async {
    try {
      return Result.success({
        for (final state in box.values)
          if (state.studentId == studentId) state.cardId: state,
      });
    } catch (e) {
      _logger.w(
        'Failed to load review states for student '
        '${redactIdentifier(studentId)}',
        e,
      );
      return Result.failure('Failed to load review states: $e');
    }
  }

  /// Moves pre-#1666 review state from [cards] into [states] and clears it.
  ///
  /// * A record in the old per-student map is filed under that map key: the
  ///   key is authoritative, ids embedded in the payload are ignored.
  /// * The card-global fields are attributed to [studentId] (the device's
  ///   current student) only when that student has no record yet; a more
  ///   specific record always wins.
  /// * A card is cleared only when all of its state was stored (or already
  ///   existed): a failed or unparseable record keeps the migration source
  ///   for the next start instead of losing it.
  ///
  /// Returns the number of cards whose legacy state was retired.
  static Future<int> migrateLegacyState({
    required Box<Flashcard> cards,
    required Box<FlashcardReviewState> states,
    required String studentId,
  }) async {
    var migrated = 0;
    for (final key in cards.keys.toList()) {
      final card = cards.get(key);
      if (card == null || !card.hasLegacyReviewState) continue;

      var complete = true;
      final pending = <FlashcardReviewState>[];
      for (final entry in card.reviewStatesByStudent.entries) {
        if (entry.key.isEmpty) {
          // Written under the '' sentinel by an early build: there is no
          // student to attribute it to, so it stays on the card.
          _logger.w(
            'Keeping flashcard ${card.id} legacy state: record without '
            'a student id',
          );
          complete = false;
          continue;
        }
        try {
          pending.add(
            FlashcardReviewState.fromJson(
              entry.value,
              studentId: entry.key,
              cardId: card.id,
              fallbackUpdatedAt: card.updatedAt,
            ),
          );
        } catch (e) {
          _logger.w(
            'Keeping flashcard ${card.id} legacy state for student '
            '${entry.key}: unreadable payload',
            e,
          );
          complete = false;
        }
      }

      final hasCardGlobalState =
          card.nextReview != null ||
          card.srDataJson != null ||
          card.mastery != 0;
      if (hasCardGlobalState) {
        if (studentId.isEmpty) {
          _logger.w(
            'Keeping flashcard ${card.id} legacy state: no current student '
            'id yet',
          );
          complete = false;
        } else if (!card.reviewStatesByStudent.containsKey(studentId)) {
          pending.add(
            FlashcardReviewState(
              studentId: studentId,
              cardId: card.id,
              nextReview: card.nextReview,
              mastery: card.mastery,
              srDataJson: card.srDataJson,
              updatedAt: card.updatedAt,
            ),
          );
        }
      }

      for (final state in pending) {
        if (!states.containsKey(state.storageKey)) {
          await states.put(state.storageKey, state);
        }
      }
      if (complete) {
        await cards.put(key, card.withoutLegacyReviewState());
        migrated++;
      }
    }
    await states.flush();
    await cards.flush();
    return migrated;
  }
}
