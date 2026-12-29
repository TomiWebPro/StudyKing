import 'dart:convert';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/constants/spaced_repetition_config.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_review_state_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

/// Reviews one student's flashcards.
///
/// A review is always attributed to a real student: there is no anonymous
/// bucket. Card content stays shared; only the per-student
/// [FlashcardReviewState] records change, so one student's grade can never
/// move another student's due date (#1666).
class FlashcardReviewService {
  static final Logger _logger = const Logger('FlashcardReviewService');
  final FlashcardRepository _flashcardRepository;
  final FlashcardReviewStateRepository _reviewStateRepository;
  final SpacedRepetitionEngine _srEngine;

  /// SR configuration injected from the typed settings state (see
  /// [SpacedRepetitionService] for the rationale).
  final int Function() _dailyReviewLimit;
  final int Function() _minIntervalDays;
  final int Function() _maxIntervalDays;
  final double Function() _minEaseFactor;

  /// Student whose review state is read/written. Never empty: callers must
  /// resolve the id first (see `studentIdValueProvider`).
  final String _studentId;

  FlashcardReviewService({
    required FlashcardRepository flashcardRepository,
    required FlashcardReviewStateRepository reviewStateRepository,
    SpacedRepetitionEngine? srEngine,
    int Function()? dailyReviewLimit,
    int Function()? minIntervalDays,
    int Function()? maxIntervalDays,
    double Function()? minEaseFactor,
    required String studentId,
  }) : _flashcardRepository = flashcardRepository,
       _reviewStateRepository = reviewStateRepository,
       _srEngine = srEngine ?? SpacedRepetitionEngine(),
       _dailyReviewLimit =
           dailyReviewLimit ?? (() => SrConfig.defaultDailyReviewLimit),
       _minIntervalDays =
           minIntervalDays ?? (() => SrConfig.defaultMinIntervalDays),
       _maxIntervalDays =
           maxIntervalDays ?? (() => SrConfig.defaultMaxIntervalDays),
       _minEaseFactor =
           minEaseFactor ?? (() => SrConfig.defaultMinEaseFactor),
       _studentId = studentId {
    assert(
      studentId.isNotEmpty,
      'A flashcard review must be attributed to a student',
    );
  }

  Future<Result<List<Flashcard>>> getDueFlashcards({
    String? subjectId,
    String? topicId,
    DateTime? asOf,
  }) async {
    final result = await _flashcardRepository.getDueForReview(
      studentId: _studentId,
      subjectId: subjectId,
      topicId: topicId,
      asOf: asOf,
    );
    if (result.isFailure) return result;
    // The SR settings tile caps how many due cards surface per day
    // (0 = unlimited). The repository list is already sorted
    // most-overdue first, so the cap keeps the most urgent cards.
    final due = result.data ?? const <Flashcard>[];
    final limit = _dailyReviewLimit();
    if (limit > 0 && due.length > limit) {
      return Result.success(due.sublist(0, limit));
    }
    return result;
  }

  Future<Result<void>> recordReview({
    required String flashcardId,
    required int grade,
  }) async {
    try {
      final getResult = await _flashcardRepository.get(flashcardId);
      if (getResult.isFailure) {
        _logger.w(
          'Failed to load flashcard $flashcardId for review',
          getResult.error,
        );
        return Result.failure(getResult.error ?? 'Flashcard not found');
      }
      if (getResult.data == null) {
        return Result.failure('Flashcard not found');
      }

      final stateResult = await _reviewStateRepository.getState(
        _studentId,
        flashcardId,
      );
      if (stateResult.isFailure) {
        _logger.w(
          'Failed to load review state for $flashcardId',
          stateResult.error,
        );
        return Result.failure(
          stateResult.error ?? 'Failed to load review state',
        );
      }
      final state = stateResult.data;
      final srData = _deserializeSrData(state, flashcardId);
      final srResult = _srEngine.scheduleReview(
        questionId: flashcardId,
        grade: grade,
        currentData: srData,
        minInterval: Duration(days: _minIntervalDays()),
        maxInterval: Duration(days: _maxIntervalDays()),
        minEaseFactor: _minEaseFactor(),
      );

      final updatedState = FlashcardReviewState(
        studentId: _studentId,
        cardId: flashcardId,
        nextReview: srResult.nextReview,
        srDataJson: _serializeSrData(srResult.updatedData),
        mastery: _gradeToMastery(grade),
        updatedAt: DateTime.now(),
      );

      final saveResult = await _reviewStateRepository.saveState(updatedState);
      if (saveResult.isFailure) {
        _logger.w(
          'Failed to persist flashcard review for $flashcardId: ${saveResult.error}',
        );
        return Result.failure(
          saveResult.error ?? 'Failed to save flashcard review',
        );
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to record flashcard review', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getDueCount({String? subjectId, String? topicId}) async {
    final result = await getDueFlashcards(
      subjectId: subjectId,
      topicId: topicId,
    );
    return result.map((list) => list.length);
  }

  double _gradeToMastery(int grade) {
    if (grade >= 5) return 1.0;
    if (grade >= 4) return 0.85;
    if (grade >= 3) return 0.65;
    if (grade >= 2) return 0.4;
    if (grade >= 1) return 0.2;
    return 0.0;
  }

  QuestionSRData _deserializeSrData(
    FlashcardReviewState? state,
    String cardId,
  ) {
    final json = state?.srDataJson;
    if (json == null || json.isEmpty) {
      // Cards reviewed before srDataJson was persisted still carry their
      // SM-2 schedule in nextReview/updatedAt/mastery. Seeding from that state
      // keeps the card's interval instead of restarting it at the 1-day
      // interval on its first review after the upgrade.
      final legacyNextReview = state?.nextReview;
      if (legacyNextReview != null) {
        return _srEngine
            .migrateFromLegacy(
              questionId: cardId,
              legacyNextReview: legacyNextReview,
              legacyLastReview: state!.updatedAt,
              totalAttempts: 0,
              accuracy: state.mastery,
            )
            .updatedData;
      }
      return const QuestionSRData();
    }
    try {
      final map = jsonDecode(json) as Map<String, dynamic>;
      // QuestionSRData.fromJson round-trips the review log, so flashcard
      // reviews stay visible to log-dependent scheduling helpers.
      return QuestionSRData.fromJson(map);
    } catch (e) {
      _logger.w('Error deserializing flashcard SR data', e);
      return const QuestionSRData();
    }
  }

  String _serializeSrData(QuestionSRData data) => jsonEncode(data.toJson());
}
