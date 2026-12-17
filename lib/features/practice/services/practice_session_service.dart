import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/active_elapsed.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

class PracticeSessionService {
  static final Logger _logger = const Logger('PracticeSessionService');
  final SessionRepository _sessionRepo;
  final SpacedRepetitionService _srService;
  final StudentIdService _studentIdService;
  final Clock _clock;
  final String subjectId;
  Timer? _timer;
  late DateTime _sessionStartTime;
  /// Canonical active-elapsed measurement shared with focus and tutor:
  /// suspended app time is folded out, never saved as practice time.
  late final ActiveElapsed _activeElapsed;
  final ValueNotifier<Duration> elapsedNotifier = ValueNotifier(Duration.zero);

  PracticeSessionService({
    required SessionRepository sessionRepo,
    required SpacedRepetitionService srService,
    required StudentIdService studentIdService,
    Clock? clock,
    required this.subjectId,
  }) : _sessionRepo = sessionRepo,
       _srService = srService,
       _studentIdService = studentIdService,
       _clock = clock ?? SystemClock() {
    _sessionStartTime = _clock.now();
    _activeElapsed = ActiveElapsed(clock: _clock);
  }

  DateTime get sessionStartTime => _sessionStartTime;

  /// Active study time of this practice session.
  Duration get elapsed => _activeElapsed.elapsed;

  void startTimer() {
    _timer?.cancel();
    _sessionStartTime = _clock.now();
    _activeElapsed.start();
    elapsedNotifier.value = Duration.zero;
    _timer = Timer.periodic(Timeouts.second, (timer) {
      elapsedNotifier.value = _activeElapsed.elapsed;
    });
  }

  /// Folds the running segment when the app leaves the foreground.
  void pauseTimer() {
    _activeElapsed.pause();
    elapsedNotifier.value = _activeElapsed.elapsed;
  }

  /// Continues accumulating when the app returns to the foreground.
  void resumeTimer() {
    if (_timer == null || !_timer!.isActive) return;
    _activeElapsed.resume();
  }

  void cancelTimer() {
    _timer?.cancel();
  }

  /// Deprecated: [MasteryRecorder.recordAttempt] is the single source of truth
  /// for SM-2 scheduling. This binary (0.8/0.2) path discards confidence data.
  @Deprecated('Use MasteryRecorder.recordAttempt instead')
  Future<Result<void>> updateNextReview(
    String questionId,
    bool isCorrect,
  ) async {
    try {
      final masteryLevel = isCorrect ? 0.8 : 0.2;
      return await _srService.updateNextReviewDate(questionId, masteryLevel);
    } catch (e) {
      _logger.w('Error updating next review date', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> autoSaveSession({
    required int questionsAnswered,
    required int correctAnswers,
  }) async {
    try {
      final startTime = _sessionStartTime;
      final now = _clock.now();
      final endTime = now.isBefore(startTime) ? startTime : now;
      // Active elapsed time, not wall clock: background/suspended time is
      // folded out by pauseTimer/resumeTimer (canonical-suspended-study-time,
      // #2451).
      final duration = _activeElapsed.elapsed.inMilliseconds;
      final id = const Uuid().v4();

      final session = Session(
        id: id,
        startTime: startTime,
        endTime: endTime,
        actualDurationMs: duration,
        questionsAnswered: questionsAnswered,
        correctAnswers: correctAnswers,
        studentId: _studentIdService.getStudentId().data ?? '',
        subjectId: subjectId,
        type: SessionType.practice,
        // An ended practice session is finished, not merely planned: without
        // these the model defaults (completed = false, status = planned) hide
        // it from Recent Sessions, the practice streak and today's completed
        // counts (#2176).
        completed: true,
        status: SessionStatus.completed,
      );
      final saveResult = await _sessionRepo.save(session.id, session);
      if (saveResult.isFailure) {
        _logger.w('Failed to auto-save practice session', saveResult.error);
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to auto-save session', e);
      return Result.failure(e.toString());
    }
  }

  void dispose() {
    cancelTimer();
    elapsedNotifier.dispose();
  }
}
