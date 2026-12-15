import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';

class _ThrowingStorage implements OnboardingStorage {
  @override
  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    throw Exception('read boom');
  }

  @override
  Future<void> setBool(String key, bool value) async {
    throw Exception('write boom');
  }
}

class _FailThenSucceedStorage implements OnboardingStorage {
  final Map<String, bool> store = {};
  bool failNextWrite = true;

  @override
  Future<bool> getBool(String key, {bool defaultValue = false}) async =>
      store[key] ?? defaultValue;

  @override
  Future<void> setBool(String key, bool value) async {
    if (failNextWrite) {
      failNextWrite = false;
      throw Exception('first write fails');
    }
    store[key] = value;
  }
}

void main() {
  group('OnboardingService failure surfacing (atomic-writes)', () {
    test('isOnboardingNeeded surfaces failure instead of silent true', () async {
      final svc = OnboardingService(storage: _ThrowingStorage());
      final result = await svc.isOnboardingNeeded();
      expect(result.isFailure, isTrue);
      expect(result.error, contains('onboarding'));
    });

    test('isFirstLaunch surfaces failure instead of silent true', () async {
      final svc = OnboardingService(storage: _ThrowingStorage());
      final result = await svc.isFirstLaunch();
      expect(result.isFailure, isTrue);
    });

    test('failure-path: markCompleted failure is a Result.failure', () async {
      final svc = OnboardingService(storage: _ThrowingStorage());
      final result = await svc.markCompleted();
      expect(result.isFailure, isTrue);
    });

    test('awaited put persists: retry after failure succeeds', () async {
      final storage = _FailThenSucceedStorage();
      final svc = OnboardingService(storage: storage);
      final first = await svc.markCompleted();
      expect(first.isFailure, isTrue);
      // Behavioral: after the failure the write was not silently swallowed;
      // an awaited retry actually persists.
      final second = await svc.markCompleted();
      expect(second.isSuccess, isTrue);
      expect(await svc.isFirstLaunch().then((r) => r.data), isFalse);
    });

    test('happy path still works with in-memory storage', () async {
      final svc = OnboardingService(storage: InMemoryOnboardingStorage());
      expect((await svc.isOnboardingNeeded()).data, isTrue);
      expect((await svc.markCompleted()).isSuccess, isTrue);
      expect((await svc.isOnboardingNeeded()).data, isFalse);
    });
  });
}
