import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/onboarding/providers/onboarding_providers.dart';
import 'package:studyking/features/onboarding/services/onboarding_service.dart';
import 'package:studyking/features/onboarding/services/onboarding_storage.dart';

class _FailingOnboardingStorage extends OnboardingStorage {
  @override
  Future<Result<bool>> getBool(String key, {bool defaultValue = false}) async {
    return Result.failure('Storage failure');
  }

  @override
  Future<Result<void>> setBool(String key, bool value) async {
    return Result.failure('Storage failure');
  }
}

/// Service that reports a failure from its read methods. Master's
/// OnboardingService already fails safe on storage read errors (returns
/// success(true)), so the providers' `?? false` guard is tested at the
/// service boundary instead.
class _FailingOnboardingService extends OnboardingService {
  _FailingOnboardingService() : super(storage: InMemoryOnboardingStorage());

  @override
  Future<Result<bool>> isOnboardingNeeded() async =>
      Result.failure('Storage failure');

  @override
  Future<Result<bool>> isFirstLaunch() async =>
      Result.failure('Storage failure');
}

void main() {
  group('onboardingServiceProvider', () {
    test('creates an OnboardingService', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service = container.read(onboardingServiceProvider);
      expect(service, isA<OnboardingService>());
    });

    test('returns the same instance across reads (singleton)', () {
      final container = ProviderContainer();
      addTearDown(() => container.dispose());
      final service1 = container.read(onboardingServiceProvider);
      final service2 = container.read(onboardingServiceProvider);
      expect(identical(service1, service2), isTrue);
    });

    test('injected override is used by providers', () async {
      final storage = InMemoryOnboardingStorage();
      final service = OnboardingService(storage: storage);
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final readService = container.read(onboardingServiceProvider);
      expect(identical(readService, service), isTrue);
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isTrue);
    });
  });

  group('onboardingNeededProvider', () {
    late OnboardingService service;

    setUp(() {
      service = OnboardingService(storage: InMemoryOnboardingStorage());
    });

    test('returns true when onboarding is needed', () async {
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isTrue);
    });

    test('returns false when onboarding is completed', () async {
      await service.markCompleted();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isFalse);
    });

    test('returns false when dontShowAgain is set', () async {
      await service.markDontShowAgain();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isFalse);
    });

    test('returns false when both completed and dontShowAgain are set', () async {
      await service.markCompleted();
      await service.markDontShowAgain();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isFalse);
    });

    test('returns false when the service reports a read failure (skip dialog)',
        () async {
      final failingService = _FailingOnboardingService();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(failingService),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isFalse);
    });

    test('returns true again after resetOnboarding', () async {
      await service.markCompleted();
      await service.resetOnboarding();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(onboardingNeededProvider.future);
      expect(result, isTrue);
    });

    test('invalidation refreshes a cached value after resetOnboarding',
        () async {
      await service.markCompleted();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      expect(await container.read(onboardingNeededProvider.future), isFalse);

      await service.resetOnboarding();
      // A cached reader keeps the old value until the mutation site
      // invalidates it - the contract the onboarding dialog fulfils on
      // completion (#1792).
      expect(await container.read(onboardingNeededProvider.future), isFalse);
      container.invalidate(onboardingNeededProvider);
      expect(await container.read(onboardingNeededProvider.future), isTrue);
    });
  });

  group('isFirstLaunchProvider', () {
    late OnboardingService service;

    setUp(() {
      service = OnboardingService(storage: InMemoryOnboardingStorage());
    });

    test('returns true when not completed', () async {
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(isFirstLaunchProvider.future);
      expect(result, isTrue);
    });

    test('returns false after markCompleted', () async {
      await service.markCompleted();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(isFirstLaunchProvider.future);
      expect(result, isFalse);
    });

    test('returns true when dontShowAgain is set but completed is false', () async {
      await service.markDontShowAgain();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(isFirstLaunchProvider.future);
      expect(result, isTrue);
    });

    test('returns false when dontShowAgain and completed are both set', () async {
      await service.markCompleted();
      await service.markDontShowAgain();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(isFirstLaunchProvider.future);
      expect(result, isFalse);
    });

    test('returns false when the service reports a read failure (skip dialog)',
        () async {
      final failingService = _FailingOnboardingService();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(failingService),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(isFirstLaunchProvider.future);
      expect(result, isFalse);
    });

    test('returns true again after resetOnboarding', () async {
      await service.markCompleted();
      await service.resetOnboarding();
      final container = ProviderContainer(
        overrides: [
          onboardingServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(() => container.dispose());
      final result = await container.read(isFirstLaunchProvider.future);
      expect(result, isTrue);
    });
  });
}
