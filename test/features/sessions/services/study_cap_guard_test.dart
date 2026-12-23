import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/sessions/services/study_cap_guard.dart';
import 'package:studyking/features/sessions/services/study_timer_service.dart';

/// Hand-written fake of the cap reads [StudyCapGuard] depends on. The
/// repository is never touched because every cap method is overridden.
class _StubTimerService extends StudyTimerService {
  _StubTimerService() : super(repository: SessionRepository());

  Result<int> capResult = Result.success(0);
  Result<int> remainingResult = Result.success(-1);
  Result<bool> exceededResult = Result.success(false);
  bool throwOnCapRead = false;
  Duration? lastElapsed;

  @override
  Future<Result<int>> getDailyCapMinutes() async {
    if (throwOnCapRead) throw StateError('cap read exploded');
    return capResult;
  }

  @override
  Future<Result<int>> getRemainingDailyCapMinutes() async => remainingResult;

  @override
  Future<Result<bool>> isDailyCapExceeded({
    Duration currentSessionElapsed = Duration.zero,
  }) async {
    lastElapsed = currentSessionElapsed;
    return exceededResult;
  }
}

void main() {
  group('StudyCapGuard.checkBeforeStart', () {
    late _StubTimerService timer;
    late StudyCapGuard guard;

    setUp(() {
      timer = _StubTimerService();
      guard = StudyCapGuard(timerService: timer);
    });

    test('no cap configured allows every surface', () async {
      timer.capResult = Result.success(0);
      final result = await guard.checkBeforeStart();
      expect(result.isSuccess, isTrue);
      expect(result.data!.capReached, isFalse);
      expect(result.data!.remainingMinutes, -1);
    });

    test('cap with minutes remaining allows the start', () async {
      timer.capResult = Result.success(60);
      timer.remainingResult = Result.success(10);
      final result = await guard.checkBeforeStart();
      expect(result.data!.capReached, isFalse);
      expect(result.data!.remainingMinutes, 10);
    });

    test(
      'exactly exhausted cap is reached even without extra minutes',
      () async {
        timer.capResult = Result.success(60);
        timer.remainingResult = Result.success(0);
        final result = await guard.checkBeforeStart();
        expect(result.data!.capReached, isTrue);
      },
    );

    test('negative remaining (already past cap) is reached', () async {
      timer.capResult = Result.success(60);
      timer.remainingResult = Result.success(-15);
      final result = await guard.checkBeforeStart();
      expect(result.data!.capReached, isTrue);
      expect(result.data!.remainingMinutes, -15);
    });

    test('planned minutes beyond the remaining cap are reached', () async {
      timer.capResult = Result.success(60);
      timer.remainingResult = Result.success(10);
      final result = await guard.checkBeforeStart(additionalMinutes: 25);
      expect(result.data!.capReached, isTrue);
    });

    test('planned minutes within the remaining cap are allowed', () async {
      timer.capResult = Result.success(60);
      timer.remainingResult = Result.success(10);
      final result = await guard.checkBeforeStart(additionalMinutes: 10);
      expect(result.data!.capReached, isFalse);
    });

    test('cap read failure is a failure, never a silent allow', () async {
      timer.capResult = Result.failure('hive closed');
      final result = await guard.checkBeforeStart();
      expect(result.isFailure, isTrue);
    });

    test('remaining read failure is a failure', () async {
      timer.capResult = Result.success(60);
      timer.remainingResult = Result.failure('stats unavailable');
      final result = await guard.checkBeforeStart();
      expect(result.isFailure, isTrue);
    });

    test('thrown read error becomes a failure instead of escaping', () async {
      timer.throwOnCapRead = true;
      final result = await guard.checkBeforeStart();
      expect(result.isFailure, isTrue);
    });
  });

  group('StudyCapGuard.isMidSessionCapExceeded', () {
    test('passes the surface elapsed time through to the timer', () async {
      final timer = _StubTimerService()..exceededResult = Result.success(true);
      final guard = StudyCapGuard(timerService: timer);

      final result = await guard.isMidSessionCapExceeded(
        currentSessionElapsed: const Duration(minutes: 12, seconds: 30),
      );

      expect(result.data, isTrue);
      expect(timer.lastElapsed, const Duration(minutes: 12, seconds: 30));
    });

    test(
      'defaults to zero elapsed for callers without a running timer',
      () async {
        final timer = _StubTimerService();
        final guard = StudyCapGuard(timerService: timer);

        await guard.isMidSessionCapExceeded();

        expect(timer.lastElapsed, Duration.zero);
      },
    );

    test('propagates a failed read', () async {
      final timer = _StubTimerService()
        ..exceededResult = Result.failure('stats unavailable');
      final guard = StudyCapGuard(timerService: timer);

      final result = await guard.isMidSessionCapExceeded();

      expect(result.isFailure, isTrue);
    });
  });
}
