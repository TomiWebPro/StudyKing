import 'package:uuid/uuid.dart';
import '../../../core/data/models/session_model.dart';
import '../../../core/data/repositories/session_repository.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/mastery_graph_service.dart';
import '../../../core/services/plan_adherence_orchestrator.dart';
import '../../../core/utils/clock.dart';
import '../../../core/utils/logger.dart';
import '../data/models/lesson_model.dart';

/// One answered interactive lesson block (quiz or exercise).
class LessonStudyOutcome {
  final String blockId;

  /// `null` when the answer could not be graded (e.g. a free-text exercise
  /// without an answer key): it still counts as an answered question, but it
  /// must not move mastery either way.
  final bool? isCorrect;

  const LessonStudyOutcome({required this.blockId, required this.isCorrect});
}

/// Records lesson study on the same canonical paths the tutor session uses:
/// a [Session] row through [SessionRepository], per-answer mastery through
/// [MasteryGraphService], and daily plan activity through
/// [PlanAdherenceOrchestrator].
///
/// The recorded session is a completed lesson session carrying the studied
/// lesson id in [Session.lessonIds], so every downstream consumer (lesson
/// status list, streak, adherence, analytics) sees it exactly like a tutor
/// session without a screen-local write.
class LessonStudyRecorder {
  static final Logger _logger = const Logger('LessonStudyRecorder');

  /// Mid-scale confidence for lesson answers: the lesson UI does not ask the
  /// student for a confidence rating, and 0 would mark every answer as a guess.
  static const int _neutralConfidence = 3;

  static const int _maxActivityMinutes = 480;

  final SessionRepository _sessionRepository;
  final MasteryGraphService _masteryService;
  final PlanAdherenceOrchestrator _planOrchestrator;
  final Clock _clock;

  LessonStudyRecorder({
    required SessionRepository sessionRepository,
    required MasteryGraphService masteryService,
    required PlanAdherenceOrchestrator planOrchestrator,
    Clock? clock,
  })  : _sessionRepository = sessionRepository,
        _masteryService = masteryService,
        _planOrchestrator = planOrchestrator,
        _clock = clock ?? SystemClock();

  /// Persists one completed lesson-study session plus the mastery and plan
  /// activity it produced.
  ///
  /// Returns a failure only when the session itself cannot be persisted (the
  /// canonical record every other consumer reads). Mastery and plan-activity
  /// failures are logged and do not fail the call: the session is already
  /// saved, so a retry would duplicate it.
  Future<Result<void>> recordStudy({
    required String studentId,
    required Lesson lesson,
    required String? subjectId,
    required Duration elapsed,
    required List<LessonStudyOutcome> outcomes,
  }) async {
    if (studentId.trim().isEmpty) {
      _logger.w('Cannot record lesson study without a student id');
      return Result.failure('Missing student id for lesson study');
    }
    if (elapsed <= Duration.zero && outcomes.isEmpty) {
      return Result.success(null);
    }

    final now = _clock.now();
    final effectiveSubjectId =
        subjectId != null && subjectId.isNotEmpty ? subjectId : lesson.subjectId;
    final elapsedMs = elapsed.inMilliseconds < 0 ? 0 : elapsed.inMilliseconds;
    final answeredCount = outcomes.length;
    final correctCount = outcomes.where((o) => o.isCorrect == true).length;

    final session = Session(
      id: const Uuid().v4(),
      studentId: studentId,
      subjectId: effectiveSubjectId,
      topicId: lesson.topicId,
      type: SessionType.tutoring,
      startTime: now.subtract(elapsed),
      endTime: now,
      actualDurationMs: elapsedMs,
      questionsAnswered: answeredCount,
      correctAnswers: correctCount,
      completed: true,
      status: SessionStatus.completed,
      sourceId: lesson.id,
      lessonIds: [lesson.id],
      tags: const ['lesson_study'],
    );

    final saveResult = await _sessionRepository.save(session.id, session);
    if (saveResult.isFailure) {
      _logger.w(
        'Failed to persist lesson study session for ${lesson.id}',
        saveResult.error,
      );
      return Result.failure(
        saveResult.error ?? 'Failed to save lesson study session',
      );
    }

    final perAttemptMs = answeredCount == 0 ? 0 : elapsedMs ~/ answeredCount;
    for (final outcome in outcomes) {
      final isCorrect = outcome.isCorrect;
      if (isCorrect == null) continue;
      // Topic mastery only: a lesson block is not in the question bank, so a
      // question-level row for it would stay "at risk" forever (#3872).
      final masteryResult = await _masteryService.recordTopicAttempt(
        studentId: studentId,
        topicId: lesson.topicId,
        subjectId: effectiveSubjectId,
        isCorrect: isCorrect,
        confidence: _neutralConfidence,
        timeSpentMs: perAttemptMs,
      );
      if (masteryResult.isFailure) {
        _logger.w(
          'Failed to record mastery for lesson block ${outcome.blockId}',
          masteryResult.error,
        );
      }
    }

    if (elapsed > Duration.zero) {
      final minutes = elapsed.inMinutes
          .clamp(1, _maxActivityMinutes)
          .toInt();
      try {
        final activityResult = await _planOrchestrator.recordActivity(
          studentId: studentId,
          actualMinutes: minutes,
          actualQuestions: answeredCount,
        );
        if (activityResult.isFailure) {
          _logger.w(
            'Failed to record lesson plan activity',
            activityResult.error,
          );
        }
      } catch (e) {
        _logger.w('Failed to record lesson plan activity', e);
      }
    }

    return Result.success(null);
  }
}
