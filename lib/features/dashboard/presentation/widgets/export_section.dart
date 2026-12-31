import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/instrumentation_service.dart';
import 'package:studyking/core/services/progress_export_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/features/dashboard/providers/dashboard_providers.dart';
import 'package:studyking/features/settings/providers/settings_providers.dart';
import 'package:studyking/features/settings/services/data_backup_service.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/utils/share_origin.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/csv_encoding.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// What the backup export dialog promised the user (#1597).
///
/// The dialog copy is driven by this choice, so the exported box set always
/// matches what was promised: the settings box (API keys, model
/// configuration) is left out for [excludeSensitiveData] and kept for
/// [includeSensitiveData].
enum BackupSensitiveDataScope { excludeSensitiveData, includeSensitiveData }

class ExportSection extends ConsumerWidget {
  static final Logger _logger = const Logger('ExportSection');
  final String studentId;

  const ExportSection({super.key, required this.studentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracker = ref.watch(dashboardStudyProgressTrackerProvider);
    final instrumentation = ref.watch(dashboardInstrumentationServiceProvider);
    final exportService = ref.watch(dashboardExportServiceProvider);
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            l10n.exportComprehensiveReport,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: AppWeight.emphasis),
          ),
        ),
        const SizedBox(height: 4),
        Text(l10n.exportFullReportHint, style: _hintStyle(context)),
        const SizedBox(height: 12),
        // One filled button on the page with the cover, and it is up there.
        if (hasRoomBehind(context))
          OutlinedButton.icon(
            onPressed: () => _exportPDF(context, exportService, studentId),
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(l10n.exportPdf),
          )
        else
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => _exportPDF(context, exportService, studentId),
              icon: const Icon(Icons.picture_as_pdf),
              label: Text(l10n.exportPdf),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => _exportCSV(context, exportService, studentId),
              icon: const Icon(Icons.table_chart, size: AppIconSize.inline),
              label: Text(l10n.exportCsv),
            ),
            TextButton.icon(
              onPressed: () => _exportJSON(context, exportService, studentId),
              icon: const Icon(Icons.code, size: AppIconSize.inline),
              label: Text(l10n.labelJson),
            ),
          ],
        ),
        const Divider(height: 32),
        _heading(context, l10n.exportProgressOnlyTitle),
        const SizedBox(height: 4),
        Text(l10n.exportProgressOnlyHint, style: _hintStyle(context)),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => _exportProgressCSV(context, tracker, studentId),
          icon: const Icon(Icons.download, size: AppIconSize.inline),
          label: Text(l10n.exportProgressCsv),
        ),
        const Divider(height: 32),
        _heading(context, l10n.exportOtherTitle),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton.icon(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.sessionHistory),
              icon: const Icon(Icons.history, size: AppIconSize.inline),
              label: Text(l10n.sessionHistory),
            ),
            TextButton.icon(
              onPressed: () =>
                  _exportInstrumentation(context, instrumentation, studentId),
              icon: const Icon(Icons.analytics, size: AppIconSize.inline),
              label: Text(l10n.instrumentation),
            ),
            // The browser version has no backup, as Settings says.
            if (!kIsWeb)
              TextButton.icon(
                onPressed: () => _exportBackupDirect(context, ref),
                icon: const Icon(Icons.backup, size: AppIconSize.inline),
                label: Text(l10n.exportBackup),
              ),
          ],
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 8),
          Text(l10n.backupRestoreHint, style: _hintStyle(context)),
        ],
      ],
    );
  }

  Widget _heading(BuildContext context, String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(fontWeight: AppWeight.emphasis),
    ),
  );

  TextStyle? _hintStyle(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  Future<bool> _showExportConfirmation(
    BuildContext context,
    String title,
    String description,
    String details,
    String confirmLabel,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(description),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(
                  ctx,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: AppRadius.circularSm,
              ),
              child: Text(
                details,
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// Routes one share through [ShareHelper] and reports the outcome:
  /// a failed platform call and a dismissed/unavailable sheet get their
  /// message, a confirmed share shows [sharedMessage] when given.
  Future<void> _shareExport(
    BuildContext context,
    AppLocalizations l10n,
    ShareParams params, {
    String? sharedMessage,
  }) async {
    final shareResult = await ShareHelper.shareWithOutcome(params);
    if (!context.mounted) return;
    final message = shareResult.when(
      success: (outcome) => ShareHelper.outcomeMessage(
        l10n,
        outcome,
        sharedMessage: sharedMessage,
      ),
      failure: (error) {
        _logger.w('Share failed', error);
        return l10n.exportFailed(l10n.somethingWentWrong);
      },
    );
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _exportCSV(
    BuildContext context,
    ProgressExportService exportService,
    String studentId,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await _showExportConfirmation(
      context,
      l10n.exportCsv,
      l10n.exportCsvPrompt,
      l10n.exportCsvDetail,
      l10n.exportAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final csvResult = await exportService.exportComprehensiveCSV(
        studentId,
        l10n: l10n,
      );
      if (!context.mounted) return;
      if (csvResult.isFailure) {
        _logger.w('Comprehensive CSV export failed', csvResult.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
        );
        return;
      }
      final csv = csvResult.data!;
      await _shareExport(
        context,
        l10n,
        ShareParams(
          sharePositionOrigin: defaultSharePositionOrigin(),
          files: [
            XFile.fromData(
              csvBytes(csv),
              name:
                  'studyking_full_report_${DateTime.now().millisecondsSinceEpoch}.csv',
              mimeType: 'text/csv',
            ),
          ],
          text: l10n.comprehensiveReportExported,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      _logger.w('CSV export failed', e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
    }
  }

  Future<void> _exportPDF(
    BuildContext context,
    ProgressExportService exportService,
    String studentId,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await _showExportConfirmation(
      context,
      l10n.exportPdf,
      l10n.exportPdfPrompt,
      l10n.exportPdfDetail,
      l10n.exportAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final pdfResult = await exportService.exportComprehensivePDF(
        studentId,
        l10n,
      );
      if (!context.mounted) return;
      if (pdfResult.isFailure) {
        _logger.w('Comprehensive PDF export failed', pdfResult.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
        );
        return;
      }
      final pdfBytes = pdfResult.data!;
      await _shareExport(
        context,
        l10n,
        ShareParams(
          sharePositionOrigin: defaultSharePositionOrigin(),
          files: [
            XFile.fromData(
              Uint8List.fromList(pdfBytes),
              name:
                  'studyking_full_report_${DateTime.now().millisecondsSinceEpoch}.pdf',
              mimeType: 'application/pdf',
            ),
          ],
          text: l10n.comprehensiveReportExported,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      _logger.w('PDF export failed', e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
    }
  }

  Future<void> _exportJSON(
    BuildContext context,
    ProgressExportService exportService,
    String studentId,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await _showExportConfirmation(
      context,
      l10n.labelJson,
      l10n.exportJsonPrompt,
      l10n.exportJsonDetail,
      l10n.exportAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final jsonResult = await exportService.exportComprehensiveJSON(
        studentId,
        l10n,
      );
      if (!context.mounted) return;
      if (jsonResult.isFailure) {
        _logger.w('Comprehensive JSON export failed', jsonResult.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
        );
        return;
      }
      final jsonStr = jsonResult.data!;
      await _shareExport(
        context,
        l10n,
        ShareParams(
          sharePositionOrigin: defaultSharePositionOrigin(),
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(jsonStr)),
              name:
                  'studyking_full_report_${DateTime.now().millisecondsSinceEpoch}.json',
              mimeType: 'application/json',
            ),
          ],
          text: l10n.comprehensiveReportExported,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      _logger.w('JSON export failed', e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
    }
  }

  Future<void> _exportProgressCSV(
    BuildContext context,
    StudyProgressTracker tracker,
    String studentId,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await _showExportConfirmation(
      context,
      l10n.exportProgressCsv,
      l10n.exportProgressCsvPrompt,
      l10n.exportProgressCsvDetail,
      l10n.exportAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final csvResult = await tracker.exportProgressCSV(studentId);
      if (csvResult.isFailure) {
        if (!context.mounted) return;
        _logger.w('Progress CSV export failed', csvResult.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
        );
        return;
      }
      final csv = csvResult.data!;
      if (!context.mounted) return;
      await _shareExport(
        context,
        l10n,
        ShareParams(
          sharePositionOrigin: defaultSharePositionOrigin(),
          files: [
            XFile.fromData(
              csvBytes(csv),
              name:
                  'studyking_progress_${DateTime.now().millisecondsSinceEpoch}.csv',
              mimeType: 'text/csv',
            ),
          ],
          text: l10n.shareProgressReport,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      _logger.w('Progress CSV export failed', e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
    }
  }

  Future<void> _exportBackupDirect(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;

    // Ask what the backup should contain before collecting any box data.
    // The copy follows the selection so it never promises exclusion while
    // the chosen action would include the settings box (#1597).
    if (!context.mounted) return;
    final scope = await showDialog<BackupSensitiveDataScope>(
      context: context,
      builder: (ctx) {
        var excludeSensitive = true;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(l10n.exportBackup),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.backupContainsSensitiveData),
                CheckboxListTile(
                  value: excludeSensitive,
                  onChanged: (value) =>
                      setDialogState(() => excludeSensitive = value ?? true),
                  title: Text(l10n.excludeSensitiveData),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                if (excludeSensitive)
                  Text(
                    l10n.sensitiveDataWillBeExcluded,
                    style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        ctx,
                      ).colorScheme.errorContainer.withValues(alpha: 0.3),
                      borderRadius: AppRadius.circularSm,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: AppIconSize.inline,
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.apiKeyPlaintextWarning,
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  excludeSensitive
                      ? BackupSensitiveDataScope.excludeSensitiveData
                      : BackupSensitiveDataScope.includeSensitiveData,
                ),
                child: Text(l10n.exportBackup),
              ),
            ],
          ),
        );
      },
    );

    if (scope == null || !context.mounted) return;

    try {
      final backupService = ref.read(dataBackupServiceProvider);
      final snapshot = backupService.collectAllBoxData();
      if (snapshot.isFailure) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.backupExportFailedWithError(snapshot.error!)),
            ),
          );
        }
        return;
      }
      final boxData = snapshot.data!.boxData;

      // Exclude sensitive data if the user chose so: strip only credential
      // material, keeping the rest of the settings preferences (#2077), and
      // drop the profile PII box entirely (name, student id, learning goal -
      // #2262).
      if (scope == BackupSensitiveDataScope.excludeSensitiveData) {
        DataBackupService.stripSensitiveSettings(boxData);
        boxData.remove(HiveBoxNames.profile);
      }

      // Warn before sharing an incomplete backup instead of proceeding
      // silently (#2210).
      final skippedBoxes = snapshot.data!.skippedBoxes;
      if (skippedBoxes.isNotEmpty) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.exportBackup),
            content: Text(l10n.backupPartialWarning(skippedBoxes.join(', '))),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.exportBackup),
              ),
            ],
          ),
        );
        if (proceed != true || !context.mounted) return;
      }

      // Unreadable individual records are contained, but the user must know
      // before sharing a backup that silently misses them (#3326).
      final unreadableRecords = snapshot.data!.unreadableRecords;
      if (unreadableRecords.isNotEmpty) {
        final records = unreadableRecords.entries
            .map((entry) => '${entry.key}: ${entry.value.join(', ')}')
            .join('; ');
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(l10n.exportBackup),
            content: Text(l10n.backupUnreadableRecordsWarning(records)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.exportBackup),
              ),
            ],
          ),
        );
        if (proceed != true || !context.mounted) return;
      }

      final result = await backupService.exportAllData(boxData: boxData);
      if (result.isFailure) {
        if (context.mounted) {
          _logger.w('Dashboard backup export failed', result.error);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l10n.backupExportFailedWithError(
                  result.error ?? l10n.somethingWentWrong,
                ),
              ),
            ),
          );
        }
        return;
      }
      if (result.isSuccess && context.mounted) {
        final filePath = result.data!;
        final fileSize = await XFile(filePath).length();
        final shareText = buildBackupShareText(l10n: l10n, fileSize: fileSize);
        // The export lives in the temp directory; delete it once the
        // share completes so the full backup does not linger there. A
        // failed share keeps the file so the user can retry (#921).
        final shareResult = await backupService.shareBackupFileAndCleanup(
          filePath: filePath,
          share: () => ShareHelper.shareWithOutcome(
            ShareParams(
              sharePositionOrigin: defaultSharePositionOrigin(),
              files: [XFile(filePath)],
              text: shareText,
            ),
          ),
        );
        if (shareResult.isFailure) {
          _logger.w('Dashboard backup share failed', shareResult.error);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  l10n.backupExportFailedWithError(l10n.somethingWentWrong),
                ),
              ),
            );
          }
        } else if (context.mounted) {
          // Only a confirmed share is a completed backup; a dismissed sheet
          // or a platform that cannot report the outcome must not claim the
          // backup was exported (#1334).
          final message = ShareHelper.outcomeMessage(
            l10n,
            shareResult.data!,
            sharedMessage: l10n.backupExported,
          );
          if (message != null) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(message)));
          }
        }
      }
    } catch (e) {
      if (context.mounted) {
        _logger.w('Dashboard backup failed', e);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              l10n.backupExportFailedWithError(l10n.somethingWentWrong),
            ),
          ),
        );
      }
    }
  }

  Future<void> _exportInstrumentation(
    BuildContext context,
    InstrumentationService instrumentation,
    String studentId,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await _showExportConfirmation(
      context,
      l10n.instrumentation,
      l10n.exportInstrumentationPrompt,
      l10n.exportInstrumentationDetail,
      l10n.exportAction,
    );
    if (!confirmed || !context.mounted) return;
    try {
      final result = await instrumentation.getInstrumentationDashboard(
        studentId,
      );
      if (result.isFailure) {
        if (!context.mounted) return;
        _logger.w('Instrumentation fetch failed', result.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
        );
        return;
      }
      final data = result.data!;
      // formatInstrumentation builds a localized plain-text report, so it is
      // shared as .txt / text/plain; naming it .json made JSON tools reject
      // it (#591).
      final report = formatInstrumentation(data, l10n);
      final name =
          'studyking_instrumentation_${DateTime.now().millisecondsSinceEpoch}.txt';
      if (!context.mounted) return;
      await _shareExport(
        context,
        l10n,
        ShareParams(
          sharePositionOrigin: defaultSharePositionOrigin(),
          files: [
            XFile.fromData(
              Uint8List.fromList(utf8.encode(report)),
              name: name,
              mimeType: 'text/plain',
            ),
          ],
          // Native XFile.fromData ignores name when materializing the file.
          fileNameOverrides: [name],
          text: l10n.shareInstrumentationData,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      _logger.w('Instrumentation export failed', e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.exportFailed(l10n.somethingWentWrong))),
      );
    }
  }

  @visibleForTesting
  String formatInstrumentation(
    Map<String, dynamic> data,
    AppLocalizations l10n,
  ) {
    final buffer = StringBuffer();
    buffer.writeln(l10n.instrumentationDashboard);
    buffer.writeln(l10n.instrumentationGenerated(data['generatedAt'] ?? ''));
    buffer.writeln();

    final adherence = data['planAdherence'] as Map<String, dynamic>? ?? {};
    buffer.writeln(l10n.instrumentationPlanAdherence);
    adherence.forEach((k, v) => buffer.writeln('$k: $v'));
    buffer.writeln();

    final mastery = data['masteryImprovement'] as Map<String, dynamic>? ?? {};
    buffer.writeln(l10n.instrumentationMasteryImprovement);
    mastery.forEach((k, v) => buffer.writeln('$k: $v'));

    return buffer.toString();
  }
}

/// Builds the backup share text: localized title, locale-formatted date and
/// human-readable size (#379).
///
/// The date uses the student's locale ([AppLocalizations.localeName]) instead
/// of an ISO timestamp; [now] is injectable so the formatting is testable.
@visibleForTesting
String buildBackupShareText({
  required AppLocalizations l10n,
  required int fileSize,
  DateTime? now,
}) {
  final localeName = l10n.localeName;
  final sizeStr = fileSize > 1048576
      ? '${formatDecimal(fileSize / 1048576, localeName, maxFractionDigits: 1)} MB'
      : fileSize > 1024
      ? '${formatDecimal(fileSize / 1024, localeName, maxFractionDigits: 0)} KB'
      : '$fileSize B';
  return '${l10n.exportBackup} — '
      '${DateFormat.yMd(localeName).format(now ?? DateTime.now())} — $sizeStr';
}
