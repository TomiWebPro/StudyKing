import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'onboarding_storage.dart';

class OnboardingService {
  static final Logger _logger = const Logger('OnboardingService');

  static const String onboardingKey = 'onboarding_completed';
  static const String dontShowAgainKey = 'onboarding_dont_show_again';
  static const String localDataNoticeShownKey = 'local_data_notice_shown';

  final OnboardingStorage _storage;

  OnboardingService({OnboardingStorage? storage})
      : _storage = storage ?? HiveOnboardingStorage();

  Future<Result<bool>> isOnboardingNeeded() async {
    try {
      final completed = await _storage.getBool(onboardingKey);
      final dontShow = await _storage.getBool(dontShowAgainKey);
      return Result.success(!completed && !dontShow);
    } catch (e) {
      _logger.w('Failed to check onboarding needed: $e');
      return Result.success(true);
    }
  }

  Future<Result<void>> markCompleted() async {
    try {
      await _storage.setBool(onboardingKey, true);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to mark onboarding completed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> markDontShowAgain() async {
    try {
      await _storage.setBool(dontShowAgainKey, true);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to mark onboarding dont show again', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> isFirstLaunch() async {
    try {
      final completed = await _storage.getBool(onboardingKey);
      return Result.success(!completed);
    } catch (e) {
      _logger.w('Failed to check first launch: $e');
      return Result.success(true);
    }
  }

  /// Whether the one-time local-data notice has already been shown (#1080).
  Future<Result<bool>> isLocalDataNoticeShown() async {
    try {
      final shown = await _storage.getBool(localDataNoticeShownKey);
      return Result.success(shown);
    } catch (e) {
      _logger.w('Failed to check local data notice shown: $e');
      return Result.success(false);
    }
  }

  /// Persists that the local-data notice has been shown, so it is
  /// displayed exactly once.
  Future<Result<void>> markLocalDataNoticeShown() async {
    try {
      await _storage.setBool(localDataNoticeShownKey, true);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to mark local data notice shown', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> resetOnboarding() async {
    try {
      await _storage.setBool(onboardingKey, false);
      await _storage.setBool(dontShowAgainKey, false);
      await _storage.setBool(localDataNoticeShownKey, false);
      _logger.w('Onboarding has been reset');
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to reset onboarding: $e');
      return Result.failure(e.toString());
    }
  }
}
