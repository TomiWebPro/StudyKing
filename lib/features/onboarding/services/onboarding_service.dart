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
    try {
      final completed = await _storage.getBool(onboardingKey);
      if (completed.isFailure) {
        _logger.w('Failed to read onboarding completed flag');
        return Result.failure(completed.error);
      }
      final dontShow = await _storage.getBool(dontShowAgainKey);
      if (dontShow.isFailure) {
        _logger.w('Failed to read onboarding dont-show-again flag');
        return Result.failure(dontShow.error);
      }
      return Result.success(!(completed.data ?? false) && !(dontShow.data ?? false));
    } catch (e) {
      _logger.w('Failed to check onboarding needed: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> markCompleted() async {
    try {
      final result = await _storage.setBool(onboardingKey, true);
      if (result.isFailure) {
        _logger.w('Failed to mark onboarding completed: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to mark onboarding completed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> markDontShowAgain() async {
    try {
      final result = await _storage.setBool(dontShowAgainKey, true);
      if (result.isFailure) {
        _logger.w('Failed to mark onboarding dont show again: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to mark onboarding dont show again', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> isFirstLaunch() async {
    try {
      final completed = await _storage.getBool(onboardingKey);
      if (completed.isFailure) {
        _logger.w('Failed to check first launch');
        return Result.failure(completed.error);
      }
      return Result.success(!(completed.data ?? false));
    } catch (e) {
      _logger.w('Failed to check first launch: $e');
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> resetOnboarding() async {
    try {
      final completedResult = await _storage.setBool(onboardingKey, false);
      if (completedResult.isFailure) {
        _logger.w('Failed to reset onboarding: ${completedResult.error}');
        return Result.failure(completedResult.error);
      }
      final dontShowResult = await _storage.setBool(dontShowAgainKey, false);
      if (dontShowResult.isFailure) {
        _logger.w('Failed to reset onboarding: ${dontShowResult.error}');
        return Result.failure(dontShowResult.error);
      }
      _logger.w('Onboarding has been reset');
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to reset onboarding: $e');
      return Result.failure(e.toString());
    }
  }
}
