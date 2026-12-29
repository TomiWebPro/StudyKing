import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'onboarding_storage.dart';

class OnboardingService {
  static final Logger _logger = const Logger('OnboardingService');

  static const String onboardingKey = 'onboarding_completed';
  static const String dontShowAgainKey = 'onboarding_dont_show_again';

  final OnboardingStorage _storage;

  OnboardingService({OnboardingStorage? storage})
      : _storage = storage ?? HiveOnboardingStorage();

  Future<Result<bool>> isOnboardingNeeded() async {
    final completedResult = await _storage.getBool(onboardingKey);
    if (completedResult.isFailure) {
      _logger.w(
          'Failed to check onboarding needed', completedResult.error);
      return Result.failure(completedResult.error,
          errorKind: completedResult.errorKind);
    }
    final dontShowResult = await _storage.getBool(dontShowAgainKey);
    if (dontShowResult.isFailure) {
      _logger.w(
          'Failed to check onboarding dont-show flag', dontShowResult.error);
      return Result.failure(dontShowResult.error,
          errorKind: dontShowResult.errorKind);
    }
    final completed = completedResult.requireData();
    final dontShow = dontShowResult.requireData();
    return Result.success(!completed && !dontShow);
  }

  Future<Result<void>> markCompleted() async {
    final result = await _storage.setBool(onboardingKey, true);
    if (result.isFailure) {
      _logger.w('Failed to mark onboarding completed', result.error);
      return Result.failure(result.error);
    }
    return Result.success(null);
  }

  Future<Result<void>> markDontShowAgain() async {
    final result = await _storage.setBool(dontShowAgainKey, true);
    if (result.isFailure) {
      _logger.w('Failed to mark onboarding dont show again', result.error);
      return Result.failure(result.error);
    }
    return Result.success(null);
  }

  Future<Result<bool>> isFirstLaunch() async {
    final completedResult = await _storage.getBool(onboardingKey);
    if (completedResult.isFailure) {
      _logger.w('Failed to check first launch', completedResult.error);
      return Result.failure(completedResult.error,
          errorKind: completedResult.errorKind);
    }
    // An unset flag reads as null, which is a first launch.
    final completed = completedResult.data ?? false;
    // A dismissed-forever onboarding is not a first launch either (#1377).
    final dontShowResult = await _storage.getBool(dontShowAgainKey);
    if (dontShowResult.isFailure) {
      _logger.w(
          'Failed to check first launch dont-show flag', dontShowResult.error);
      return Result.failure(dontShowResult.error,
          errorKind: dontShowResult.errorKind);
    }
    final dontShow = dontShowResult.data ?? false;
    return Result.success(!completed && !dontShow);
  }

  Future<Result<void>> resetOnboarding() async {
    final first = await _storage.setBool(onboardingKey, false);
    if (first.isFailure) {
      _logger.w('Failed to reset onboarding', first.error);
      return Result.failure(first.error);
    }
    final second = await _storage.setBool(dontShowAgainKey, false);
    if (second.isFailure) {
      _logger.w('Failed to reset onboarding', second.error);
      return Result.failure(second.error);
    }
    _logger.i('Onboarding has been reset');
    return Result.success(null);
  }
}
