import 'package:flutter/foundation.dart';
import 'package:studyking/core/errors/exceptions.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

enum AppEnvironment { development, staging, production }

class BuildConfig {
  const BuildConfig._();

  static final Logger _logger = const Logger('BuildConfig');

  static const String appName = 'StudyKing';

  // Defaults are the project's real pubspec version (1.0.0+1 in pubspec.yaml)
  // and must NOT be treated as an "unset" sentinel: the documented release
  // command (`flutter build apk --dart-define=APP_ENV=production`) passes no
  // version defines, so release validation only fails when the version/build
  // is explicitly unset (empty or whitespace-only). See [validate].
  static const String appVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.0.0',
  );
  static const String appBuildNumber = String.fromEnvironment(
    'APP_BUILD_NUMBER',
    defaultValue: '1',
  );

  static AppEnvironment get environment {
    const env = String.fromEnvironment('APP_ENV', defaultValue: 'development');
    switch (env.normalized) {
      case 'production':
      case 'prod':
        return AppEnvironment.production;
      case 'staging':
        return AppEnvironment.staging;
      case 'development':
      case 'dev':
        return AppEnvironment.development;
      default:
        if (kReleaseMode) {
          throw AppException(
            message: 'Unknown APP_ENV value: $env',
            type: ExceptionType.validation,
          );
        }
        return AppEnvironment.development;
    }
  }

  /// Pure release-mode validation, extracted so the release branch is
  /// unit-testable without a release build. Returns [Result.success] when
  /// the configuration may start, otherwise a [Result.failure] whose error
  /// is a clear, user-actionable message. Only an empty/whitespace version
  /// or build number counts as unset; the project's real version/build
  /// (`1.0.0`/`1`, see the field defaults above) passes.
  static Result<void> validate({
    required String version,
    required String buildNumber,
    required AppEnvironment environment,
    required bool isRelease,
  }) {
    if (!isRelease) return Result.success(null);
    if (version.normalized.isEmpty) {
      return Result.failure('APP_VERSION must be set in release builds.');
    }
    if (buildNumber.normalized.isEmpty) {
      return Result.failure('APP_BUILD_NUMBER must be set in release builds.');
    }
    if (environment == AppEnvironment.development) {
      return Result.failure(
        'Release mode cannot run with development APP_ENV.',
      );
    }
    return Result.success(null);
  }

  static void validateOrThrow() {
    final result = validate(
      version: appVersion,
      buildNumber: appBuildNumber,
      environment: environment,
      isRelease: kReleaseMode,
    );
    if (result.isFailure) {
      final message = result.error ?? 'Invalid build configuration.';
      _logger.e('Build configuration validation failed: $message');
      throw AppException(message: message, type: ExceptionType.validation);
    }
  }
}
