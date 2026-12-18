import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Hand-written fake for the share_plus platform interface, in the same
/// shape as the results-screen test: [SharePlatform.instance] is swapped
/// before the first `SharePlus.instance` access so the shared helper can
/// be exercised without any plugin channel or mocking library.
class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> calls = [];
  ShareResultStatus status = ShareResultStatus.success;
  Object? error;

  @override
  Future<ShareResult> share(ShareParams params) async {
    if (error != null) throw error!;
    calls.add(params);
    return ShareResult('fake', status);
  }
}

void main() {
  late _FakeSharePlatform platform;

  setUpAll(() {
    // Must happen before the first `SharePlus.instance` access: the
    // singleton captures the platform lazily.
    platform = _FakeSharePlatform();
    SharePlatform.instance = platform;
  });

  setUp(() {
    platform.calls.clear();
    platform.status = ShareResultStatus.success;
    platform.error = null;
  });

  group('ShareHelper.shareWithOutcome', () {
    test('maps a confirmed share to ShareOutcome.shared', () async {
      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.shared);
      expect(platform.calls, hasLength(1));
      expect(platform.calls.single.text, 'results');
    });

    test('maps a dismissed sheet to ShareOutcome.dismissed', () async {
      platform.status = ShareResultStatus.dismissed;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.dismissed);
    });

    test('maps an unreportable platform to ShareOutcome.unavailable',
        () async {
      platform.status = ShareResultStatus.unavailable;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.unavailable);
    });

    test('returns a failure when the share platform throws', () async {
      platform.error = StateError('share unavailable');

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('runs cleanup after the share completes', () async {
      var cleanedUp = false;

      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
        cleanup: () async {
          cleanedUp = true;
        },
      );

      expect(result.data, ShareOutcome.shared);
      expect(cleanedUp, isTrue,
          reason: 'temp export files must not linger after a share (#2186)');
    });

    test('runs cleanup even when the share fails', () async {
      platform.error = StateError('share unavailable');
      var cleanedUp = false;

      await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
        cleanup: () async {
          cleanedUp = true;
        },
      );

      expect(cleanedUp, isTrue,
          reason: 'the temp file carries student data either way (#2186)');
    });

    test('a throwing cleanup does not lose the share outcome', () async {
      final result = await ShareHelper.shareWithOutcome(
        ShareParams(text: 'results'),
        cleanup: () async => throw StateError('delete failed'),
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, ShareOutcome.shared);
    });
  });

  group('ShareHelper.outcomeMessage', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    test('a confirmed share shows the caller success copy', () {
      expect(
        ShareHelper.outcomeMessage(
          l10n,
          ShareOutcome.shared,
          sharedMessage: 'Exported',
        ),
        'Exported',
      );
      expect(
        ShareHelper.outcomeMessage(l10n, ShareOutcome.shared),
        isNull,
        reason: 'callers without success copy stay silent on success',
      );
    });

    test('dismissed and unavailable always explain themselves', () {
      expect(
        ShareHelper.outcomeMessage(l10n, ShareOutcome.dismissed),
        l10n.exportCancelled,
      );
      expect(
        ShareHelper.outcomeMessage(l10n, ShareOutcome.unavailable),
        l10n.shareResultUnavailable,
      );
    });
  });
}
