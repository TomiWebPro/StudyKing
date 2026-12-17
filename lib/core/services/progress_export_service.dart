import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:intl/intl.dart';
import 'package:meta/meta.dart' show visibleForTesting;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:studyking/core/utils/date_utils.dart';
import 'package:studyking/core/utils/csv_encoding.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/csv_utils.dart';
import 'package:studyking/core/utils/pdf_fonts.dart';
import 'package:studyking/core/utils/share_helper.dart';
import 'package:studyking/core/utils/share_origin.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ProgressExportService {
  static final Logger _logger = const Logger('ProgressExportService');

  final StudyProgressTracker _tracker;
  final MasteryGraphService _masteryService;
  final AttemptRepository _attemptRepo;
  final TopicRepository? _topicRepository;

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '0') ?? 0.0;
  }

  ProgressExportService({
    required StudyProgressTracker tracker,
    required MasteryGraphService masteryService,
    required AttemptRepository attemptRepo,
    TopicRepository? topicRepository,
  })  : _tracker = tracker,
        _masteryService = masteryService,
        _attemptRepo = attemptRepo,
        _topicRepository = topicRepository;

  /// Zeroed stats used only when that one source failed but others
  /// succeeded (#2541): the section is named in `failedSections`, so the
  /// zeros are never mistaken for a real empty account.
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

  /// Gathers every source a comprehensive export renders, once.
  ///
  /// When *every* source failed the export aborts with a
  /// [Result.failure] naming the failed sections (and the raw error
  /// context) — a fully failed export must never masquerade as a zeroed
  /// success (#2541). A partial failure stays a success so the sections
  /// that did load are still exported, with the failed source names
  /// carried in [_ExportData.failedSections] for the JSON/CSV payloads
  /// and the PDF note, distinguishing a real zero from a failed read.
  Future<Result<_ExportData>> _collectExportData(
    String studentId, {
    bool includeWeeklyTrend = false,
  }) async {
    final failures = <String>[];
    final failedSections = <String>[];
    final sourceCount = includeWeeklyTrend ? 5 : 4;

    var overallStats = <String, dynamic>{};
    final overallStatsResult = await _tracker.getOverallStats(studentId);
    overallStatsResult.when<void>(
      success: (value) {
        overallStats = value;
      },
      failure: (error) {
        failures.add('overall statistics ($error)');
        failedSections.add('overallStats');
        overallStats = Map<String, dynamic>.of(_defaultOverallStats);
      },
    );

    var masteryStates = <MasteryState>[];
    final masteryResult = await _masteryService.getAllTopicMastery(studentId);
    masteryResult.when<void>(
      success: (value) {
        masteryStates = value;
      },
      failure: (error) {
        failures.add('topic mastery ($error)');
        failedSections.add('topicMastery');
      },
    );

    var attempts = <StudentAttempt>[];
    final attemptsResult = await _attemptRepo.getByStudent(studentId);
    attemptsResult.when<void>(
      success: (value) {
        attempts = value;
      },
      failure: (error) {
        failures.add('attempts ($error)');
        failedSections.add('attempts');
      },
    );

    var badges = <Map<String, dynamic>>[];
    final badgesResult = await _tracker.getBadges(studentId);
    badgesResult.when<void>(
      success: (value) {
        badges = value;
      },
      failure: (error) {
        failures.add('badges ($error)');
        failedSections.add('badges');
      },
    );

    var weeklyTrend = <Map<String, dynamic>>[];
    if (includeWeeklyTrend) {
      final trendResult =
          await _tracker.getWeeklyTrend(4, studentId: studentId);
      trendResult.when<void>(
        success: (value) {
          weeklyTrend = value;
        },
        failure: (error) {
          failures.add('weekly trend ($error)');
          failedSections.add('weeklyTrend');
        },
      );
    }

    if (failures.isNotEmpty) {
      final message = 'Export incomplete: ${failures.join('; ')}';
      _logger.w('$message for ${redactIdentifier(studentId)}');
      if (failedSections.length == sourceCount) {
        return Result.failure(message);
      }
    }

    return Result.success(_ExportData(
      overallStats: overallStats,
      masteryStates: masteryStates,
      attempts: attempts,
      badges: badges,
      weeklyTrend: weeklyTrend,
      failedSections: failedSections,
    ));
  }

  Future<Result<String>> exportComprehensiveJSON(String studentId, AppLocalizations l10n) async {
    final dataResult = await _collectExportData(studentId);
    if (dataResult.isFailure) {
      return Result.failure(dataResult.error);
    }
    final data = dataResult.data!;
    return Result.capture(() async {
      return jsonEncode({
        'exportDate': formatExportTimestamp(DateTime.now()),
        'failedSections': data.failedSections,
        'overallStats': data.overallStats,
        'topicMastery': data.masteryStates.map((ms) => ms.toJson()).toList(),
        'attempts': data.attempts.map((a) => {
          'questionId': a.questionId,
          'subjectId': a.subjectId,
          'isCorrect': a.isCorrect,
          'timeSpentMs': a.timeSpentMs,
          'timestamp': formatExportTimestamp(a.timestamp),
        }).toList(),
        'badges': data.badges,
      });
    }, context: 'exportComprehensiveJSON');
  }

  Future<Result<String>> exportComprehensiveCSV(
    String studentId, {
    AppLocalizations? l10n,
  }) async {
    final dataResult =
        await _collectExportData(studentId, includeWeeklyTrend: true);
    if (dataResult.isFailure) {
      return Result.failure(dataResult.error);
    }
    final data = dataResult.data!;
    final overallStats = data.overallStats;
    final trend = data.weeklyTrend;
    return Result.capture(() async {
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
      for (final ms in data.masteryStates) {
        final level = _masteryLevelLabelEn(ms.masteryLevel);
        buffer.writeln(
            '${csvCell(ms.topicId)},${ms.totalAttempts},${ms.correctAttempts},${(ms.accuracy * 100).toStringAsFixed(1)}%,$level,${formatExportTimestamp(ms.lastAttempt)},${(ms.reviewUrgency * 100).toStringAsFixed(0)}%');
      }

      buffer.writeln();
      buffer.writeln('=== All Attempts ===');
      buffer.writeln(
          'Question ID,Subject ID,Correct,Time (s),Timestamp');
      for (final a in data.attempts) {
        buffer.writeln(
            '${csvCell(a.questionId)},${csvCell(a.subjectId)},${a.isCorrect},${a.timeSpentMs ~/ msPerSecond},${formatExportTimestamp(a.timestamp)}');
      }

      buffer.writeln();
      buffer.writeln('=== Weekly Trend ===');
      buffer.writeln(
          'Week,Attempts,Accuracy (%),Improvement (%)');
      for (final t in trend) {
        // Week label from the canonical ISO computation on the
        // week's start date, so the CSV can never disagree with the
        // tracker's own week-year/week-number fields.
        final isoWeek = isoWeekYearAndNumber(t['weekStart'] as DateTime);
        buffer.writeln(
            '${csvCell('${isoWeek.year}-W${isoWeek.week.toString().padLeft(2, '0')}')},${t['attempts']},${t['accuracy']},${t['improvement']}');
      }

      buffer.writeln();
      buffer.writeln('=== Badges ===');
      buffer.writeln(
          'Badge Name,Description,Date Unlocked');
      for (final b in data.badges) {
        buffer.writeln(
            '${_quotedCsvCell(b['name'])},${_quotedCsvCell(b['description'])},${_quotedCsvCell(_utcIsoString(b['unlockedAt']))}');
      }

      if (data.failedSections.isNotEmpty) {
        buffer.writeln();
        buffer.writeln('=== Data Availability ===');
        buffer.writeln('Failed Sections');
        buffer.writeln(data.failedSections.join('|'));
      }

      return buffer.toString();
    }, context: 'exportComprehensiveCSV');
  }

  /// RFC-4180 field for the badge row, which has always been quoted:
  /// formula neutralization first ([csvCell]), then quote unless already
  /// quoted so the historic always-quoted shape is preserved.
  static String _quotedCsvCell(Object? value) {
    final encoded = csvCell(value);
    return encoded.startsWith('"') ? encoded : '"$encoded"';
  }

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

  /// Resolves display titles for the PDF mastery table.
  ///
  /// The PDF is user-facing, so it shows the topic name rather than
  /// the opaque storage id (`topic_<epoch>_<n>`). The raw id is used
  /// only as a fallback when no [TopicRepository] is configured, the
  /// lookup fails, or the topic no longer exists.
  Future<Map<String, String>> _resolveTopicTitles(
    List<MasteryState> states,
  ) async {
    final titles = <String, String>{};
    for (final ms in states) {
      titles[ms.topicId] = ms.topicId;
    }
    final repo = _topicRepository;
    if (repo == null) return titles;
    for (final topicId in titles.keys.toList()) {
      final result = await repo.get(topicId);
      if (result.isFailure) {
        _logger.w(
            'Topic lookup failed for $topicId in PDF export: ${result.error}');
        continue;
      }
      final topic = result.data;
      if (topic != null && topic.title.isNotEmpty) {
        titles[topicId] = topic.title;
      }
    }
    return titles;
  }

  /// Row cells for the PDF mastery table: topic display title first,
  /// then attempts/correct/accuracy/level/review-urgency formatted
  /// for the user's locale.
  @visibleForTesting
  static List<List<String>> masteryTableRows(
    List<MasteryState> states,
    Map<String, String> topicTitles,
    AppLocalizations l10n,
  ) {
    return states.map((ms) {
      final level = switch (ms.masteryLevel) {
        MasteryLevel.novice => l10n.masteryLevelNovice,
        MasteryLevel.browsing => l10n.masteryLevelBrowsing,
        MasteryLevel.developing => l10n.masteryLevelDeveloping,
        MasteryLevel.proficient => l10n.masteryLevelProficient,
        MasteryLevel.expert => l10n.masteryLevelExpert,
      };
      return [
        topicTitles[ms.topicId] ?? ms.topicId,
        '${ms.totalAttempts}',
        '${ms.correctAttempts}',
        formatPercent(ms.accuracy * 100, l10n.localeName,
            minFractionDigits: 1, maxFractionDigits: 1),
        level,
        formatPercent(ms.reviewUrgency * 100, l10n.localeName,
            minFractionDigits: 0, maxFractionDigits: 0),
      ];
    }).toList();
  }

  /// Locale-formatted badge "Date Unlocked" cell for the PDF.
  ///
  /// Accepts the ISO string produced by `getBadges` (or a raw
  /// [DateTime]) and renders it for `l10n.localeName` instead of
  /// printing the raw ISO-8601 value. Unparseable values fall back
  /// to their raw string form.
  @visibleForTesting
  static String badgeDateCell(dynamic value, AppLocalizations l10n) {
    final parsed = switch (value) {
      DateTime dt => dt,
      String s => DateTime.tryParse(s),
      _ => null,
    };
    if (parsed == null) return value == null ? '' : '$value';
    return localizedDateTime(parsed, l10n.localeName, unknownLabel: l10n.unknown);
  }

  /// UTC ISO-8601 rendering of a [DateTime] or ISO string value for
  /// CSV/JSON data exports. Data exports must carry an explicit UTC
  /// offset (`Z`) so timestamps stay unambiguous off-device;
  /// unparseable values fall back to their raw string form.
  static String _utcIsoString(dynamic value) {
    final parsed = switch (value) {
      DateTime dt => dt,
      String s => DateTime.tryParse(s),
      _ => null,
    };
    return parsed == null
        ? (value == null ? '' : '$value')
        : formatExportTimestamp(parsed);
  }

  /// Renders the "Recent Activity" date range for the comprehensive PDF,
  /// oldest → newest. Attempts are sorted by timestamp first so the label
  /// stays correct even if the repository changes its iteration order.
  static String dateRangeLabel(
    List<StudentAttempt> attempts,
    AppLocalizations l10n,
  ) {
    if (attempts.isEmpty) return '-';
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
    final dataResult = await _collectExportData(studentId);
    if (dataResult.isFailure) {
      return Result.failure(dataResult.error);
    }
    final data = dataResult.data!;
    final overallStats = data.overallStats;
    final masteryStates = data.masteryStates;
    final attempts = data.attempts;
    final badges = data.badges;
    return Result.capture(() async {
    final topicTitles = await _resolveTopicTitles(masteryStates);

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
          if (data.failedSections.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            pw.Text(
              l10n.pdfSomeDataUnavailable(data.failedSections.join(', ')),
              style: pw.TextStyle(fontSize: 11, color: PdfColors.orange700),
            ),
          ],
          pw.SizedBox(height: 24),

          pw.Header(
            level: 1,
            child: pw.Text(l10n.pdfOverallStatistics),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: [l10n.pdfMetric, l10n.pdfValue],
            data: [
              [l10n.csvColTotalAttempts, '${overallStats['totalAttempts'] ?? 0}'],
              [l10n.correctAnswers, '${overallStats['correctAttempts'] ?? 0}'],
              [l10n.accuracy, formatPercent(double.tryParse('${overallStats['accuracy']}') ?? 0, l10n.localeName, minFractionDigits: 0, maxFractionDigits: 0)],
              [l10n.avgTime, '${formatDecimal(_toDouble(overallStats['avgTimePerQuestion']), l10n.localeName, minFractionDigits: 0, maxFractionDigits: 1)}s'],
              [l10n.totalStudyTime, '${formatDecimal(_toDouble(overallStats['totalStudyTimeHours']), l10n.localeName, minFractionDigits: 1, maxFractionDigits: 1)}h'],
              [l10n.csvColWeeklyActivity, '${overallStats['weeklyActivity'] ?? 0}'],
              [l10n.csvColDailyActivity, '${overallStats['dailyActivity'] ?? 0}'],
              [l10n.csvColTopicsStudied, '${overallStats['topicsStudied'] ?? 0}'],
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
              data: masteryTableRows(masteryStates, topicTitles, l10n),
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
                color: PdfColors.grey600,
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
                  badgeDateCell(b['unlockedAt'], l10n),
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
                color: PdfColors.grey600,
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
          'exportComprehensiveCSV failed for ${redactIdentifier(studentId)}: ${csvResult.error}');
      return Result.failure(csvResult.error ?? 'Failed to export CSV');
    }
    return ShareHelper.shareWithOutcome(
      ShareParams(
        files: [
          XFile.fromData(csvBytes(csvResult.data!), name: '$filename.csv', mimeType: 'text/csv'),
        ],
        text: l10n.pdfProgressReport,
        sharePositionOrigin:
            sharePositionOrigin ?? defaultSharePositionOrigin(),
      ),
    );
  }

  Future<Result<ShareOutcome>> shareComprehensiveJSON(
    String studentId,
    String filename,
    AppLocalizations l10n, {
    Rect? sharePositionOrigin,
  }) async {
    final jsonResult = await exportComprehensiveJSON(studentId, l10n);
    if (jsonResult.isFailure) {
      _logger.w(
          'exportComprehensiveJSON failed for ${redactIdentifier(studentId)}: ${jsonResult.error}');
      return Result.failure(jsonResult.error ?? 'Failed to export JSON');
    }
    return ShareHelper.shareWithOutcome(
      ShareParams(
        files: [
          XFile.fromData(Uint8List.fromList(utf8.encode(jsonResult.data!)), name: '$filename.json', mimeType: 'application/json'),
        ],
        text: l10n.pdfProgressReport,
        sharePositionOrigin:
            sharePositionOrigin ?? defaultSharePositionOrigin(),
      ),
    );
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
          'exportComprehensivePDF failed for ${redactIdentifier(studentId)}: ${pdfResult.error}');
      return Result.failure(pdfResult.error ?? 'Failed to export PDF');
    }
    return ShareHelper.shareWithOutcome(
      ShareParams(
        files: [
          XFile.fromData(Uint8List.fromList(pdfResult.data!), name: '$filename.pdf', mimeType: 'application/pdf'),
        ],
        text: l10n.pdfProgressReport,
        sharePositionOrigin:
            sharePositionOrigin ?? defaultSharePositionOrigin(),
      ),
    );
  }
}

/// Everything a comprehensive export renders, gathered once by
/// `ProgressExportService._collectExportData`.
class _ExportData {
  const _ExportData({
    required this.overallStats,
    required this.masteryStates,
    required this.attempts,
    required this.badges,
    required this.weeklyTrend,
    required this.failedSections,
  });

  final Map<String, dynamic> overallStats;
  final List<MasteryState> masteryStates;
  final List<StudentAttempt> attempts;
  final List<Map<String, dynamic>> badges;

  /// Only populated for exports that render the weekly trend (CSV).
  final List<Map<String, dynamic>> weeklyTrend;

  /// Machine names of sources whose read failed (#2541); empty on a
  /// fully successful export. Only reachable non-empty on a partial
  /// failure — an all-sources failure returns `Result.failure` instead.
  final List<String> failedSections;
}
