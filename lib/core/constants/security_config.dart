import 'app_build_config.dart';
import 'package:studyking/core/errors/exceptions.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Build-time security configuration.
///
/// StudyKing deliberately has **no in-app lock screen, PIN or biometric
/// gate**. Earlier versions exposed `requireAuthentication`/`sessionTimeout`
/// flags that claimed such a control, but nothing in the app enforced them
/// (#1504), so they were removed. Access control is delegated to the device
/// lock, and data at rest is protected by the Hive encryption key kept in
/// secure storage (see `docs/storage.md`).
class SecurityConfig {
  const SecurityConfig._();

  static final RegExp _placeholderTokenPattern = RegExp(
    r'(default|changeme|change me|sample|example|placeholder|dummy|test)',
  );

  static String encryptionKeyOrThrow() {
    final key = const String.fromEnvironment('STUDYKING_ENCRYPTION_KEY');
    if (key.isEmpty) {
      throw AppException(message: 'Missing STUDYKING_ENCRYPTION_KEY. Use platform keystore-backed provisioning.', type: ExceptionType.validation);
    }
    final normalized = _normalizeKeyCandidate(key);
    const defaultLikeValues = <String>{
      'studykingdefaultencryptionkey',
      'changeme',
      'default',
      'placeholder',
      'sample',
      'dummy',
      'test',
    };
    if (defaultLikeValues.contains(normalized) ||
        _placeholderTokenPattern.hasMatch(normalized)) {
      throw AppException(message: 'Unsafe placeholder STUDYKING_ENCRYPTION_KEY detected.', type: ExceptionType.validation);
    }
    if (key.length < 32) {
      throw AppException(message: 'STUDYKING_ENCRYPTION_KEY is too short. Minimum length is 32 characters.', type: ExceptionType.validation);
    }
    final hasLetter = RegExp(r'[A-Za-z]').hasMatch(key);
    final hasDigit = RegExp(r'\d').hasMatch(key);
    if (!hasLetter || !hasDigit) {
      throw AppException(message: 'STUDYKING_ENCRYPTION_KEY must include letters and numbers.', type: ExceptionType.validation);
    }
    return key;
  }

  static String _normalizeKeyCandidate(String value) {
    final lower = value.normalized;
    return lower.replaceAll(RegExp(r'[^a-z0-9]+'), '');
  }

  /// Validates build-time configuration during startup.
  ///
  /// There is no authentication guard to enforce: the app intentionally has
  /// no in-app lock (see the class documentation).
  static void enforceStartupGuards() {
    BuildConfig.validateOrThrow();
  }
}
