import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';

class PracticeSessionService {
  static final Logger _logger = const Logger('PracticeSessionService');
  final SessionRepository _sessionRepo;
  final StudentIdService _studentIdService;
  final Clock _clock;
  final String subjectId;
  Timer? _timer;
  late DateTime _sessionStartTime;
  final ValueNotifier<Duration> elapsedNotifier = ValueNotifier(Duration.zero);

  PracticeSessionService({
    required SessionRepository sessionRepo,
    required StudentIdService studentIdService,
    Clock? clock,
    required this.subjectId,
  }) : _sessionRepo = sessionRepo,
       _studentIdService = studentIdService,
       _clock = clock ?? SystemClock() {
    _sessionStartTime = _clock.now();
  }

  DateTime get sessionStartTime => _sessionStartTime;

  void startTimer() {
    _timer?.cancel();
    _sessionStartTime = _clock.now();
    elapsedNotifier.value = Duration.zero;
    _timer = Timer.periodic(Timeouts.second, (timer) {
      elapsedNotifier.value = _clock.now().difference(_sessionStartTime);
    });
  }

  void cancelTimer() {
    _timer?.cancel();
  }

  Future<Result<void>> autoSaveSession({
    required int questionsAnswered,
    required int correctAnswers,
  }) async {
    try {
      final startTime = _sessionStartTime;
      final now = _clock.now();
      final endTime = now.isBefore(startTime) ? startTime : now;
      final duration = endTime.difference(startTime).inMilliseconds;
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
