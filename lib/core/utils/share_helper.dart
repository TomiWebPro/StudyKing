import 'dart:async';

import 'package:share_plus/share_plus.dart';

import '../../l10n/generated/app_localizations.dart';
import '../errors/result.dart';
import 'logger.dart';
import 'share_outcome.dart';

/// The app's single share entry point.
///
/// Every `SharePlus.instance.share` call goes through
/// [shareWithOutcome] so the platform status is mapped onto
/// [ShareOutcome] in one place instead of each screen re-implementing -
/// or silently dropping - the result (#2460, #1334).
class ShareHelper {
  static final Logger _logger = const Logger('ShareHelper');

  /// Shares [params] and reports what the platform said about the
  /// finished interaction.
  ///
  /// [cleanup] runs once the interaction is over (shared, dismissed,
  /// unavailable or failed) so temporary export files - which carry
  /// student data - do not linger in shared temp storage (#2186).
  /// Callers that must keep the file for a retry on failure (backups,
  /// #921) omit [cleanup] and delete it themselves after a successful
  /// share.
  static Future<Result<ShareOutcome>> shareWithOutcome(
    ShareParams params, {
    FutureOr<void> Function()? cleanup,
  }) async {
    Result<ShareOutcome> result;
    try {
      final shareResult = await SharePlus.instance.share(params);
      result = Result.success(shareResult.outcome);
    } catch (e) {
      _logger.w('Share failed', e);
      result = Result.failure(e.toString());
    }
    if (cleanup != null) {
      try {
        await cleanup();
      } catch (e) {
        _logger.w('Share cleanup failed', e);
      }
    }
    return result;
  }

  /// The one [ShareOutcome] to l10n mapping every share UI uses.
  ///
  /// Only a confirmed share may show [sharedMessage]; a dismissed sheet
  /// exported nothing and an unavailable status means the platform
  /// cannot report what happened - neither is a success (#1334).
  static String? outcomeMessage(
    AppLocalizations l10n,
    ShareOutcome outcome, {
    String? sharedMessage,
  }) =>
      switch (outcome) {
        ShareOutcome.shared => sharedMessage,
        ShareOutcome.dismissed => l10n.exportCancelled,
        ShareOutcome.unavailable => l10n.shareResultUnavailable,
      };
}
