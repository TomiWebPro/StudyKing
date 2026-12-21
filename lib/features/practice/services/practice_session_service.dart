import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/student_id_service.dart';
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
  }

  DateTime get sessionStartTime => _sessionStartTime;

  /// Starts (or restarts) the elapsed timer. When [startedAt] is given the
  /// session keeps its original start time, so a resumed session's duration
  /// and adherence minutes cover the whole study period (#3437).
  void startTimer({DateTime? startedAt}) {
    _timer?.cancel();
    _sessionStartTime = startedAt ?? _clock.now();
    // A fresh timer starts at zero; a resumed one keeps the elapsed time of
    // the study period it continues.
    elapsedNotifier.value = startedAt == null
        ? Duration.zero
        : _clock.now().difference(_sessionStartTime);
    _timer = Timer.periodic(Timeouts.second, (timer) {
      elapsedNotifier.value = _clock.now().difference(_sessionStartTime);
    });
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
    String? sessionId,
  }) async {
    try {
      // Never persist a session owned by nobody: a failed identity read
      // aborts the save with a logged, surfaced error (#2208).
      final studentIdResult = _studentIdService.requireStudentId();
      if (studentIdResult.isFailure) {
        _logger.w(
          'Cannot auto-save practice session: student identity unavailable',
          studentIdResult.error,
        );
        return Result.failure(studentIdResult.error);
      }
      final startTime = _sessionStartTime;
      final now = _clock.now();
      final endTime = now.isBefore(startTime) ? startTime : now;
      final duration = endTime.difference(startTime).inMilliseconds;
      // Reusing the in-progress draft id makes the final save replace the
      // draft's row instead of adding a second session for one study
      // period (#3482).
      final id = sessionId ?? const Uuid().v4();

      final session = Session(
        id: id,
        startTime: startTime,
        endTime: endTime,
        actualDurationMs: duration,
        questionsAnswered: questionsAnswered,
        correctAnswers: correctAnswers,
        studentId: studentIdResult.data!,
        subjectId: subjectId,
        type: SessionType.practice,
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
