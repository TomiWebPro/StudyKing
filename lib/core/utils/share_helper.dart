import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../l10n/generated/app_localizations.dart';
import '../errors/result.dart';
import 'logger.dart';
import 'secret_redaction.dart';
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
  ///
  /// Where the platform share sheet cannot carry files at all
  /// (share_plus throws [UnimplementedError] for file shares on Linux),
  /// the first attached file is offered through a save-to-disk dialog
  /// instead, so an export is never silently lost (#3337). A completed
  /// save is reported as [ShareOutcome.shared] and a closed save dialog
  /// as [ShareOutcome.dismissed]; the [ShareOutcome] contract is
  /// unchanged.
  /// [saveFileName] names the file offered to the save dialog when the
  /// platform cannot share files; it defaults to the attached file's name
  /// (or `export` when the platform does not preserve one, as with
  /// in-memory `XFile.fromData` on IO).
  static Future<Result<ShareOutcome>> shareWithOutcome(
    ShareParams params, {
    FutureOr<void> Function()? cleanup,
    String? saveFileName,
  }) async {
    Result<ShareOutcome> result;
    try {
      final shareResult = await SharePlus.instance.share(params);
      result = Result.success(shareResult.outcome);
    } on UnimplementedError catch (e) {
      final files = params.files;
      if (files == null || files.isEmpty) {
        _logger.w('Share failed', e);
        result = Result.failure(e.toString());
      } else {
        _logger.w(
          'Share sheet cannot carry files on this platform; '
          'offering save-to-disk',
          e,
        );
        result = await _saveToDisk(
          files.first,
          preferredFileName: saveFileName,
        );
      }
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

  /// Offers [file] through the platform save dialog and writes it there.
  ///
  /// Returns [ShareOutcome.shared] once the user picked a location and
  /// [ShareOutcome.dismissed] when the dialog was closed without saving.
  static Future<Result<ShareOutcome>> _saveToDisk(
    XFile file, {
    String? preferredFileName,
  }) async {
    try {
      final Uint8List bytes = await file.readAsBytes();
      // XFile.name splits on the platform separator only, so a Windows path
      // ending in `dir/file` would keep `dir/` in the offered name.
      final name = preferredFileName ?? p.basename(file.name);
      final savedPath = await FilePicker.saveFile(
        fileName: name.isEmpty ? 'export' : name,
        bytes: bytes,
      );
      if (savedPath == null) {
        return Result.success(ShareOutcome.dismissed);
      }
      _logger.i('Saved export to ${redactPath(savedPath)}');
      return Result.success(ShareOutcome.shared);
    } catch (e) {
      _logger.w('Save-to-disk fallback failed', e);
      return Result.failure(e.toString());
    }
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
