import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:meta/meta.dart' show visibleForTesting;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/data/models/session_model.dart';
import '../../../core/errors/result.dart';
import '../../../core/utils/number_format_utils.dart';
import 'package:intl/intl.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../../core/utils/csv_encoding.dart';
import '../../../core/utils/pdf_fonts.dart';
import '../../../core/utils/share_origin.dart';
import '../../../core/utils/share_outcome.dart';
import '../../../core/utils/study_utils.dart';
import '../../../core/utils/logger.dart';

String _localizedSessionType(SessionType type, AppLocalizations l10n) {
  return switch (type) {
    SessionType.practice => l10n.sessionTypePractice,
    SessionType.focus => l10n.sessionTypeFocus,
    SessionType.tutoring => l10n.sessionTypeTutoring,
    SessionType.manual => l10n.sessionTypeManual,
  };
}

class SessionExportService {
  static final Logger _logger = const Logger('SessionExportService');

  static String _csvEscape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String sessionsToCSV(List<Session> sessions) {
    final buffer = StringBuffer();
    buffer.writeln('Session ID,Student ID,Subject,Type,Start Time,End Time,'
        'Duration (min),Planned Duration (min),Questions Answered,Correct,Accuracy (%)');

    for (final s in sessions) {
      final startStr = s.startTime.toUtc().toIso8601String();
      final endStr = s.endTime?.toUtc().toIso8601String() ?? '';
      final durationMin = (s.actualDurationMs / msPerMinute).toStringAsFixed(1);
      // Undefined, not zero: a session with no answered questions must not
      // read as "everything wrong" in spreadsheets. Matches the PDF's '-'
      // token (#2407); CSV stays invariant en for answered sessions.
      final accuracy = s.questionsAnswered > 0
          ? ((s.correctAnswers / s.questionsAnswered) * 100).toStringAsFixed(1)
          : '-';

      final plannedDuration = s.plannedDurationMinutes?.toString() ?? '';
      buffer.writeln(
        '${_csvEscape(s.id)},'
        '${_csvEscape(s.studentId)},'
        '${_csvEscape(s.subjectId ?? '')},'
        '${s.type.name},'
        '$startStr,'
        '$endStr,'
        '$durationMin,'
        '$plannedDuration,'
        '${s.questionsAnswered},'
        '${s.correctAnswers},'
        '$accuracy',
      );
    }

    return buffer.toString();
  }

  static List<Map<String, dynamic>> sessionsToJSON(
      List<Session> sessions) {
    return sessions.map((s) => s.toJson()).toList();
  }

  static Future<List<int>> sessionsToPDF(
    List<Session> sessions,
    AppLocalizations l10n, {
    Map<String, String> subjectNames = const {},
  }) async {
    final pdf = pw.Document(theme: await PdfFonts.theme());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              l10n.sessionHistoryExport,
              style: pw.TextStyle(
                fontSize: 24,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            '${l10n.total}: ${sessions.length}',
            style: const pw.TextStyle(fontSize: 14),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            '${l10n.totalTime}: ${_formatTotalDuration(sessions, l10n)}',
            style: const pw.TextStyle(fontSize: 14),
          ),
          pw.SizedBox(height: 20),
          if (sessions.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: ['#', l10n.subjects, l10n.date, l10n.duration,
                  l10n.correct, l10n.accuracy, l10n.sessionType],
              data: sessions.asMap().entries.map((entry) {
                final i = entry.key + 1;
                final s = entry.value;
                final date =
                    DateFormat.yMd(l10n.localeName).format(s.startTime);
                final dur = _formatDuration(s.actualDurationMs, l10n);
                final accuracy = s.questionsAnswered > 0
                    ? formatPercent((s.correctAnswers / s.questionsAnswered) * 100, l10n.localeName, minFractionDigits: 1, maxFractionDigits: 1)
                    : '-';
                return [
                  '$i',
                  // PDF is a user-facing document: show the subject name
                  // when resolved, falling back to the raw ID (#1119).
                  subjectNames[s.subjectId] ?? s.subjectId ?? '',
                  date,
                  dur,
                  '${formatDecimal(s.correctAnswers.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}/${formatDecimal(s.questionsAnswered.toDouble(), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)}',
                  accuracy,
                  _localizedSessionType(s.type, l10n),
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
              // Note: pdf/widgets.dart pw.Alignment only supports centerLeft/centerRight.
              // For RTL support, this would need centerStart/centerEnd once the library adds it.
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.centerRight,
                4: pw.Alignment.centerRight,
                5: pw.Alignment.centerRight,
                6: pw.Alignment.centerLeft,
              },
            ),
          if (sessions.isEmpty)
            pw.Center(
              child: pw.Padding(
                padding: const pw.EdgeInsets.only(top: 40),
                child: pw.Text(
                  l10n.noSessionsYet,
                  style: pw.TextStyle(
                    fontSize: 14,
                    color: PdfColors.grey500,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return pdf.save();
  }

  static String _formatTotalDuration(List<Session> sessions, AppLocalizations l10n) {
    final totalMs = sessions.fold<int>(0, (sum, s) => sum + s.actualDurationMs);
    // Keep every unit the total contains: truncating to whole minutes
    // printed a 59-second total as "0m" even though the per-row durations
    // show seconds (#1499).
    final hours = totalMs ~/ (msPerMinute * 60);
    final minutes = (totalMs % (msPerMinute * 60)) ~/ msPerMinute;
    final seconds = (totalMs % msPerMinute) ~/ msPerSecond;
    if (hours > 0) {
      return '${l10n.durationHours(hours)} ${l10n.durationMinutes(minutes)} ${l10n.durationSeconds(seconds)}';
    }
    if (minutes > 0) {
      return '${l10n.durationMinutes(minutes)} ${l10n.durationSeconds(seconds)}';
    }
    return l10n.durationSeconds(seconds);
  }

  static String _formatDuration(int ms, AppLocalizations l10n) {
    final minutes = ms ~/ msPerMinute;
    final seconds = (ms % msPerMinute) ~/ msPerSecond;
    if (minutes > 0) {
      return '${l10n.durationMinutes(minutes)} ${l10n.durationSeconds(seconds)}';
    }
    return l10n.durationSeconds(seconds);
  }

  /// The bytes every CSV consumer receives: the written file and the web
  /// share both carry a UTF-8 BOM so Excel detects the encoding (#2406).
  @visibleForTesting
  static Uint8List sessionsCsvBytes(List<Session> sessions) =>
      csvBytes(sessionsToCSV(sessions));

  @visibleForTesting
  static Future<Result<File>> writeCSVFile(
    List<Session> sessions,
    String filename, {
    Directory? directory,
  }) async {
    if (kIsWeb) {
      return Result.failure('File operations are not supported on web');
    }
    try {
      final dir = directory ?? await getTemporaryDirectory();
      final file = File('${dir.path}/$filename.csv');
      await file.writeAsBytes(sessionsCsvBytes(sessions));
      return Result.success(file);
    } catch (e) {
      _logger.w('Failed to write CSV file', e);
      return Result.failure(e.toString());
    }
  }

  @visibleForTesting
  static Future<Result<File>> writeJSONFile(
    List<Session> sessions,
    String filename, {
    Directory? directory,
  }) async {
    if (kIsWeb) {
      return Result.failure('File operations are not supported on web');
    }
    try {
      final json = jsonEncode(sessionsToJSON(sessions));
      final dir = directory ?? await getTemporaryDirectory();
      final file = File('${dir.path}/$filename.json');
      await file.writeAsString(json);
      return Result.success(file);
    } catch (e) {
      _logger.w('Failed to write JSON file', e);
      return Result.failure(e.toString());
    }
  }

  @visibleForTesting
  static Future<Result<File>> writePDFFile(
    List<Session> sessions,
    String filename,
    AppLocalizations l10n, {
    Map<String, String> subjectNames = const {},
    Directory? directory,
  }) async {
    if (kIsWeb) {
      return Result.failure('File operations are not supported on web');
    }
    try {
      final pdfBytes = await sessionsToPDF(sessions, l10n, subjectNames: subjectNames);
      final dir = directory ?? await getTemporaryDirectory();
      final file = File('${dir.path}/$filename.pdf');
      await file.writeAsBytes(pdfBytes);
      return Result.success(file);
    } catch (e) {
      _logger.w('Failed to write PDF file', e);
      return Result.failure(e.toString());
    }
  }

  /// Exported files carry student PII and live in shared temp storage
  /// (e.g. /tmp on Linux), so they are removed as soon as the share sheet
  /// completes or fails (#2186).
  static Future<void> _deleteTempFile(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      _logger.w('Failed to delete temporary export file', e);
    }
  }

  static Future<Result<ShareOutcome>> shareCSV(
    List<Session> sessions,
    String filename, {
    required AppLocalizations l10n,
    Rect? sharePositionOrigin,
    @visibleForTesting Directory? directory,
  }) async {
    final origin = sharePositionOrigin ?? defaultSharePositionOrigin();
    if (kIsWeb) {
      try {
        final shareResult = await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(sessionsCsvBytes(sessions), name: '$filename.csv', mimeType: 'text/csv'),
            ],
            text: l10n.shareSessionsText,
            sharePositionOrigin: origin,
          ),
        );
        return Result.success(shareResult.outcome);
      } catch (e) {
        _logger.w('Failed to share CSV on web', e);
        return Result.failure(e.toString());
      }
    }
    final writeResult = await writeCSVFile(sessions, filename, directory: directory);
    if (writeResult.isFailure) {
      return Result.failure(writeResult.error);
    }
    final file = writeResult.data!;
    try {
      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: l10n.shareSessionsText,
          sharePositionOrigin: origin,
        ),
      );
      return Result.success(shareResult.outcome);
    } catch (e) {
      _logger.w('Failed to share CSV file', e);
      return Result.failure(e.toString());
    } finally {
      await _deleteTempFile(file);
    }
  }

  static Future<Result<ShareOutcome>> shareJSON(
    List<Session> sessions,
    String filename, {
    required AppLocalizations l10n,
    Rect? sharePositionOrigin,
    @visibleForTesting Directory? directory,
  }) async {
    final origin = sharePositionOrigin ?? defaultSharePositionOrigin();
    if (kIsWeb) {
      try {
        final json = jsonEncode(sessionsToJSON(sessions));
        final shareResult = await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                Uint8List.fromList(utf8.encode(json)),
                name: '$filename.json',
                mimeType: 'application/json',
              ),
            ],
            text: l10n.shareSessionsText,
            sharePositionOrigin: origin,
          ),
        );
        return Result.success(shareResult.outcome);
      } catch (e) {
        _logger.w('Failed to share JSON on web', e);
        return Result.failure(e.toString());
      }
    }
    final writeResult = await writeJSONFile(sessions, filename, directory: directory);
    if (writeResult.isFailure) {
      return Result.failure(writeResult.error);
    }
    final file = writeResult.data!;
    try {
      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: l10n.shareSessionsText,
          sharePositionOrigin: origin,
        ),
      );
      return Result.success(shareResult.outcome);
    } catch (e) {
      _logger.w('Failed to share JSON file', e);
      return Result.failure(e.toString());
    } finally {
      await _deleteTempFile(file);
    }
  }

  static Future<Result<ShareOutcome>> sharePDF(
    List<Session> sessions,
    String filename,
    AppLocalizations l10n, {
    Map<String, String> subjectNames = const {},
    AppLocalizations? shareL10n,
    Rect? sharePositionOrigin,
    @visibleForTesting Directory? directory,
  }) async {
    final origin = sharePositionOrigin ?? defaultSharePositionOrigin();
    if (kIsWeb) {
      try {
        final pdfBytes = await sessionsToPDF(sessions, l10n, subjectNames: subjectNames);
        final shareResult = await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                Uint8List.fromList(pdfBytes),
                name: '$filename.pdf',
                mimeType: 'application/pdf',
              ),
            ],
            text: shareL10n?.shareSessionsText ?? l10n.shareSessionsText,
            sharePositionOrigin: origin,
          ),
        );
        return Result.success(shareResult.outcome);
      } catch (e) {
        _logger.w('Failed to share PDF on web', e);
        return Result.failure(e.toString());
      }
    }
    final writeResult = await writePDFFile(sessions, filename, l10n, subjectNames: subjectNames, directory: directory);
    if (writeResult.isFailure) {
      return Result.failure(writeResult.error);
    }
    final file = writeResult.data!;
    try {
      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: shareL10n?.shareSessionsText ?? l10n.shareSessionsText,
          sharePositionOrigin: origin,
        ),
      );
      return Result.success(shareResult.outcome);
    } catch (e) {
      _logger.w('Failed to share PDF file', e);
      return Result.failure(e.toString());
    } finally {
      await _deleteTempFile(file);
    }
  }
}
