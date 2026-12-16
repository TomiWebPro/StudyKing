import 'dart:convert';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

/// SM-2 review loop for flashcards.
///
/// A review is not just a card write: it is a study activity. Every graded
/// card is persisted on the card, recorded as a topic-level mastery attempt
/// (so weak-area targeting and readiness see it) and saved as a study
/// session (so study time and streaks include it). Mastery and session
/// writes are best-effort: the card schedule is the primary write and a
/// retry must never advance SM-2 twice.
class FlashcardReviewService {
  static final Logger _logger = const Logger('FlashcardReviewService');
  final FlashcardRepository _flashcardRepository;
  final SpacedRepetitionEngine _srEngine;
  final MasteryGraphService _masteryService;
  final SessionRepository _sessionRepository;
  final StudentIdService _studentIdService;
  final Clock _clock;

  FlashcardReviewService({
    required FlashcardRepository flashcardRepository,
    required SpacedRepetitionEngine srEngine,
    required MasteryGraphService masteryService,
    required SessionRepository sessionRepository,
    required StudentIdService studentIdService,
    Clock? clock,
  }) : _flashcardRepository = flashcardRepository,
       _srEngine = srEngine,
       _masteryService = masteryService,
       _sessionRepository = sessionRepository,
       _studentIdService = studentIdService,
       _clock = clock ?? SystemClock();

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

      return Result.success(due);
    } catch (e) {
      _logger.w('Failed to get due flashcards', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> recordReview({
    required String flashcardId,
    required int grade,
    int timeSpentMs = 0,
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

      final now = _clock.now();
      final srData = _deserializeSrData(flashcard.srDataJson);
      final srResult = _srEngine.scheduleReview(
        questionId: flashcardId,
        grade: grade,
        currentData: srData,
        now: now,
      );

      final updated = flashcard.copyWith(
        nextReview: srResult.nextReview,
        srDataJson: _serializeSrData(srResult.updatedData),
        updatedAt: now,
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

      // The card schedule is persisted: from here on the review is done and
      // a failure in the tracking writes must not fail it, otherwise the
      // retry would advance SM-2 a second time. Each failure is logged.
      await _recordMastery(
        flashcard,
        grade: grade,
        timeSpentMs: timeSpentMs,
        now: now,
      );
      await _recordSession(
        flashcard,
        grade: grade,
        timeSpentMs: timeSpentMs,
        now: now,
      );
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to record flashcard review', e);
      return Result.failure(e.toString());
    }
  }

  /// Feeds the review into the same topic-mastery graph the practice loop
  /// uses, so flashcard recall influences weak areas, readiness and the
  /// mentor's recommendations instead of dying on the card row.
  Future<void> _recordMastery(
    Flashcard flashcard, {
    required int grade,
    required int timeSpentMs,
    required DateTime now,
  }) async {
    final studentId = _studentIdService.getStudentId().data;
    if (studentId == null || studentId.isEmpty) {
      _logger.w(
        'No student id: skipping mastery write for flashcard ${flashcard.id}',
      );
      return;
    }
    final result = await _masteryService.recordTopicAttempt(
      studentId: studentId,
      topicId: flashcard.topicId,
      subjectId: flashcard.subjectId,
      isCorrect: grade >= 3,
      // The recall grade is the confidence signal (SM-2 grades 0-5, the
      // mastery model expects 1-5).
      confidence: grade.clamp(1, 5),
      timeSpentMs: timeSpentMs,
    );
    if (result.isFailure) {
      _logger.w(
        'Failed to record mastery for flashcard review ${flashcard.id}',
        result.error,
      );
    }
  }

  /// Persists the review as a study session so study time, streaks and
  /// session history include flashcard recall.
  Future<void> _recordSession(
    Flashcard flashcard, {
    required int grade,
    required int timeSpentMs,
    required DateTime now,
  }) async {
    final studentId = _studentIdService.getStudentId().data;
    if (studentId == null || studentId.isEmpty) {
      _logger.w(
        'No student id: skipping session write for flashcard ${flashcard.id}',
      );
      return;
    }
    final startTime = now.subtract(Duration(milliseconds: timeSpentMs));
    final session = Session(
      id: 'flashcard_${flashcard.id}_${now.millisecondsSinceEpoch}',
      studentId: studentId,
      subjectId: flashcard.subjectId,
      topicId: flashcard.topicId,
      type: SessionType.practice,
      startTime: startTime,
      endTime: now,
      actualDurationMs: timeSpentMs,
      questionsAnswered: 1,
      correctAnswers: grade >= 3 ? 1 : 0,
      completed: true,
      status: SessionStatus.completed,
    );
    final result = await _sessionRepository.save(session.id, session);
    if (result.isFailure) {
      _logger.w(
        'Failed to save study session for flashcard review ${flashcard.id}',
        result.error,
      );
    }
  }

  Future<Result<int>> getDueCount({String? subjectId, String? topicId}) async {
    final result = await getDueFlashcards(
      subjectId: subjectId,
      topicId: topicId,
    );
    return result.map((list) => list.length);
  }

  QuestionSRData _deserializeSrData(String? json) {
    if (json == null || json.isEmpty) return const QuestionSRData();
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
