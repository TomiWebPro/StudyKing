import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';

/// Outcome of the pre-session Daily Study Cap check (#3945).
class StudyCapStartDecision {
  /// Minutes left today (cap minus studied and planned). Negative when the
  /// student is already past the cap; -1 when the cap is disabled.
  final int remainingMinutes;

  /// True when starting another session would exceed the cap.
  final bool capReached;

  const StudyCapStartDecision({
    required this.remainingMinutes,
    required this.capReached,
  });

  /// No cap configured: every study surface may start.
  static const disabled = StudyCapStartDecision(
    remainingMinutes: -1,
    capReached: false,
  );
}

/// The one Daily Study Cap guard every study surface consults (#3945).
///
/// Focus mode used to check the cap inline while practice, exam and tutor
/// sessions never consulted it, so most study time could pass the overwork
/// limit silently. This wraps [StudyTimerService]'s cap reads so all
/// surfaces share the same math (today's total, planned lessons, running
/// session elapsed) and the same fail-closed handling.
class StudyCapGuard {
  static final Logger _logger = const Logger('StudyCapGuard');

  final StudyTimerService _timerService;

  StudyCapGuard({required StudyTimerService timerService})
    : _timerService = timerService;

  /// Pre-session check. [additionalMinutes] is the duration about to be
  /// studied (0 when unknown, e.g. an open-ended practice session).
  ///
  /// A failed cap read is returned as a failure - callers must ask the
  /// student instead of treating it as "no cap" (#1288).
  Future<Result<StudyCapStartDecision>> checkBeforeStart({
    int additionalMinutes = 0,
  }) async {
    try {
      final capResult = await _timerService.getDailyCapMinutes();
      if (capResult.isFailure) return Result.failure(capResult.error);
      final capMinutes = capResult.data ?? 0;
      if (capMinutes <= 0) {
        return Result.success(StudyCapStartDecision.disabled);
      }

      final remainingResult = await _timerService.getRemainingDailyCapMinutes();
      if (remainingResult.isFailure) {
        return Result.failure(remainingResult.error);
      }
      final remaining = remainingResult.data ?? 0;
      return Result.success(
        StudyCapStartDecision(
          remainingMinutes: remaining,
          // remaining is negative once the student is past the cap.
          capReached: remaining <= 0 || additionalMinutes > remaining,
        ),
      );
    } catch (e) {
      _logger.w('Failed to check daily cap before start', e);
      return Result.failure(e.toString());
    }
  }

  /// Mid-session check for a surface that tracks its own elapsed time
  /// (practice, exam, tutor). Focus mode passes its active session elapsed.
  ///
  /// A failed read is returned as a failure - callers must fail closed.
  Future<Result<bool>> isMidSessionCapExceeded({
    Duration currentSessionElapsed = Duration.zero,
  }) {
    return _timerService.isDailyCapExceeded(
      currentSessionElapsed: currentSessionElapsed,
    );
  }
}
