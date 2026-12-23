/// Stable, machine-readable codes for failures raised by the data layer.
///
/// The data layer never builds user-facing English prose. It returns a
/// [DataFailure] (code + parameters) inside a `Result`, and the UI resolves
/// it to a localized message (see `dataFailureMessage` in
/// `lib/core/utils/localization_helpers.dart`). Technical exception text is
/// kept in [DataFailure.technicalDetail] for logs only.
enum DataFailureCode {
  // Storage / Hive.
  storageNotOpen,
  storageInit,
  storagePut,
  storageGet,
  storageGetAll,
  storageDelete,
  storageMigrationFailed,

  // Domain rules.
  duplicateNudge,
  nudgeDailyCapReached,
  adherenceReadFailed,
  parentTopicNotFound,

  // Extraction engines.
  fileReadFailed,
  invalidDocument,
  noTextFound,
  ocrEngineUnavailable,
  ocrEngineFailed,
  llmUnavailable,
  llmFailed,
  audioChunkFailed,

  // Backup / restore.
  unsupportedBackupBox,
  missingBackupKey,
  invalidBackupKey,
  duplicateBackupKey,
  invalidBackupRecord,
  invalidBackupFormat,
  backupFileNotFound,
  backupRestoreFailed,
  backupNotSupportedOnWeb,
  backupPasswordRequired,
  backupDecryptionFailed,
  invalidBackupFilename,
  exportFailed,

  // Catch-all for an unexpected exception in the data layer.
  unknown,
}

/// A structured data-layer failure: a stable [code] plus typed [params].
///
/// Equality ignores [technicalDetail] so two failures with the same meaning
/// compare equal regardless of the exception text they were built from.
class DataFailure {
  final DataFailureCode code;

  /// Values referenced by the localized message (byte sizes, box names,
  /// limits, ...). Only primitive values belong here.
  final Map<String, Object?> params;

  /// Exception text for logs and diagnostics. Never rendered to the user.
  final String? technicalDetail;

  const DataFailure(
    this.code, {
    this.params = const {},
    this.technicalDetail,
  });

  /// Compact, non-localized description for log lines.
  String get debugDescription => technicalDetail == null
      ? code.name
      : '${code.name}: $technicalDetail';

  @override
  bool operator ==(Object other) {
    if (other is! DataFailure || other.code != code) return false;
    if (other.params.length != params.length) return false;
    for (final entry in params.entries) {
      if (!other.params.containsKey(entry.key) ||
          other.params[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        code,
        Object.hashAllUnordered(
          params.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );

  @override
  String toString() => 'DataFailure($debugDescription)';
}
