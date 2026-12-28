import 'dart:convert';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/constants/spaced_repetition_config.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

class FlashcardReviewService {
  static final Logger _logger = const Logger('FlashcardReviewService');
  final FlashcardRepository _flashcardRepository;
  final SpacedRepetitionEngine _srEngine;

  /// SR configuration injected from the typed settings state (see
  /// [SpacedRepetitionService] for the rationale).
  final int Function() _dailyReviewLimit;
  final int Function() _minIntervalDays;
  final int Function() _maxIntervalDays;
  final double Function() _minEaseFactor;

  FlashcardReviewService({
    required FlashcardRepository flashcardRepository,
    SpacedRepetitionEngine? srEngine,
    int Function()? dailyReviewLimit,
    int Function()? minIntervalDays,
    int Function()? maxIntervalDays,
    double Function()? minEaseFactor,
  }) : _flashcardRepository = flashcardRepository,
       _srEngine = srEngine ?? SpacedRepetitionEngine(),
       _dailyReviewLimit =
           dailyReviewLimit ?? (() => SrConfig.defaultDailyReviewLimit),
       _minIntervalDays =
           minIntervalDays ?? (() => SrConfig.defaultMinIntervalDays),
       _maxIntervalDays =
           maxIntervalDays ?? (() => SrConfig.defaultMaxIntervalDays),
       _minEaseFactor =
           minEaseFactor ?? (() => SrConfig.defaultMinEaseFactor);

  Future<Result<List<Flashcard>>> getDueFlashcards({
    String? subjectId,
    String? topicId,
    DateTime? asOf,
  }) async {
    try {
      final reviewDate = asOf ?? DateTime.now();
      final allResult = await _flashcardRepository.getAll();
      // A failed read must not masquerade as "no cards due": that would show a
      // cheerful empty state while the student's deck is actually unavailable.
      if (allResult.isFailure) {
        _logger.w('Failed to load flashcards for due review', allResult.error);
        return Result.failure(allResult.error ?? 'Failed to load flashcards');
      }
      final all = allResult.data ?? const <Flashcard>[];

      final due = all.where((f) {
        final nextReview = f.nextReview;
        final isDue = nextReview == null || nextReview.isBefore(reviewDate);
        if (subjectId != null && f.subjectId != subjectId) return false;
        if (topicId != null && f.topicId != topicId) return false;
        return isDue;
      }).toList();

      due.sort(
        (a, b) => (a.nextReview ?? DateTime(0)).compareTo(
          b.nextReview ?? DateTime(0),
        ),
      );

      // The SR settings tile caps how many due cards surface per day
      // (0 = unlimited). The list is already sorted most-overdue first,
      // so the cap keeps the most urgent cards.
      final limit = _dailyReviewLimit();
      if (limit > 0 && due.length > limit) {
        return Result.success(due.sublist(0, limit));
      }

      return Result.success(due);
    } catch (e) {
      _logger.w('Failed to get due flashcards', e);
      return Result.failure(e.toString());
    }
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
      final flashcard = getResult.data;
      if (flashcard == null) {
        return Result.failure('Flashcard not found');
      }

      final srData = _deserializeSrData(flashcard);
      final srResult = _srEngine.scheduleReview(
        questionId: flashcardId,
        grade: grade,
        currentData: srData,
        minInterval: Duration(days: _minIntervalDays()),
        maxInterval: Duration(days: _maxIntervalDays()),
        minEaseFactor: _minEaseFactor(),
      );

      final updated = flashcard.copyWith(
        nextReview: srResult.nextReview,
        srDataJson: _serializeSrData(srResult.updatedData),
        mastery: _gradeToMastery(grade),
        updatedAt: DateTime.now(),
      );

      final saveResult = await _flashcardRepository.save(flashcardId, updated);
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

  QuestionSRData _deserializeSrData(Flashcard flashcard) {
    final json = flashcard.srDataJson;
    if (json == null || json.isEmpty) {
      // Cards created before srDataJson was persisted still carry their SM-2
      // schedule in nextReview/updatedAt/mastery. Seeding from that legacy
      // state keeps the card's interval instead of restarting it at the
      // 1-day interval on its first review after the upgrade.
      final legacyNextReview = flashcard.nextReview;
      if (legacyNextReview != null) {
        return _srEngine
            .migrateFromLegacy(
              questionId: flashcard.id,
              legacyNextReview: legacyNextReview,
              legacyLastReview: flashcard.updatedAt,
              totalAttempts: 0,
              accuracy: flashcard.mastery,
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
