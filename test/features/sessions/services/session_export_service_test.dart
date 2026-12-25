import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color, PlatformDispatcher, Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/features/sessions/services/session_export_service.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';

import '../../../core/utils/csv_utils_test.dart' show parseFirstCsvRecord;

/// Captures the [ShareParams] the export service hands to share_plus.
class _CapturingSharePlatform extends SharePlatform {
  final calls = <ShareParams>[];

  /// Bytes of every shared file, read while the file still exists: the
  /// export service deletes its temp files as soon as sharing finishes
  /// (#2186), so tests cannot read them afterwards.
  final sharedFileBytes = <List<int>>[];

  bool fail = false;

  /// What the platform reports for each share; tests override it to
  /// simulate a dismissed sheet or a platform that cannot report.
  ShareResultStatus status = ShareResultStatus.success;

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    final files = params.files;
    if (files != null) {
      for (final file in files) {
        sharedFileBytes.add(await file.readAsBytes());
      }
    }
    if (fail) throw Exception('share unavailable');
    return ShareResult('shared', status);
  }
}

/// Extracts the text strings rendered into a PDF document's content
/// streams so tests can assert on what the export actually drew.
/// Mirrors the helper in progress_export_service_test.dart.
List<String> _extractPdfStrings(List<int> pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  final strings = <String>[];
  final streamRegex = RegExp(r'stream\r?\n(.*?)\r?\nendstream', dotAll: true);
  for (final match in streamRegex.allMatches(raw)) {
    final segment = match.group(1)!;
    try {
      final content = latin1.decode(zlib.decode(latin1.encode(segment)));
      for (final m in RegExp(r'\(((?:[^()\\]|\\.)*)\)').allMatches(content)) {
        strings.add(m.group(1)!
            .replaceAll(r'\(', '(')
            .replaceAll(r'\)', ')')
            .replaceAll(r'\\', '\\'));
      }
    } catch (e) {
      // Streams that are not zlib-deflated (e.g. metadata) carry no
      // rendered text; skip them.
      debugPrint('Skipping non-deflate PDF stream: $e');
    }
  }
  return strings;
}

/// Collects the Unicode code points registered in the PDF's ToUnicode
/// CMaps. A rune drawn through an embedded TrueType font appears here;
/// a placeholder box (unsupported rune, no fallback) emits no text at
/// all, so it never does.
Set<int> _extractToUnicodeCodepoints(List<int> pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  final codepoints = <int>{};
  final streamRegex = RegExp(r'stream\r?\n(.*?)\r?\nendstream', dotAll: true);
  for (final match in streamRegex.allMatches(raw)) {
    String content;
    try {
      content = latin1.decode(zlib.decode(latin1.encode(match.group(1)!)));
    } catch (e) {
      // Non-deflated streams (metadata, font binaries) carry no CMap.
      continue;
    }
    if (!content.contains('beginbfchar')) continue;
    for (final m in RegExp(r'<([0-9A-Fa-f]{4})>\s*<([0-9A-Fa-f]+)>')
        .allMatches(content)) {
      codepoints.add(int.parse(m.group(2)!, radix: 16));
    }
  }
  return codepoints;
}

/// Every text run drawn into the PDF's content streams, in drawing order,
/// paired with the fill colour in effect for it. The `pdf` package writes
/// `r g b rg` before a run and splits a sentence into one run per word, so
/// callers match runs by their drawn text.
/// Mirrors the helper in progress_export_service_test.dart.
List<MapEntry<String, Color>> _extractPdfTextRuns(List<int> pdfBytes) {
  final raw = latin1.decode(pdfBytes);
  final runs = <MapEntry<String, Color>>[];
  final streamRegex = RegExp(r'stream\r?\n(.*?)\r?\nendstream', dotAll: true);
  final tokenRegex = RegExp(
    r'([\d.]+) ([\d.]+) ([\d.]+) rg|\[((?:[^\[\]]|\\.)*)\]\s*TJ',
  );
  final literalRegex = RegExp(r'\(((?:[^()\\]|\\.)*)\)');
  for (final match in streamRegex.allMatches(raw)) {
    String content;
    try {
      content = latin1.decode(zlib.decode(latin1.encode(match.group(1)!)));
    } catch (e) {
      // Streams that are not zlib-deflated (metadata, font binaries)
      // carry no drawn text.
      debugPrint('Skipping non-deflate PDF stream: $e');
      continue;
    }
    var ink = const Color(0xFF000000);
    for (final token in tokenRegex.allMatches(content)) {
      if (token.group(1) != null) {
        ink = Color.fromARGB(
          255,
          (double.parse(token.group(1)!) * 255).round(),
          (double.parse(token.group(2)!) * 255).round(),
          (double.parse(token.group(3)!) * 255).round(),
        );
      } else {
        // A TJ array may interleave kerning numbers with several
        // literals; they form one drawn run.
        final text = literalRegex
            .allMatches(token.group(4)!)
            .map((m) => m.group(1)!)
            .join()
            .replaceAll(r'\(', '(')
            .replaceAll(r'\)', ')')
            .replaceAll(r'\\', '\\');
        runs.add(MapEntry(text, ink));
      }
    }
  }
  return runs;
}

/// Measures every word in every drawn occurrence of [sentence] on white.
List<double> _textContrastRatios(
  List<MapEntry<String, Color>> runs,
  String sentence,
) {
  final words = sentence.split(' ');
  final starts = <int>[];
  for (var i = 0; i + words.length <= runs.length; i++) {
    var matches = true;
    for (var j = 0; j < words.length && matches; j++) {
      matches = runs[i + j].key == words[j];
    }
    if (matches) starts.add(i);
  }
  return [
    for (final start in starts)
      for (var j = 0; j < words.length; j++)
        ColorUtils.contrastRatio(
          runs[start + j].value,
          const Color(0xFFFFFFFF),
        ),
  ];
}

Session _createExportSession({
  String id = 's1',
  String studentId = 'stu1',
  String? subjectId = 'Math',
  SessionType type = SessionType.practice,
  DateTime? startTime,
  int questionsAnswered = 10,
  int correctAnswers = 7,
  int actualDurationMs = 3600000,
  int? plannedDurationMinutes,
}) {
  final s = startTime ?? DateTime(2025, 1, 15, 10, 30);
  return Session(
    id: id,
    studentId: studentId,
    subjectId: subjectId,
    type: type,
    startTime: s,
    endTime: s.add(const Duration(minutes: 60)),
    actualDurationMs: actualDurationMs,
    questionsAnswered: questionsAnswered,
    correctAnswers: correctAnswers,
    plannedDurationMinutes: plannedDurationMinutes,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _CapturingSharePlatform sharePlatform;

  setUpAll(() async {
    await initializeDateFormatting();
    // SharePlus.instance binds to the platform on first use; install the
    // capturing fake before any test shares.
    sharePlatform = _CapturingSharePlatform();
    SharePlatform.instance = sharePlatform;
  });

  setUp(() {
    sharePlatform.calls.clear();
    sharePlatform.sharedFileBytes.clear();
    sharePlatform.fail = false;
    sharePlatform.status = ShareResultStatus.success;
  });

  group('SessionExportService', () {
    final startTime = DateTime(2025, 1, 15, 10, 0, 0);
    final endTime = DateTime(2025, 1, 15, 10, 45, 0);

    Session createSession({
      String id = 'session-1',
      String studentId = 'student-1',
      String? subjectId = 'subject-1',
      SessionType type = SessionType.tutoring,
      required DateTime start,
      DateTime? end,
      int plannedDurationMinutes = 45,
      int questionsAnswered = 0,
      int correctAnswers = 0,
    }) {
      return Session(
        id: id,
        studentId: studentId,
        subjectId: subjectId,
        type: type,
        startTime: start,
        endTime: end,
        plannedDurationMinutes: plannedDurationMinutes,
        questionsAnswered: questionsAnswered,
        correctAnswers: correctAnswers,
      );
    }

    group('sessionsToCSV', () {
      // CSV exports use invariant en format (period decimal separator).
      // Decimal-format assertions (e.g. contains('70.0')) are correct here
      // per AGENTS.md: "CSV exports should remain in invariant en format".
      test('returns CSV header when sessions is empty', () {
        final csv = SessionExportService.sessionsToCSV([]);
        expect(csv, contains('Session ID'));
        expect(csv, contains('Student ID'));
        expect(csv, contains('Subject'));
      });

      test('includes session data in CSV', () {
        final sessions = [
          createSession(start: startTime, end: endTime, questionsAnswered: 10, correctAnswers: 8),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        expect(csv, contains('session-1'));
        expect(csv, contains('student-1'));
        expect(csv, contains('subject-1'));
        expect(csv, contains(startTime.toUtc().toIso8601String()));
        expect(csv, contains(endTime.toUtc().toIso8601String()));
      });

      test('timestamps carry a UTC offset and round-trip to the same '
          'instant', () {
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        final startUtc = startTime.toUtc().toIso8601String();
        final endUtc = endTime.toUtc().toIso8601String();
        expect(startUtc.endsWith('Z'), isTrue);
        expect(csv, contains(startUtc));
        expect(csv, contains(endUtc));
        expect(
          DateTime.parse(startUtc).millisecondsSinceEpoch,
          startTime.millisecondsSinceEpoch,
        );
        expect(
          DateTime.parse(endUtc).millisecondsSinceEpoch,
          endTime.millisecondsSinceEpoch,
        );
      });

      test('handles optional fields being null', () {
        final sessions = [
          createSession(start: startTime, subjectId: null),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        expect(csv, contains('session-1'));
      });

      test('includes multiple sessions', () {
        final sessions = [
          createSession(id: 's1', start: startTime),
          createSession(id: 's2', start: startTime.add(const Duration(hours: 1))),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        expect(csv, contains('s1'));
        expect(csv, contains('s2'));
      });

      test('CSV header is invariant English (m3)', () {
        final csv = SessionExportService.sessionsToCSV([]);
        final firstLine = csv.split('\n').first;
        expect(firstLine, 'Session ID,Student ID,Subject,Type,Start Time,End Time,'
            'Duration (min),Planned Duration (min),Questions Answered,Correct,Accuracy (%)');
      });

      test('calculates accuracy correctly', () {
        final sessions = [
          createSession(start: startTime, questionsAnswered: 10, correctAnswers: 7),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        expect(csv, contains('70.0'));
      });

      test('uses the PDF undefined token when no questions answered', () async {
        final sessions = [
          createSession(start: startTime),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        final accuracyField = csv.trim().split('\n').last.split(',').last;
        expect(accuracyField, '-');

        final bytes = await SessionExportService.sessionsToPDF(
            sessions, AppLocalizationsEn());
        final rendered = _extractPdfStrings(bytes).join(' ');
        expect(rendered, contains('-'));
      });

      test('escapes commas in values', () {
        final sessions = [
          Session(
            id: 's1',
            studentId: 'student,1',
            type: SessionType.tutoring,
            startTime: startTime,
          ),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        expect(csv, contains('"student,1"'));
      });

      test('handles empty sessionId gracefully', () {
        final sessions = [
          Session(
            id: '',
            studentId: 'student-1',
            type: SessionType.tutoring,
            startTime: startTime,
          ),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        final dataRow = csv.trimRight().split('\n').last.split(',');
        expect(dataRow, hasLength(greaterThanOrEqualTo(11)));
        expect(dataRow.first, isEmpty, reason: 'empty id stays an empty field');
        expect(dataRow[1], 'student-1');
      });

      test('CSV-escapes quotes in fields', () {
        final session = _createExportSession(
          subjectId: 'Math "Advanced"',
        );
        final csv = SessionExportService.sessionsToCSV([session]);
        expect(csv, contains('"Math ""Advanced"""'));
      });

      test('CSV-escapes newlines in fields', () {
        final session = _createExportSession(
          subjectId: 'Line1\nLine2',
        );
        final csv = SessionExportService.sessionsToCSV([session]);
        expect(csv, contains('"Line1\nLine2"'));
      });

      test('neutralizes formula injection in id/student/subject cells', () {
        final sessions = [
          _createExportSession(
            id: '=HYPERLINK("http://evil","x")',
            studentId: '+cmd|\'/C calc\'!A0',
            subjectId: '@malicious\nwith "quotes", and comma',
          ),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        // The subject cell embeds a newline, so parse the first record
        // from the raw tail rather than splitting physical lines.
        final tail = csv.split('\n').sublist(1).join('\n');
        final cells = parseFirstCsvRecord(tail).cells;
        expect(cells[0], "'=HYPERLINK(\"http://evil\",\"x\")");
        expect(cells[1], "'+cmd|'/C calc'!A0");
        expect(cells[2], "'@malicious\nwith \"quotes\", and comma");
        for (final c in cells.sublist(0, 3)) {
          expect(RegExp(r"^[=+\-@\t\r]").hasMatch(c), isFalse);
        }
      });

      test('rounds duration to 1 decimal place', () {
        final session = _createExportSession(
          actualDurationMs: 3661000,
        );
        final csv = SessionExportService.sessionsToCSV([session]);
        final rows = csv.split('\n');
        // CSV uses invariant en format, so period decimal separator is correct
        expect(rows[1], contains('61.0'));
      });

      test('includes empty planned duration when null', () {
        final session = _createExportSession(
          plannedDurationMinutes: null,
        );
        final csv = SessionExportService.sessionsToCSV([session]);
        expect(csv, contains(',,'));
      });
    });

    group('sessionsToJSON', () {
      test('returns empty list when sessions is empty', () {
        final json = SessionExportService.sessionsToJSON([]);
        expect(json, isEmpty);
      });

      test('returns list of JSON maps', () {
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final json = SessionExportService.sessionsToJSON(sessions);
        expect(json.length, 1);
        expect(json.first['id'], 'session-1');
        expect(json.first['studentId'], 'student-1');
      });

      test('preserves all session fields', () {
        final sessions = [
          createSession(
            start: startTime,
            end: endTime,
            questionsAnswered: 10,
            correctAnswers: 8,
          ),
        ];
        final json = SessionExportService.sessionsToJSON(sessions);
        expect(json.first['questionsAnswered'], 10);
        expect(json.first['correctAnswers'], 8);
      });

      test('matches session.toJson() output', () {
        final session = createSession(start: startTime, end: endTime);
        final json = SessionExportService.sessionsToJSON([session]);
        expect(json[0], equals(session.toJson()));
      });

      test('timestamps carry a UTC offset and round-trip to the same '
          'instant', () {
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final json = SessionExportService.sessionsToJSON(sessions);
        final startStr = json.first['startTime'] as String;
        final endStr = json.first['endTime'] as String;
        expect(startStr.endsWith('Z'), isTrue);
        expect(endStr.endsWith('Z'), isTrue);
        expect(startStr, startTime.toUtc().toIso8601String());
        expect(
          DateTime.parse(startStr).millisecondsSinceEpoch,
          startTime.millisecondsSinceEpoch,
        );
      });
    });

    group('sessionsToPDF', () {
      final l10n = AppLocalizationsEn();

      test('produces non-empty bytes for non-empty session list', () async {
        final session = _createExportSession();
        final bytes = await SessionExportService.sessionsToPDF([session], l10n);
        expect(bytes, isNotEmpty);
      });

      test('produces non-empty bytes for empty session list', () async {
        final bytes = await SessionExportService.sessionsToPDF([], l10n);
        expect(bytes, isNotEmpty);
      });

      // #4161: the empty-state sentence was drawn in grey500 (2.68:1 on
      // white), below the WCAG 4.5:1 bar for body text.
      test('empty-state sentence meets the 4.5:1 text contrast bar on white',
          () async {
        final bytes = await SessionExportService.sessionsToPDF([], l10n);
        final ratios =
            _textContrastRatios(_extractPdfTextRuns(bytes), l10n.noSessionsYet);
        expect(ratios, isNotEmpty, reason: 'Missing empty-state sentence');
        expect(ratios, everyElement(greaterThanOrEqualTo(4.5)));
      });

      test('produces different bytes for different session lists', () async {
        final session = _createExportSession();
        final bytes1 = await SessionExportService.sessionsToPDF([session], l10n);
        final bytes2 = await SessionExportService.sessionsToPDF([], l10n);
        expect(bytes1, isNot(equals(bytes2)));
      });

      // #1119: the user-facing PDF must show subject names, not raw IDs.
      test('shows subject names instead of raw IDs when names are given', () async {
        final sessions = [
          _createExportSession(id: 's1', subjectId: 'subj-uuid-math'),
          _createExportSession(id: 's2', subjectId: 'subj-uuid-bio'),
        ];
        final bytes = await SessionExportService.sessionsToPDF(
          sessions,
          l10n,
          subjectNames: const {
            'subj-uuid-math': 'Mathematics',
            'subj-uuid-bio': 'Biology',
          },
        );
        final rendered = _extractPdfStrings(bytes).join(' ');
        expect(rendered, contains('Mathematics'));
        expect(rendered, contains('Biology'));
        expect(rendered, isNot(contains('subj-uuid-math')));
        expect(rendered, isNot(contains('subj-uuid-bio')));
      });

      test('falls back to the raw ID only when a subject name is missing', () async {
        final session = _createExportSession(subjectId: 'subj-unknown-42');
        final bytes = await SessionExportService.sessionsToPDF(
          [session],
          l10n,
          subjectNames: const {'other': 'Other'},
        );
        final rendered = _extractPdfStrings(bytes).join(' ');
        expect(rendered, contains('subj-unknown-42'));
      });

      test('CSV output is unchanged and still uses the raw subject ID', () {
        final session = _createExportSession(subjectId: 'subj-uuid-math');
        final csv = SessionExportService.sessionsToCSV([session]);
        expect(csv, contains('subj-uuid-math'));
      });

      // #2000: non-Latin user content must be drawn as text instead of
      // silently becoming placeholder boxes.
      test('renders non-Latin subject names as text, not placeholder boxes',
          () async {
        const subjectName = '日本語 الرياضيات';
        final session = _createExportSession(subjectId: 'subj-cjk');
        final bytes = await SessionExportService.sessionsToPDF(
          [session],
          l10n,
          subjectNames: const {'subj-cjk': subjectName},
        );
        final rendered = _extractToUnicodeCodepoints(bytes);
        for (final rune in subjectName.runes.where((r) => r != 0x20)) {
          expect(
            rendered,
            contains(rune),
            reason: 'U+${rune.toRadixString(16).toUpperCase()} was not drawn',
          );
        }
      });
      // #1499: the summary total must keep the seconds the rows show.
      test('total duration keeps seconds for sub-minute totals', () async {
        final session = _createExportSession(actualDurationMs: 59000);
        final bytes = await SessionExportService.sessionsToPDF([session], l10n);
        final rendered = _extractPdfStrings(bytes).join(' ');
        expect(rendered, isNot(contains('0m')));
        expect(rendered, contains('59s'));
      });

      test('total duration keeps leftover seconds above a minute', () async {
        final session = _createExportSession(actualDurationMs: 90000);
        final bytes = await SessionExportService.sessionsToPDF([session], l10n);
        final rendered = _extractPdfStrings(bytes).join(' ');
        expect(rendered, contains('1m 30s'));
      });

      test('total duration includes seconds in the hours form', () async {
        // 1h 1m 40s
        final session = _createExportSession(actualDurationMs: 3700000);
        final bytes = await SessionExportService.sessionsToPDF([session], l10n);
        final rendered = _extractPdfStrings(bytes).join(' ');
        expect(rendered, contains('1h 1m 40s'));
      });
    });

    group('writeCSVFile', () {
      test('writes CSV file to specified directory', () async {
        final dir = await Directory.systemTemp.createTemp('csv_test_');
        try {
          final sessions = [
            createSession(start: startTime, end: endTime),
          ];
          final file = await SessionExportService.writeCSVFile(
            sessions, 'test_export',
            directory: dir,
          );
          expect(file.data!.existsSync(), isTrue);
          expect(file.data!.path, contains('test_export.csv'));
          final bytes = await file.data!.readAsBytes();
          // #2406: Excel needs the BOM to detect UTF-8.
          expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
          expect(utf8.decode(bytes.sublist(3)), contains('session-1'));
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('returns failure for nonexistent directory', () async {
        final dir = Directory('/nonexistent/path/that/does/not/exist');
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final file = await SessionExportService.writeCSVFile(
          sessions, 'test_export',
          directory: dir,
        );
        expect(file.isFailure, isTrue);
      });

      test('writes a hidden .csv file when filename is empty (no validation)',
          () async {
        final dir = await Directory.systemTemp.createTemp('csv_empty_name_');
        try {
          final sessions = [
            createSession(start: startTime, end: endTime),
          ];
          final file = await SessionExportService.writeCSVFile(
            sessions, '',
            directory: dir,
          );
          // writeCSVFile does not validate the filename: an empty name maps
          // to a hidden "<dir>/.csv". Assert that concrete behavior instead
          // of the old vacuous `file.data != null`.
          expect(file.isSuccess, isTrue);
          expect(file.data!.path, '${dir.path}/.csv');
          expect(file.data!.existsSync(), isTrue);
          expect(await file.data!.readAsString(), contains('Session ID'));
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('writes CSV with empty sessions', () async {
        final dir = await Directory.systemTemp.createTemp('csv_empty_test_');
        try {
          final file = await SessionExportService.writeCSVFile([], 'empty_export', directory: dir);
          expect(file.data!.existsSync(), isTrue);
          final content = await file.data!.readAsString();
          expect(content, contains('Session ID'));
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('writes CSV content matching sessionsToCSV output', () async {
        final dir = await Directory.systemTemp.createTemp('csv_match_');
        try {
          final session = _createExportSession();
          final csv = SessionExportService.sessionsToCSV([session]);
          final file = await SessionExportService.writeCSVFile(
            [session], 'test',
            directory: dir,
          );
          final written = await file.data!.readAsBytes();
          expect(written.take(3).toList(), [0xEF, 0xBB, 0xBF]);
          expect(utf8.decode(written.sublist(3)), equals(csv));
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('sessionsCsvBytes is UTF-8 with one BOM (#2406)', () {
        final sessions = [
          createSession(start: startTime, subjectId: 'Matemáticas'),
        ];
        final bytes = SessionExportService.sessionsCsvBytes(sessions);

        expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
        final decoded = utf8.decode(bytes.sublist(3));
        expect(decoded, SessionExportService.sessionsToCSV(sessions));
        expect(decoded, contains('Matemáticas'));
      });
    });

    group('writeJSONFile', () {
      test('writes JSON file to specified directory', () async {
        final dir = await Directory.systemTemp.createTemp('json_test_');
        try {
          final sessions = [
            createSession(start: startTime, end: endTime),
          ];
          final file = await SessionExportService.writeJSONFile(
            sessions, 'test_export',
            directory: dir,
          );
          expect(file.data!.existsSync(), isTrue);
          expect(file.data!.path, contains('test_export.json'));
          final bytes = await file.data!.readAsBytes();
          // JSON is not opened by Excel, so it must stay BOM-free.
          expect(bytes.take(3).toList(), isNot(equals([0xEF, 0xBB, 0xBF])));
          final content = jsonDecode(utf8.decode(bytes)) as List;
          expect(content.length, 1);
          expect(content.first['id'], 'session-1');
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('returns failure for nonexistent directory', () async {
        final dir = Directory('/nonexistent/path/that/does/not/exist');
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final file = await SessionExportService.writeJSONFile(
          sessions, 'test_export',
          directory: dir,
        );
        expect(file.isFailure, isTrue);
      });

      test('writes JSON with empty sessions', () async {
        final dir = await Directory.systemTemp.createTemp('json_empty_test_');
        try {
          final file = await SessionExportService.writeJSONFile([], 'empty_export', directory: dir);
          expect(file.data!.existsSync(), isTrue);
          final content = jsonDecode(await file.data!.readAsString()) as List;
          expect(content, isEmpty);
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('writes valid JSON matching sessionsToJSON output', () async {
        final dir = await Directory.systemTemp.createTemp('json_match_');
        try {
          final session = _createExportSession();
          final expectedJson = jsonEncode(
            SessionExportService.sessionsToJSON([session]),
          );
          final file = await SessionExportService.writeJSONFile(
            [session], 'test',
            directory: dir,
          );
          final written = await file.data!.readAsString();
          expect(written, equals(expectedJson));
        } finally {
          await dir.delete(recursive: true);
        }
      });
    });

    group('writePDFFile', () {
      final l10n = AppLocalizationsEn();

      test('writes PDF file with correct extension', () async {
        final dir = await Directory.systemTemp.createTemp('pdf_test_');
        try {
          final session = _createExportSession();
          final file = await SessionExportService.writePDFFile(
            [session], 'test-export', l10n,
            directory: dir,
          );
          expect(file.data!.path, endsWith('.pdf'));
          expect(file.data!.existsSync(), isTrue);
        } finally {
          await dir.delete(recursive: true);
        }
      });

      test('returns failure for nonexistent directory', () async {
        final dir = Directory('/nonexistent/path/that/does/not/exist');
        final session = _createExportSession();
        final file = await SessionExportService.writePDFFile(
          [session], 'test-export', l10n,
          directory: dir,
        );
        expect(file.isFailure, isTrue);
      });

      test('writes non-empty PDF bytes', () async {
        final dir = await Directory.systemTemp.createTemp('pdf_bytes_');
        try {
          final session = _createExportSession();
          final file = await SessionExportService.writePDFFile(
            [session], 'test', l10n,
            directory: dir,
          );
          final bytes = await file.data!.readAsBytes();
          expect(bytes, isNotEmpty);
        } finally {
          await dir.delete(recursive: true);
        }
      });
    });

    group('error-state: file write failures', () {
      test('writeCSVFile returns failure with error message', () async {
        final dir = Directory('/nonexistent/path');
        final sessions = [createSession(start: startTime, end: endTime)];
        final result = await SessionExportService.writeCSVFile(
          sessions, 'test', directory: dir,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });

      test('writeJSONFile returns failure with error message', () async {
        final dir = Directory('/nonexistent/path');
        final sessions = [createSession(start: startTime, end: endTime)];
        final result = await SessionExportService.writeJSONFile(
          sessions, 'test', directory: dir,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });

      test('writePDFFile returns failure with error message', () async {
        final dir = Directory('/nonexistent/path');
        final session = _createExportSession();
        final result = await SessionExportService.writePDFFile(
          [session], 'test', AppLocalizationsEn(), directory: dir,
        );
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });
    });

    group('sessionsToCSV with all SessionType values', () {
      test('includes type.name for each SessionType', () {
        final start = startTime;
        for (final type in SessionType.values) {
          final sessions = [
            Session(
              id: 'type-${type.name}',
              studentId: 'stu1',
              type: type,
              startTime: start,
            ),
          ];
          final csv = SessionExportService.sessionsToCSV(sessions);
          expect(csv, contains(type.name));
        }
      });

      test('includes different accuracy values', () {
        final sessions = [
          Session(
            id: 'perfect', studentId: 'stu1', type: SessionType.practice,
            startTime: startTime, questionsAnswered: 10, correctAnswers: 10,
          ),
          Session(
            id: 'half', studentId: 'stu1', type: SessionType.practice,
            startTime: startTime, questionsAnswered: 10, correctAnswers: 5,
          ),
          Session(
            id: 'zero', studentId: 'stu1', type: SessionType.practice,
            startTime: startTime, questionsAnswered: 10, correctAnswers: 0,
          ),
        ];
        final csv = SessionExportService.sessionsToCSV(sessions);
        expect(csv, contains('100.0'));
        expect(csv, contains('50.0'));
        expect(csv, contains('0.0'));
      });
    });

    group('sessionsToPDF with different configurations', () {
      final l10n = AppLocalizationsEn();

      test('produces PDF for each SessionType without crash', () async {
        for (final type in SessionType.values) {
          final session = _createExportSession(type: type);
          final bytes = await SessionExportService.sessionsToPDF([session], l10n);
          expect(bytes, isNotEmpty);
        }
      });

      test('produces PDF for multiple sessions', () async {
        final sessions = List.generate(
          5,
          (i) => _createExportSession(id: 's$i'),
        );
        final bytes = await SessionExportService.sessionsToPDF(sessions, l10n);
        expect(bytes, isNotEmpty);
      });

      test('produces PDF for sessions with no questions', () async {
        final session = _createExportSession(questionsAnswered: 0, correctAnswers: 0);
        final bytes = await SessionExportService.sessionsToPDF([session], l10n);
        expect(bytes, isNotEmpty);
      });

      test('produces PDF for sessions with high correctAnswers', () async {
        final session = _createExportSession(questionsAnswered: 50, correctAnswers: 48);
        final bytes = await SessionExportService.sessionsToPDF([session], l10n);
        expect(bytes, isNotEmpty);
      });
    });

    group('sessionsToJSON edge cases', () {
      test('handles sessions with null subjectId', () {
        final sessions = [
          createSession(start: startTime, subjectId: null),
        ];
        final json = SessionExportService.sessionsToJSON(sessions);
        expect(json.first['subjectId'], isNull);
      });

      test('handles sessions with all optional fields null', () {
        final session = Session(
          id: 'minimal', studentId: 'stu1',
          type: SessionType.focus, startTime: startTime,
        );
        final json = SessionExportService.sessionsToJSON([session]);
        expect(json.first['id'], 'minimal');
        expect(json.first['subjectId'], isNull);
      });
    });

    group('share methods propagate write failures as Result', () {
      final l10n = AppLocalizationsEn();

      test('shareCSV returns failure when the CSV write fails', () async {
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final result = await SessionExportService.shareCSV(
          sessions,
          'test_export',
          l10n: l10n,
          directory: Directory('/nonexistent/path/that/does/not/exist'),
        );
        expect(result.isSuccess, isFalse);
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });

      test('shareJSON returns failure when the JSON write fails', () async {
        final sessions = [
          createSession(start: startTime, end: endTime),
        ];
        final result = await SessionExportService.shareJSON(
          sessions,
          'test_export',
          l10n: l10n,
          directory: Directory('/nonexistent/path/that/does/not/exist'),
        );
        expect(result.isSuccess, isFalse);
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });

      test('sharePDF returns failure when the PDF write fails', () async {
        final session = _createExportSession();
        final result = await SessionExportService.sharePDF(
          [session],
          'test_export',
          l10n,
          directory: Directory('/nonexistent/path/that/does/not/exist'),
        );
        expect(result.isSuccess, isFalse);
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });
    });
    group('share position origin (#2205)', () {
      final l10n = AppLocalizationsEn();

      test('shareCSV passes a non-null origin inside the screen', () async {
        final dir = await Directory.systemTemp.createTemp('share_origin_');
        addTearDown(() => dir.delete(recursive: true));
        final sessions = [createSession(start: startTime, end: endTime)];

        final result = await SessionExportService.shareCSV(
          sessions,
          'origin',
          l10n: l10n,
          directory: dir,
        );

        expect(result.isSuccess, isTrue);
        final origin = sharePlatform.calls.single.sharePositionOrigin;
        expect(origin, isNotNull);
        expect(origin!.width, greaterThan(0));
        expect(origin.height, greaterThan(0));
        // #2406: the shared CSV file carries the UTF-8 BOM. The bytes were
        // captured at share time because the service deletes the temp file
        // once sharing finishes (#2186).
        final sharedBytes = sharePlatform.sharedFileBytes.single;
        expect(sharedBytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
        final view = PlatformDispatcher.instance.implicitView!;
        final screen = Rect.fromLTWH(
          0,
          0,
          view.physicalSize.width / view.devicePixelRatio,
          view.physicalSize.height / view.devicePixelRatio,
        );
        expect(screen.contains(origin.center), isTrue);
      });

      test('an explicit origin is forwarded unchanged', () async {
        final dir = await Directory.systemTemp.createTemp('share_origin_');
        addTearDown(() => dir.delete(recursive: true));
        final sessions = [createSession(start: startTime, end: endTime)];

        await SessionExportService.sharePDF(
          sessions,
          'origin',
          l10n,
          directory: dir,
          sharePositionOrigin: const Rect.fromLTWH(5, 6, 7, 8),
        );

        expect(
          sharePlatform.calls.single.sharePositionOrigin,
          const Rect.fromLTWH(5, 6, 7, 8),
        );
      });
    });

    group('temporary export files are removed after sharing (#2186)', () {
      final l10n = AppLocalizationsEn();

      test('shareCSV deletes the file after a successful share', () async {
        final dir = await Directory.systemTemp.createTemp('pii_csv_');
        addTearDown(() => dir.delete(recursive: true));

        final result = await SessionExportService.shareCSV(
          [createSession(start: startTime, end: endTime)],
          'pii',
          l10n: l10n,
          directory: dir,
        );

        expect(result.isSuccess, isTrue);
        final sharedPath = sharePlatform.calls.single.files!.single.path;
        expect(File(sharedPath).existsSync(), isFalse);
        expect(dir.listSync(), isEmpty);
      });

      test('shareJSON deletes the file when sharing fails', () async {
        sharePlatform.fail = true;
        final dir = await Directory.systemTemp.createTemp('pii_json_');
        addTearDown(() => dir.delete(recursive: true));

        final result = await SessionExportService.shareJSON(
          [createSession(start: startTime, end: endTime)],
          'pii',
          l10n: l10n,
          directory: dir,
        );

        expect(result.isFailure, isTrue);
        final sharedPath = sharePlatform.calls.single.files!.single.path;
        expect(File(sharedPath).existsSync(), isFalse);
        expect(dir.listSync(), isEmpty);
      });

      test('sharePDF deletes the file after a successful share', () async {
        final dir = await Directory.systemTemp.createTemp('pii_pdf_');
        addTearDown(() => dir.delete(recursive: true));

        final result = await SessionExportService.sharePDF(
          [_createExportSession()],
          'pii',
          l10n,
          directory: dir,
        );

        expect(result.isSuccess, isTrue);
        final sharedPath = sharePlatform.calls.single.files!.single.path;
        expect(File(sharedPath).existsSync(), isFalse);
        expect(dir.listSync(), isEmpty);
      });
    });
    group('share outcome is reported truthfully (#1334)', () {
      final l10n = AppLocalizationsEn();

      test('a dismissed share sheet is not reported as success', () async {
        sharePlatform.status = ShareResultStatus.dismissed;
        final dir = await Directory.systemTemp.createTemp('share_dismissed_');
        addTearDown(() => dir.delete(recursive: true));

        final result = await SessionExportService.shareCSV(
          [createSession(start: startTime, end: endTime)],
          'dismissed',
          l10n: l10n,
          directory: dir,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.dismissed);
        // The temp file is still cleaned up after the sheet closes (#2186).
        expect(dir.listSync(), isEmpty);
      });

      test('an unavailable result is surfaced distinctly', () async {
        sharePlatform.status = ShareResultStatus.unavailable;
        final dir = await Directory.systemTemp.createTemp('share_unavailable_');
        addTearDown(() => dir.delete(recursive: true));

        final result = await SessionExportService.sharePDF(
          [_createExportSession()],
          'unavailable',
          l10n,
          directory: dir,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.unavailable);
      });

      test('a confirmed share reports shared', () async {
        final dir = await Directory.systemTemp.createTemp('share_shared_');
        addTearDown(() => dir.delete(recursive: true));

        final result = await SessionExportService.shareJSON(
          [createSession(start: startTime, end: endTime)],
          'shared',
          l10n: l10n,
          directory: dir,
        );

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.shared);
      });
    });
  });
}
