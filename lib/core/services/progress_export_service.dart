import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/csv_encoding.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/pdf_fonts.dart';
import 'package:studyking/core/utils/share_origin.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ProgressExportService {
  static final Logger _logger = const Logger('ProgressExportService');

  static const Map<String, dynamic> _defaultOverallStats = {
    'totalAttempts': 0,
    'correctAttempts': 0,
    'accuracy': 0.0,
    'avgTimePerQuestion': 0.0,
    'totalStudyTimeHours': 0.0,
    'weeklyActivity': 0,
    'dailyActivity': 0,
    'topicsStudied': 0,
  };

  final StudyProgressTracker _tracker;
  final MasteryGraphService _masteryService;
  final AttemptRepository _attemptRepo;

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '0') ?? 0.0;
  }

  ProgressExportService({
    required StudyProgressTracker tracker,
    required MasteryGraphService masteryService,
    required AttemptRepository attemptRepo,
  })  : _tracker = tracker,
        _masteryService = masteryService,
        _attemptRepo = attemptRepo;

  Future<Result<String>> exportComprehensiveJSON(String studentId, AppLocalizations l10n) async {
    return Result.capture(() async {
      final overallStatsResult = await _tracker.getOverallStats(studentId);
      if (overallStatsResult.isFailure) {
        _logger.w('getOverallStats failed for $studentId: ${overallStatsResult.error}');
      }
      final overallStats = overallStatsResult.data ?? _defaultOverallStats;
      final masteryResult = await _masteryService.getAllTopicMastery(studentId);
      if (masteryResult.isFailure) {
        _logger.w('getAllTopicMastery failed for $studentId: ${masteryResult.error}');
      }
      final masteryStates =
          masteryResult.isSuccess ? masteryResult.data! : <MasteryState>[];
      final attemptsResult = await _attemptRepo.getByStudent(studentId);
      if (attemptsResult.isFailure) {
        _logger.w('getByStudent attempts failed for $studentId: ${attemptsResult.error}');
      }
      final attempts = attemptsResult.data ?? [];
      final badgesResult = await _tracker.getBadges(studentId);
      if (badgesResult.isFailure) {
        _logger.w('getBadges failed for $studentId: ${badgesResult.error}');
      }
      final badges = badgesResult.data ?? [];

      return jsonEncode({
        'exportDate': DateTime.now().toIso8601String(),
        'overallStats': overallStats,
        'topicMastery': masteryStates.map((ms) => ms.toJson()).toList(),
        'attempts': attempts.map((a) => {
          'questionId': a.questionId,
          'subjectId': a.subjectId,
          'isCorrect': a.isCorrect,
          'timeSpentMs': a.timeSpentMs,
          'timestamp': a.timestamp.toIso8601String(),
        }).toList(),
        'badges': badges,
      });
    }, context: 'exportComprehensiveJSON');
  }

  Future<Result<String>> exportComprehensiveCSV(
    String studentId, {
    AppLocalizations? l10n,
  }) async {
    return Result.capture(() async {
      final overallStatsResult = await _tracker.getOverallStats(studentId);
      if (overallStatsResult.isFailure) {
        _logger.w('getOverallStats failed for $studentId: ${overallStatsResult.error}');
      }
      final overallStats = overallStatsResult.data ?? _defaultOverallStats;
      final masteryResult = await _masteryService.getAllTopicMastery(studentId);
      if (masteryResult.isFailure) {
        _logger.w('getAllTopicMastery failed for $studentId: ${masteryResult.error}');
      }
      final masteryStates =
          masteryResult.isSuccess ? masteryResult.data! : <MasteryState>[];
      final attemptsResult = await _attemptRepo.getByStudent(studentId);
      if (attemptsResult.isFailure) {
        _logger.w('getByStudent attempts failed for $studentId: ${attemptsResult.error}');
      }
      final attempts = attemptsResult.data ?? [];
      final badgesResult = await _tracker.getBadges(studentId);
      if (badgesResult.isFailure) {
        _logger.w('getBadges failed for $studentId: ${badgesResult.error}');
      }
      final badges = badgesResult.data ?? [];
      final trendResult = await _tracker.getWeeklyTrend(4, studentId: studentId);
      if (trendResult.isFailure) {
        _logger.w('getWeeklyTrend failed for $studentId: ${trendResult.error}');
      }
      final trend = trendResult.data ?? [];

      final buffer = StringBuffer();

      buffer.writeln('=== Overall Statistics ===');
      buffer.writeln(
          'Total Attempts,Correct,Accuracy (%),Avg Time (s),Total Hours,Weekly Activity,Daily Activity,Topics Studied');
      buffer.writeln(
          '${overallStats['totalAttempts']},${overallStats['correctAttempts']},${overallStats['accuracy']},${_toDouble(overallStats['avgTimePerQuestion'])},${_toDouble(overallStats['totalStudyTimeHours']).toStringAsFixed(1)},${overallStats['weeklyActivity']},${overallStats['dailyActivity']},${overallStats['topicsStudied']}');

      buffer.writeln();
      buffer.writeln('=== Topic Mastery ===');
      buffer.writeln(
          'Topic ID,Total Attempts,Correct,Accuracy (%),Mastery Level,Last Practiced,Review Urgency (%)');
      for (final ms in masteryStates) {
        final level = _masteryLevelLabelEn(ms.masteryLevel);
        buffer.writeln(
            '${_csvCell(ms.topicId)},${ms.totalAttempts},${ms.correctAttempts},${(ms.accuracy * 100).toStringAsFixed(1)}%,$level,${ms.lastAttempt.toIso8601String()},${(ms.reviewUrgency * 100).toStringAsFixed(0)}%');
      }

      buffer.writeln();
      buffer.writeln('=== All Attempts ===');
      buffer.writeln(
          'Question ID,Subject ID,Correct,Time (s),Timestamp');
      for (final a in attempts) {
        buffer.writeln(
            '${_csvCell(a.questionId)},${_csvCell(a.subjectId)},${a.isCorrect},${a.timeSpentMs ~/ msPerSecond},${a.timestamp.toIso8601String()}');
      }

      buffer.writeln();
      buffer.writeln('=== Weekly Trend ===');
      buffer.writeln(
          'Week,Attempts,Accuracy (%),Improvement (%)');
      for (final t in trend) {
        buffer.writeln(
            '${t['week']}-W${t['weekNumber']},${t['attempts']},${t['accuracy']},${t['improvement']}');
      }

      buffer.writeln();
      buffer.writeln('=== Badges ===');
      buffer.writeln(
          'Badge Name,Description,Date Unlocked');
      for (final b in badges) {
        buffer.writeln(
            '${_csvQuoted(b['name'])},${_csvQuoted(b['description'])},${_csvQuoted(b['unlockedAt'])}');
      }

      return buffer.toString();
    }, context: 'exportComprehensiveCSV');
  }

  /// RFC 4180 cell: quoted (with inner quotes doubled) only when the value
  /// contains a separator, quote or line break, so ids imported verbatim
  /// from CSV cannot shift the columns (#590).
  static String _csvCell(Object? value) {
    final text = value?.toString() ?? '';
    if (text.contains(',') ||
        text.contains('"') ||
        text.contains('\n') ||
        text.contains('\r')) {
      return _csvQuoted(text);
    }
    return text;
  }

  /// Always-quoted RFC 4180 cell with embedded quotes doubled (#590).
  static String _csvQuoted(Object? value) =>
      '"${(value?.toString() ?? '').replaceAll('"', '""')}"';

  /// Invariant English mastery-level labels for CSV exports.
  ///
  /// CSV is data, not display, so it must stay locale-independent
  /// (AGENTS.md i18n convention) — never localize this column.
  String _masteryLevelLabelEn(MasteryLevel level) {
    return switch (level) {
      MasteryLevel.novice => 'Novice',
      MasteryLevel.browsing => 'Browsing',
      MasteryLevel.developing => 'Developing',
      MasteryLevel.proficient => 'Proficient',
      MasteryLevel.expert => 'Expert',
    };
  }

  /// Renders the "Recent Activity" date range for the comprehensive PDF,
  /// oldest → newest. Attempts are sorted by timestamp first so the label
  /// stays correct even if the repository changes its iteration order.
  static String dateRangeLabel(
    List<StudentAttempt> attempts,
    AppLocalizations l10n,
  ) {
    final sorted = List<StudentAttempt>.of(attempts)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return l10n.pdfDateRange(
      DateFormat.yMd(l10n.localeName).format(sorted.first.timestamp.toLocal()),
      DateFormat.yMd(l10n.localeName).format(sorted.last.timestamp.toLocal()),
    );
  }

  Future<Result<List<int>>> exportComprehensivePDF(
    String studentId,
    AppLocalizations l10n,
  ) async {
    return Result.capture(() async {
    final overallStatsResult = await _tracker.getOverallStats(studentId);
    if (overallStatsResult.isFailure) {
      _logger.w('getOverallStats failed for $studentId: ${overallStatsResult.error}');
    }
    final overallStats = overallStatsResult.data ?? _defaultOverallStats;
    final masteryResult = await _masteryService.getAllTopicMastery(studentId);
    if (masteryResult.isFailure) {
      _logger.w('getAllTopicMastery failed for $studentId: ${masteryResult.error}');
    }
    final masteryStates =
        masteryResult.isSuccess ? masteryResult.data! : <MasteryState>[];
    final attemptsResult = await _attemptRepo.getByStudent(studentId);
    if (attemptsResult.isFailure) {
      _logger.w('getByStudent attempts failed for $studentId: ${attemptsResult.error}');
    }
    final attempts = attemptsResult.data ?? [];
    final badgesResult = await _tracker.getBadges(studentId);
    if (badgesResult.isFailure) {
      _logger.w('getBadges failed for $studentId: ${badgesResult.error}');
    }
    final badges = badgesResult.data ?? [];

    final pdf = pw.Document(theme: await PdfFonts.theme());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Header(
            level: 0,
            child: pw.Text(
              l10n.pdfProgressReport,
              style: pw.TextStyle(
                fontSize: 24,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            l10n.pdfGenerated(localizedDateTime(DateTime.now(), l10n.localeName)),
            style: pw.TextStyle(fontSize: 11, color: PdfColors.grey600),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            l10n.pdfStudentId(studentId),
            style: pw.TextStyle(fontSize: 11, color: PdfColors.grey600),
          ),
          pw.SizedBox(height: 24),

          pw.Header(
            level: 1,
            child: pw.Text(l10n.pdfOverallStatistics),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: [l10n.pdfMetric, l10n.pdfValue],
            data: [
              [l10n.csvColTotalAttempts, '${overallStats['totalAttempts']}'],
              [l10n.correctAnswers, '${overallStats['correctAttempts']}'],
              [l10n.accuracy, formatPercent(double.tryParse('${overallStats['accuracy']}') ?? 0, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)],
              [l10n.avgTime, '${formatDecimal(_toDouble(overallStats['avgTimePerQuestion']), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 1)}s'],
              [l10n.totalStudyTime, '${formatDecimal(_toDouble(overallStats['totalStudyTimeHours']), l10n.localeName, minFractionDigits: 1, maxFractionDigits: 1)}h'],
              [l10n.csvColWeeklyActivity, '${overallStats['weeklyActivity']}'],
              [l10n.csvColDailyActivity, '${overallStats['dailyActivity']}'],
              [l10n.csvColTopicsStudied, '${overallStats['topicsStudied']}'],
            ],
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 10,
            ),
            cellStyle: pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColors.grey300,
            ),
          ),
          pw.SizedBox(height: 24),

          pw.Header(
            level: 1,
            child: pw.Text(l10n.pdfTopicMasteryBreakdown),
          ),
          pw.SizedBox(height: 8),
          if (masteryStates.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: [
                l10n.pdfTableTopic,
                l10n.pdfTableAttempts,
                l10n.csvColCorrect,
                l10n.accuracy,
                l10n.pdfTableLevel,
                l10n.csvColReviewUrgency,
              ],
              data: masteryStates.map((ms) {
                final level = switch (ms.masteryLevel) {
                  MasteryLevel.novice => l10n.masteryLevelNovice,
                  MasteryLevel.browsing => l10n.masteryLevelBrowsing,
                  MasteryLevel.developing => l10n.masteryLevelDeveloping,
                  MasteryLevel.proficient => l10n.masteryLevelProficient,
                  MasteryLevel.expert => l10n.masteryLevelExpert,
                };
                return [
                  ms.topicId,
                  '${ms.totalAttempts}',
                  '${ms.correctAttempts}',
                  formatPercent(ms.accuracy * 100, l10n.localeName, minFractionDigits: 1, maxFractionDigits: 1),
                  level,
                  formatPercent(ms.reviewUrgency * 100, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0),
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              cellStyle: pw.TextStyle(fontSize: 8),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
            ),
          if (masteryStates.isEmpty)
            pw.Text(
              l10n.pdfNoMasteryData,
              style: const pw.TextStyle(
                fontSize: 11,
                color: PdfColors.grey500,
              ),
            ),
          pw.SizedBox(height: 24),

          pw.Header(
            level: 1,
            child: pw.Text(l10n.pdfBadgesEarned),
          ),
          pw.SizedBox(height: 8),
          if (badges.isNotEmpty)
            pw.TableHelper.fromTextArray(
              headers: [
                l10n.csvColBadgeName,
                l10n.csvColBadgeDescription,
                l10n.csvColDateUnlocked,
              ],
              data: badges.map((b) {
                return [
                  '${b['name']}',
                  '${b['description']}',
                  '${b['unlockedAt']}',
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
              cellStyle: pw.TextStyle(fontSize: 9),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
            ),
          if (badges.isEmpty)
            pw.Text(
              l10n.pdfNoBadges,
              style: const pw.TextStyle(
                fontSize: 11,
                color: PdfColors.grey500,
              ),
            ),
          pw.SizedBox(height: 24),

          pw.Header(
            level: 1,
            child: pw.Text(l10n.pdfRecentActivitySummary),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            l10n.pdfTotalAttemptsRecorded(attempts.length),
            style: const pw.TextStyle(fontSize: 11),
          ),
          if (attempts.isNotEmpty) ...[
            pw.SizedBox(height: 4),
            pw.Text(
              dateRangeLabel(attempts, l10n),
              style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey600),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              l10n.pdfCorrectFraction(
                attempts.where((a) => a.isCorrect).length,
                attempts.length,
              ),
              style: const pw.TextStyle(fontSize: 11),
            ),
          ],
        ],
      ),
    );

    return pdf.save();
    }, context: 'exportComprehensivePDF');
  }

  Future<Result<ShareOutcome>> shareComprehensiveCSV(
    String studentId,
    String filename,
    AppLocalizations l10n, {
    Rect? sharePositionOrigin,
  }) async {
    final csvResult = await exportComprehensiveCSV(studentId, l10n: l10n);
    if (csvResult.isFailure) {
      _logger.w(
          'exportComprehensiveCSV failed for $studentId: ${csvResult.error}');
      return Result.failure(csvResult.error ?? 'Failed to export CSV');
    }
    try {
      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(csvBytes(csvResult.data!), name: '$filename.csv', mimeType: 'text/csv'),
          ],
          text: l10n.pdfProgressReport,
          sharePositionOrigin:
              sharePositionOrigin ?? defaultSharePositionOrigin(),
        ),
      );
      return Result.success(shareResult.outcome);
    } catch (e) {
      _logger.w('Failed to share CSV for $studentId: $e', e);
      return Result.failure('Failed to share CSV: $e');
    }
  }

  Future<Result<ShareOutcome>> shareComprehensiveJSON(
    String studentId,
    String filename,
    AppLocalizations l10n, {
    Rect? sharePositionOrigin,
  }) async {
    return Result.capture(() async {
      final overallStatsResult = await _tracker.getOverallStats(studentId);
      if (overallStatsResult.isFailure) {
        _logger.w('getOverallStats failed for $studentId: ${overallStatsResult.error}');
      }
      final overallStats = overallStatsResult.data ?? _defaultOverallStats;
      final masteryResult = await _masteryService.getAllTopicMastery(studentId);
      if (masteryResult.isFailure) {
        _logger.w('getAllTopicMastery failed for $studentId: ${masteryResult.error}');
      }
      final masteryStates =
          masteryResult.isSuccess ? masteryResult.data! : <MasteryState>[];
      final attemptsResult = await _attemptRepo.getByStudent(studentId);
      if (attemptsResult.isFailure) {
        _logger.w('getByStudent attempts failed for $studentId: ${attemptsResult.error}');
      }
      final attempts = attemptsResult.data ?? [];
      final badgesResult = await _tracker.getBadges(studentId);
      if (badgesResult.isFailure) {
        _logger.w('getBadges failed for $studentId: ${badgesResult.error}');
      }
      final badges = badgesResult.data ?? [];

      final json = jsonEncode({
        'exportDate': DateTime.now().toIso8601String(),
        'overallStats': overallStats,
        'topicMastery': masteryStates.map((ms) => ms.toJson()).toList(),
        'attempts': attempts.map((a) => {
          'questionId': a.questionId,
          'subjectId': a.subjectId,
          'isCorrect': a.isCorrect,
          'timeSpentMs': a.timeSpentMs,
          'timestamp': a.timestamp.toIso8601String(),
        }).toList(),
        'badges': badges,
      });

      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList(utf8.encode(json)), name: '$filename.json', mimeType: 'application/json'),
          ],
          text: l10n.pdfProgressReport,
          sharePositionOrigin:
              sharePositionOrigin ?? defaultSharePositionOrigin(),
        ),
      );
      return shareResult.outcome;
    }, context: 'shareComprehensiveJSON');
  }

  Future<Result<ShareOutcome>> shareComprehensivePDF(
    String studentId,
    String filename,
    AppLocalizations l10n, {
    Rect? sharePositionOrigin,
  }) async {
    final pdfResult = await exportComprehensivePDF(studentId, l10n);
    if (pdfResult.isFailure) {
      _logger.w(
          'exportComprehensivePDF failed for $studentId: ${pdfResult.error}');
      return Result.failure(pdfResult.error ?? 'Failed to export PDF');
    }
    try {
      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList(pdfResult.data!), name: '$filename.pdf', mimeType: 'application/pdf'),
          ],
          text: l10n.pdfProgressReport,
          sharePositionOrigin:
              sharePositionOrigin ?? defaultSharePositionOrigin(),
        ),
      );
      return Result.success(shareResult.outcome);
    } catch (e) {
      _logger.w('Failed to share PDF for $studentId: $e', e);
      return Result.failure('Failed to share PDF: $e');
    }
  }
}
