import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';

void main() {
  group('OnboardingService', () {
    late OnboardingService service;

    setUp(() {
      service = OnboardingService(storage: InMemoryOnboardingStorage());
    });

    group('isOnboardingNeeded', () {
      test('returns true when neither flag is set', () async {
        final result = await service.isOnboardingNeeded();
        expect(result.isSuccess, isTrue);
        expect(result.data, isTrue);
      });

      test('returns false when onboarding is completed', () async {
        await service.markCompleted();
        final result = await service.isOnboardingNeeded();
        expect(result.data, isFalse);
      });

      test('returns false when dontShowAgain is set', () async {
        await service.markDontShowAgain();
        final result = await service.isOnboardingNeeded();
        expect(result.data, isFalse);
      });
    });

    group('markCompleted', () {
      test('persists completed flag', () async {
        final mark = await service.markCompleted();
        expect(mark.isSuccess, isTrue);
        final needed = await service.isOnboardingNeeded();
        expect(needed.data, isFalse);
        final firstLaunch = await service.isFirstLaunch();
        expect(firstLaunch.data, isFalse);
      });

      test('propagates storage failure as Result.failure', () async {
        final svc = OnboardingService(
          storage: _FailingOnboardingStorage(),
        );
        final result = await svc.markCompleted();
        expect(result.isFailure, isTrue);
        expect(result.error, contains('write failed'));
      });
    });

    group('markDontShowAgain', () {
      test('persists dontShowAgain flag', () async {
        await service.markDontShowAgain();
        final result = await service.isOnboardingNeeded();
        expect(result.data, isFalse);
      });

      test('isFirstLaunch is false after markDontShowAgain (#1377)', () async {
        await service.markDontShowAgain();
        final result = await service.isFirstLaunch();
        expect(result.data, isFalse,
            reason: 'model and service must agree on first-launch semantics');
      });
    });

    group('isFirstLaunch', () {
      test('returns true when no flags are set', () async {
        final result = await service.isFirstLaunch();
        expect(result.data, isTrue);
      });

      test('returns false after markCompleted', () async {
        await service.markCompleted();
        final result = await service.isFirstLaunch();
        expect(result.data, isFalse);
      });
    });

    group('resetOnboarding', () {
      test('successful reset emits no warning or error log', () async {
        await service.markCompleted();
        await service.markDontShowAgain();

        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() => debugPrint = originalDebugPrint);

        final result = await service.resetOnboarding();

        expect(result.isSuccess, isTrue);
        expect(
          logs.where((line) => line.contains('[W]') || line.contains('[E]')),
          isEmpty,
          reason: 'A successful reset must not be logged at warning level',
        );
        // Both flags were cleared, so onboarding is needed again.
        final needed = await service.isOnboardingNeeded();
        expect(needed.data, isTrue);
      });

      test('failed reset still logs a warning', () async {
        final svc = OnboardingService(
          storage: _WriteFailingOnboardingStorage(),
        );

        final logs = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() => debugPrint = originalDebugPrint);

        final result = await svc.resetOnboarding();

        expect(result.isFailure, isTrue);
        expect(logs.any((line) => line.contains('[W]')), isTrue);
      });
    });

    group('InMemory storage', () {
      test('uses InMemoryOnboardingStorage when set', () async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage({
            OnboardingService.onboardingKey: false,
          }),
        );
        final result = await svc.isOnboardingNeeded();
        expect(result.data, isTrue);
      });

      test('storage is isolated between calls', () async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage({
            OnboardingService.onboardingKey: false,
          }),
        );
        await svc.markCompleted();
        final result = await svc.isOnboardingNeeded();
        expect(result.data, isFalse);
      });
    });

    group('error handling', () {
      test('isOnboardingNeeded returns true when storage is empty', () async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage(),
        );
        final result = await svc.isOnboardingNeeded();
        expect(result.data, isTrue);
      });

      test('isFirstLaunch returns true when storage is empty', () async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage(),
        );
        final result = await svc.isFirstLaunch();
        expect(result.data, isTrue);
      });

      test('markCompleted sets key regardless of prior state', () async {
        final svc = OnboardingService(
          storage: InMemoryOnboardingStorage({
            OnboardingService.onboardingKey: false,
          }),
        );
        await svc.markCompleted();
        final result = await svc.isFirstLaunch();
        expect(result.data, isFalse);
      });

      test('resetOnboarding clears both flags', () async {
        await service.markCompleted();
        await service.markDontShowAgain();
        final reset = await service.resetOnboarding();
        expect(reset.isSuccess, isTrue);
        final needed = await service.isOnboardingNeeded();
        expect(needed.data, isTrue);
      });
    });

    group('error-state: storage returning failure', () {
      test('isOnboardingNeeded surfaces failure instead of silent true',
          () async {
        final svc = OnboardingService(
          storage: _FailingGetOnboardingStorage(),
        );
        final result = await svc.isOnboardingNeeded();
        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
      });

      test('isFirstLaunch surfaces failure instead of silent true', () async {
        final svc = OnboardingService(
          storage: _FailingGetOnboardingStorage(),
        );
        final result = await svc.isFirstLaunch();
        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
      });

      test('markCompleted returns failure when the write fails', () async {
        final svc = OnboardingService(
          storage: _WriteFailingOnboardingStorage(),
        );
        final result = await svc.markCompleted();
        expect(result.isFailure, isTrue);
        expect(result.error, isNotNull);
        // Nothing was persisted, so onboarding is still needed.
        final needed = await svc.isOnboardingNeeded();
        expect(needed.data, isTrue);
      });

      test('markDontShowAgain returns failure when the write fails',
          () async {
        final svc = OnboardingService(
          storage: _WriteFailingOnboardingStorage(),
        );
        final result = await svc.markDontShowAgain();
        expect(result.isFailure, isTrue);
        final needed = await svc.isOnboardingNeeded();
        expect(needed.data, isTrue);
      });

      test('resetOnboarding returns failure when the write fails', () async {
        final svc = OnboardingService(
          storage: _WriteFailingOnboardingStorage(),
        );
        final result = await svc.resetOnboarding();
        expect(result.isFailure, isTrue);
      });

      test(
          'isOnboardingNeeded surfaces failure when only the '
          'dont-show-again read fails', () async {
        final svc = OnboardingService(
          storage: _SelectiveFailOnboardingStorage(
            failGetKeys: {OnboardingService.dontShowAgainKey},
          ),
        );
        final result = await svc.isOnboardingNeeded();
        expect(result.isFailure, isTrue);
        expect(result.error, contains('read failed'));
      });

      test(
          'resetOnboarding returns failure when the second write fails '
          'after the first succeeds', () async {
        final svc = OnboardingService(
          storage: _SelectiveFailOnboardingStorage(
            failSetKeys: {OnboardingService.dontShowAgainKey},
          ),
        );
        final result = await svc.resetOnboarding();
        expect(result.isFailure, isTrue);
        expect(result.error, contains('write failed'));
      });
    });
  });
}

class _FailingOnboardingStorage implements OnboardingStorage {
  @override
  Future<Result<bool>> getBool(String key,
      {bool defaultValue = false}) async {
    return Result.failure('read failed');
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    return Result.failure('write failed');
  }
}

/// Reads succeed (nothing stored) but writes fail with a Result failure —
/// the Hive failure mode where a swallowed error used to look like success.
class _WriteFailingOnboardingStorage implements OnboardingStorage {
  @override
  Future<Result<bool>> getBool(String key,
      {bool defaultValue = false}) async {
    return Result.success(defaultValue);
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    return Result.failure('Storage write failure');
  }
}

class _SelectiveFailOnboardingStorage implements OnboardingStorage {
  final Set<String> failGetKeys;
  final Set<String> failSetKeys;

  _SelectiveFailOnboardingStorage({
    this.failGetKeys = const {},
    this.failSetKeys = const {},
  });

  @override
  Future<Result<bool>> getBool(String key,
      {bool defaultValue = false}) async {
    if (failGetKeys.contains(key)) {
      return Result.failure('read failed: $key');
    }
    return Result.success(defaultValue);
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    if (failSetKeys.contains(key)) {
      return Result.failure('write failed: $key');
    }
    return Result.success(null);
  }
}

class _FailingGetOnboardingStorage implements OnboardingStorage {
  @override
  Future<Result<bool>> getBool(String key,
      {bool defaultValue = false}) async {
    return Result.failure('Storage failure');
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    return Result.success(null);
  }
}
