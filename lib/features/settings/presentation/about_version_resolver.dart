import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:studyking/core/utils/logger.dart';

/// Resolves the version shown in the About dialog (#1877).
///
/// `PackageInfo.fromPlatform()` is a platform-channel round-trip that can
/// exceed the dialog's short budget on cold starts, desktop and web. The
/// first call starts the lookup; when it is too slow the caller renders a
/// neutral unknown label, but the lookup keeps running and its result is
/// cached, so a later open shows the real `version+buildNumber` instead of
/// a fabricated hardcoded version.
class AboutVersionResolver {
  AboutVersionResolver({
    Future<PackageInfo> Function()? loadPackageInfo,
    this.timeout = const Duration(milliseconds: 200),
  }) : _loadPackageInfo = loadPackageInfo ?? PackageInfo.fromPlatform;

  static final Logger _logger = const Logger('AboutVersionResolver');

  final Future<PackageInfo> Function() _loadPackageInfo;
  final Duration timeout;

  PackageInfo? _cached;
  Future<PackageInfo>? _inFlight;

  /// Returns `version+buildNumber`, or [unknownLabel] when package info is
  /// not available within [timeout] (or fails to load).
  Future<String> resolve(String unknownLabel) async {
    final cached = _cached;
    if (cached != null) return _format(cached, unknownLabel);

    final future = _inFlight ??= _loadPackageInfo();
    try {
      final info = await future.timeout(timeout);
      _cached = info;
      return _format(info, unknownLabel);
    } on TimeoutException {
      // Keep the in-flight future: it is still resolving and will be
      // cached for the next open instead of being restarted.
      _logger.w('Package info did not resolve within $timeout');
      return unknownLabel;
    } catch (e) {
      // A failed lookup is cleared so the next open retries it.
      _inFlight = null;
      _logger.w('Failed to get package info', e);
      return unknownLabel;
    }
  }

  String _format(PackageInfo info, String unknownLabel) =>
      info.version.isEmpty ? unknownLabel : '${info.version}+${info.buildNumber}';
}
