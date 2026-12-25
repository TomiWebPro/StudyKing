import 'app_build_config.dart';

/// Build-time security configuration.
///
/// StudyKing deliberately has **no in-app lock screen, PIN or biometric
/// gate**. Earlier versions exposed `requireAuthentication`/`sessionTimeout`
/// flags that claimed such a control, but nothing in the app enforced them
/// (#1504), so they were removed. Access control is delegated to the device
/// lock, and data at rest is protected by the Hive encryption key kept in
/// secure storage (see `docs/storage.md`).
///
/// The Hive key is generated at first run and stored in secure storage
/// (`HiveInitializer`), so there is no build-time encryption key to validate
/// here (#1185).
class SecurityConfig {
  const SecurityConfig._();

  /// Validates build-time configuration during startup.
  ///
  /// There is no authentication guard to enforce: the app intentionally has
  /// no in-app lock (see the class documentation).
  static void enforceStartupGuards() {
    BuildConfig.validateOrThrow();
  }
}
