import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/progress_export_service.dart';
import 'package:studyking/core/utils/share_outcome.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/utils/date_utils.dart';

import '../utils/csv_utils_test.dart' show parseCsvRow, parseFirstCsvRecord;

/// Captures the [ShareParams] the export service hands to share_plus.
class _CapturingSharePlatform extends SharePlatform {
  final calls = <ShareParams>[];

  /// What the platform reports for each share; tests override it to
  /// simulate a dismissed sheet or a platform that cannot report.
  ShareResultStatus status = ShareResultStatus.success;

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return ShareResult('shared', status);
  }
}

class _FakeMasteryGraphService implements MasteryGraphService {
  List<MasteryState> states = [];

  @override
  final MasteryStateRepository masteryStateRepo = MasteryStateRepository();

  @override
  final QuestionEvaluationRepository questionEvaluationRepo = QuestionEvaluationRepository();

  @override
  final QuestionMasteryStateRepository questionMasteryRepo = QuestionMasteryStateRepository();

  @override
  final TopicDependencyRepository topicDependencyRepo = TopicDependencyRepository();

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async => Result.success(states);

  @override
  Future<Result<MasteryState>> getTopicMastery(String studentId, String topicId) async =>
      Result.success(MasteryState.initial(studentId: studentId, topicId: topicId));

  @override
  Future<Result<QuestionMasteryState>> getQuestionMastery(String studentId, String questionId) async =>
      Result.success(QuestionMasteryState.initial(studentId: studentId, questionId: questionId, now: DateTime.now()));

  @override
  Future<Result<void>> recordTopicAttempt({required String studentId, required String topicId, required bool isCorrect, required int confidence, required int timeSpentMs, String? subtopicId, String? subjectId}) async =>
      Result.success(null);

  @override
  Future<Result<void>> recordQuestionAttempt({required String studentId, required String questionId, required bool isCorrect, required int confidence, required int timeSpentMs, DateTime? sm2NextReview, DateTime? now}) async =>
      Result.success(null);

  @override
  Future<Result<void>> recordAttempt({required String studentId, required String topicId, required String questionId, required bool isCorrect, required int confidence, required int timeSpentMs, String? subtopicId, String? subjectId, DateTime? sm2NextReview, DateTime? now}) async =>
      Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getQuestionsDueForReview(String studentId, {DateTime? asOf}) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String studentId, {double threshold = 0.5}) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAllQuestionMastery(String studentId) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async => Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async => Result.success({});

  @override
  Future<Result<void>> migrateLegacyQuestion({required String questionId, String? markscheme, String? correctAnswer, String? explanation}) async =>
      Result.success(null);

  @override
  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) async => Result.success(null);

  @override
  Future<Result<double>> getReadinessScore(String studentId, String topicId) async => Result.success(0.0);

  @override
  Future<Result<double>> getReviewUrgency(String studentId, String topicId) async => Result.success(0.0);

  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _FakeAttemptRepository implements AttemptRepository {
  List<StudentAttempt> attempts = [];

  @override
  bool get isOpen => true;

  @override
  Future<Result<void>> ensureOpen() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.success(attempts);

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(String studentId, String subjectId) async => Result.success([]);

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async => Result.success([]);

  @override
  Future<Result<List<StudentAttempt>>> getBySubject(String subjectId) async => Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async => Result.success({});

  @override
  Future<Result<void>> create(StudentAttempt attempt) async => Result.success(null);

  @override
  Future<Result<void>> put(String key, StudentAttempt item) async => Result.success(null);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> openBox(String boxName) async => Result.success(null);

  @override
  void attachBox(Box<StudentAttempt> box) {}

  @override
  Future<Result<void>> save(String key, StudentAttempt item) async => Result.success(null);

  @override
  Future<Result<StudentAttempt?>> get(String key) async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getAll() async => Result.success([]);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  List<StudentAttempt> filterBy<K>(K Function(StudentAttempt) getter, K value) => [];

  @override
  Box<StudentAttempt> get box => _box!;
  Box<StudentAttempt>? _box;
}

class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> topics = {};
  final Set<String> failing = {};

  @override
  Future<Result<Topic?>> get(String key) async {
    if (failing.contains(key)) return Result.failure('topic lookup failed');
    return Result.success(topics[key]);
  }
}

class _FakeStudyProgressTracker implements StudyProgressTracker {
  Map<String, dynamic> overallStats = {};
  List<Map<String, dynamic>> badges = [];
  List<Map<String, dynamic>> trend = [];
  bool failStats = false;
  bool failTrend = false;

  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async =>
      failStats ? Result.failure('stats unavailable') : Result.success(overallStats);

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async => Result.success(badges);

  @override
  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(int weeks,
      {String? studentId, DateTime? now}) async =>
      failTrend ? Result.failure('trend unavailable') : Result.success(trend);

  @override
  Future<Result<List<Map<String, dynamic>>>> getDailyTrend(int days,
      {String? studentId, DateTime? now}) async => Result.success(trend);

  @override
  Future<Result<Map<String, dynamic>>> getTopicProgress(String studentId, String topicId) async => Result.success(overallStats);

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async => Result.success([]);

  @override
  Future<Result<String>> getTopicMasteryLevel(String topicId, {String? studentId}) async => Result.success('');

  @override
  Future<Result<MasteryLevel>> getTopicMasteryLevelEnum(String topicId, {String? studentId}) async => Result.success(MasteryLevel.novice);

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async => Result.success('');

  @override
  Future<Result<String>> exportQuestionsAndAttemptsCSV(String studentId) async => Result.success('');

  @override
  Future<Result<String>> exportSessionHistoryCSV(String studentId) async => Result.success('');

  @override
  void updateLocalization(AppLocalizations l10n) {}
}

class _FailingStudyProgressTracker implements StudyProgressTracker {
  @override
  Future<Result<Map<String, dynamic>>> getOverallStats(String studentId, {DateTime? weekStart}) async =>
      Result.failure('stats unavailable');

  @override
  Future<Result<List<Map<String, dynamic>>>> getBadges(String studentId) async =>
      Result.failure('badges unavailable');

  @override
  Future<Result<List<Map<String, dynamic>>>> getWeeklyTrend(int weeks,
      {String? studentId, DateTime? now}) async =>
      Result.failure('trend unavailable');

  @override
  Future<Result<List<Map<String, dynamic>>>> getDailyTrend(int days,
      {String? studentId, DateTime? now}) async =>
      Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getTopicProgress(String studentId, String topicId) async => Result.success({});

  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(String studentId) async => Result.success([]);

  @override
  Future<Result<String>> getTopicMasteryLevel(String topicId, {String? studentId}) async => Result.success('');

  @override
  Future<Result<MasteryLevel>> getTopicMasteryLevelEnum(String topicId, {String? studentId}) async => Result.success(MasteryLevel.novice);

  @override
  Future<Result<String>> exportProgressCSV(String studentId) async => Result.success('');

  @override
  Future<Result<String>> exportQuestionsAndAttemptsCSV(String studentId) async => Result.success('');

  @override
  Future<Result<String>> exportSessionHistoryCSV(String studentId) async => Result.success('');

  @override
  void updateLocalization(AppLocalizations l10n) {}
}

class _FailingMasteryGraphService implements MasteryGraphService {
  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async =>
      Result.failure('mastery unavailable');

  @override
  Future<Result<MasteryState>> getTopicMastery(String studentId, String topicId) async => Result.success(MasteryState.initial(studentId: studentId, topicId: topicId));

  @override
  Future<Result<QuestionMasteryState>> getQuestionMastery(String studentId, String questionId) async => Result.success(QuestionMasteryState.initial(studentId: studentId, questionId: questionId, now: DateTime.now()));

  @override
  Future<Result<void>> recordTopicAttempt({required String studentId, required String topicId, required bool isCorrect, required int confidence, required int timeSpentMs, String? subtopicId, String? subjectId}) async => Result.success(null);

  @override
  Future<Result<void>> recordQuestionAttempt({required String studentId, required String questionId, required bool isCorrect, required int confidence, required int timeSpentMs, DateTime? sm2NextReview, DateTime? now}) async => Result.success(null);

  @override
  Future<Result<void>> recordAttempt({required String studentId, required String topicId, required String questionId, required bool isCorrect, required int confidence, required int timeSpentMs, String? subtopicId, String? subjectId, DateTime? sm2NextReview, DateTime? now}) async => Result.success(null);

  @override
  Future<Result<List<QuestionMasteryState>>> getQuestionsDueForReview(String studentId, {DateTime? asOf}) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(String studentId, {double threshold = 0.5}) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getTopicsNeedingReview(String studentId) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAllQuestionMastery(String studentId) async => Result.success([]);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async => Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(String studentId) async => Result.success({});

  @override
  Future<Result<void>> migrateLegacyQuestion({required String questionId, String? markscheme, String? correctAnswer, String? explanation}) async => Result.success(null);

  @override
  Future<Result<void>> saveEvaluation(QuestionEvaluation evaluation) async => Result.success(null);

  @override
  Future<Result<double>> getReadinessScore(String studentId, String topicId) async => Result.success(0.0);

  @override
  Future<Result<double>> getReviewUrgency(String studentId, String topicId) async => Result.success(0.0);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  MasteryStateRepository get masteryStateRepo => MasteryStateRepository();

  @override
  QuestionEvaluationRepository get questionEvaluationRepo => QuestionEvaluationRepository();

  @override
  QuestionMasteryStateRepository get questionMasteryRepo => QuestionMasteryStateRepository();

  @override
  TopicDependencyRepository get topicDependencyRepo => TopicDependencyRepository();
}

class _FailingAttemptRepository implements AttemptRepository {
  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async =>
      Result.failure('attempts unavailable');

  @override
  bool get isOpen => true;

  @override
  Future<Result<void>> ensureOpen() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(String studentId, String subjectId) async => Result.success([]);

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async => Result.success([]);

  @override
  Future<Result<List<StudentAttempt>>> getBySubject(String subjectId) async => Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async => Result.success({});

  @override
  Future<Result<void>> create(StudentAttempt attempt) async => Result.success(null);

  @override
  Future<Result<void>> put(String key, StudentAttempt item) async => Result.success(null);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> openBox(String boxName) async => Result.success(null);

  @override
  void attachBox(Box<StudentAttempt> box) {}

  @override
  Future<Result<void>> save(String key, StudentAttempt item) async => Result.success(null);

  @override
  Future<Result<StudentAttempt?>> get(String key) async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getAll() async => Result.success([]);

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);

  @override
  List<StudentAttempt> filterBy<K>(K Function(StudentAttempt) getter, K value) => [];

  @override
  Box<StudentAttempt> get box => _box!;
  Box<StudentAttempt>? _box;
}

List<String> _capturedLogs = [];
void _installLogCapture() {
  _capturedLogs.clear();
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

void _uninstallLogCapture() {
  debugPrint = debugPrintThrottled;
}

/// Extracts the text strings rendered into a PDF document's content
/// streams so unit tests can assert on what the export actually drew.
/// The `pdf` package deflates every content stream, so each stream is
/// inflated before its `(string)` operands are collected.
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
    for (final m
        in RegExp(r'<([0-9A-Fa-f]{4})>\s*<([0-9A-Fa-f]+)>').allMatches(content)) {
      codepoints.add(int.parse(m.group(2)!, radix: 16));
    }
  }
  return codepoints;
}

/// Every text run drawn into the PDF's content streams, in drawing order,
/// paired with the fill colour in effect for it. The `pdf` package writes
/// `r g b rg` before a run and splits a sentence into one run per word, so
/// callers match runs by their drawn text.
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

/// Asserts every drawn occurrence of [sentence] renders at >= [minContrast]
/// against the white page, matching its words run by run.
void _expectTextContrast(
  List<MapEntry<String, Color>> runs,
  String sentence, {
  double minContrast = 4.5,
}) {
  final words = sentence.split(' ');
  final starts = <int>[];
  for (var i = 0; i + words.length <= runs.length; i++) {
    var matches = true;
    for (var j = 0; j < words.length && matches; j++) {
      matches = runs[i + j].key == words[j];
    }
    if (matches) starts.add(i);
  }
  expect(starts, isNotEmpty, reason: '"$sentence" was not drawn');
  for (final start in starts) {
    for (var j = 0; j < words.length; j++) {
      final ratio = ColorUtils.contrastRatio(
        runs[start + j].value,
        const Color(0xFFFFFFFF),
      );
      expect(
        ratio,
        greaterThanOrEqualTo(minContrast),
        reason: '"${words[j]}" of "$sentence" is drawn at '
            '${ratio.toStringAsFixed(2)}:1 on white',
      );
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('ProgressExportService', () {
    late _FakeStudyProgressTracker mockTracker;
    late _FakeMasteryGraphService mockMastery;
    late _FakeAttemptRepository mockAttemptRepo;
    late ProgressExportService service;
    late AppLocalizations l10n;
    late AppLocalizations esL10n;
    late _CapturingSharePlatform sharePlatform;

    setUpAll(() async {
      await initializeDateFormatting();
      l10n = await AppLocalizations.delegate.load(const Locale('en'));
      esL10n = await AppLocalizations.delegate.load(const Locale('es'));
      // SharePlus binds to the platform on first use; install the capturing
      // fake before any test shares.
      sharePlatform = _CapturingSharePlatform();
      SharePlatform.instance = sharePlatform;
    });

    setUp(() {
      sharePlatform.calls.clear();
      sharePlatform.status = ShareResultStatus.success;
      mockTracker = _FakeStudyProgressTracker();
      mockMastery = _FakeMasteryGraphService();
      mockAttemptRepo = _FakeAttemptRepository();
      service = ProgressExportService(
        tracker: mockTracker,
        masteryService: mockMastery,
        attemptRepo: mockAttemptRepo,
      );
    });

    group('exportComprehensiveCSV', () {
      test('returns CSV with overall stats section', () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('Overall Statistics'));
        expect(csv.data, contains('10'));
        expect(csv.data, isNot(contains('Data Availability')));
      });

      test('partial overall stats map still produces a CSV with zeros',
          () async {
        // Regression (#2491): an unguarded `as num` cast on
        // totalStudyTimeHours aborted the whole CSV export when the
        // overall-stats map was missing keys.
        mockTracker.overallStats = {};
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        final lines = csv.data!.split('\n');
        final headerIndex =
            lines.indexWhere((line) => line.startsWith('Total Attempts,'));
        expect(headerIndex, isNot(-1));
        final statsRow = lines[headerIndex + 1].split(',');
        expect(statsRow[3], '0.0'); // Avg Time (s)
        expect(statsRow[4], '0.0'); // Total Hours
      });

      test('weekly trend section labels rows with the ISO week number, not the month', () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        // A week starting 2026-10-05 is in calendar month 10 but ISO
        // week 41. The old export rendered the month number as the week
        // ("2026-W10"), mislabeling the Week column.
        mockTracker.trend = [
          {
            'week': 2026,
            'weekStart': DateTime(2026, 10, 5),
            'month': 10,
            'weekNumber': 41,
            'attempts': 5,
            'accuracy': 80,
            'improvement': 0.0,
            'isGap': false,
          },
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('2026-W41'));
        expect(csv.data, isNot(contains('2026-W10')));
      });

      test('escapes ids with separators and doubles badge quotes (#590)',
          () async {
        mockTracker.overallStats = {};
        mockMastery.states = [
          MasteryState(
            studentId: 'student1',
            topicId: 'Forces, motion',
            lastAttempt: DateTime(2026, 1, 1),
            lastUpdated: DateTime(2026, 1, 1),
            masteryLevel: MasteryLevel.novice,
            accuracy: 0.4,
          ),
        ];
        mockTracker.badges = [
          {
            'name': 'The "Ace"',
            'description': 'Line one\nline two, with comma',
            'unlockedAt': DateTime.utc(2026, 1, 1),
          },
        ];
        mockAttemptRepo.attempts = [
          StudentAttempt(
            id: 'a1',
            studentId: 'student1',
            questionId: 'q,imported',
            subjectId: 'Physics "HL"',
            timestamp: DateTime(2026, 1, 1),
          ),
        ];

        final csv = await service.exportComprehensiveCSV('student1');

        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('"q,imported","Physics ""HL""",'));
        expect(csv.data, contains('"Forces, motion",'));
        expect(csv.data, isNot(contains(',Forces, motion,')));
        expect(
          csv.data,
          contains('"The ""Ace""","Line one\nline two, with comma","2026-01-01T00:00:00.000Z"'),
        );
      });

      test('mastery level column stays invariant English for es locale',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockMastery.states = [
          MasteryState(
            studentId: 'student1',
            topicId: 'topic-1',
            lastAttempt: DateTime(2026, 1, 1),
            lastUpdated: DateTime(2026, 1, 1),
            masteryLevel: MasteryLevel.novice,
            accuracy: 0.4,
          ),
          MasteryState(
            studentId: 'student1',
            topicId: 'topic-2',
            lastAttempt: DateTime(2026, 1, 2),
            lastUpdated: DateTime(2026, 1, 2),
            masteryLevel: MasteryLevel.proficient,
            accuracy: 0.8,
          ),
        ];
        final csv = await service.exportComprehensiveCSV('student1',
            l10n: esL10n);
        expect(csv.isSuccess, isTrue);
        // CSV is data and must stay locale-independent even though an
        // es AppLocalizations was passed (AGENTS.md CSV invariant rule).
        expect(csv.data, contains('Novice'));
        expect(csv.data, contains('Proficient'));
        expect(csv.data, isNot(contains('Novato')));
        expect(csv.data, isNot(contains('Competente')));
      });

      test('badge row with embedded quotes round-trips through a CSV parser',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockTracker.badges = [
          {
            'name': 'Sharp "Shooter"',
            'description': 'Answered, "fast"\nand well',
            'unlockedAt': '2026-01-01T00:00:00.000',
          },
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        final lines = csv.data!.split('\n');
        final badgeHeader = lines.indexWhere((l) => l == 'Badge Name,Description,Date Unlocked');
        expect(badgeHeader, isNot(-1));
        // The badge row may itself contain a quoted newline, so parse the
        // first record from the raw tail instead of splitting lines.
        final tail = lines.sublist(badgeHeader + 1).join('\n');
        final record = parseFirstCsvRecord(tail);
        expect(record.cells[0], 'Sharp "Shooter"');
        expect(record.cells[1], 'Answered, "fast"\nand well');
        // Master renders the badge date as a normalized UTC instant, so the
        // expectation is computed rather than hardcoded (keep the test
        // timezone-independent).
        expect(
          record.cells[2],
          DateTime.parse('2026-01-01T00:00:00.000').toUtc().toIso8601String(),
        );
      });

      test('badge cells with formula prefixes are neutralized', () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockTracker.badges = [
          {
            'name': '=HYPERLINK("http://evil","x")',
            'description': '+cmd|\'/C calc\'!A0',
            'unlockedAt': '2026-01-01T00:00:00.000',
          },
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        final lines = csv.data!.split('\n');
        final badgeHeader = lines.indexWhere((l) => l == 'Badge Name,Description,Date Unlocked');
        final cells = parseCsvRow(lines[badgeHeader + 1]);
        expect(cells[0], "'=HYPERLINK(\"http://evil\",\"x\")");
        expect(cells[1], "'+cmd|'/C calc'!A0");
        for (final c in cells.sublist(0, 2)) {
          expect(RegExp(r"^[=+\-@\t\r]").hasMatch(c), isFalse);
        }
      });

      test('attempt rows neutralize formula prefixes in question and subject IDs',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockAttemptRepo.attempts = [
          StudentAttempt(
            id: 'a1',
            studentId: 'student1',
            questionId: '=HYPERLINK("http://evil","x")',
            subjectId: '+cmd|\'/C calc\'!A0',
            timestamp: DateTime(2026, 1, 1),
          ),
          StudentAttempt(
            id: 'a2',
            studentId: 'student1',
            questionId: '@evil',
            subjectId: '-minus',
            timestamp: DateTime(2026, 1, 2),
          ),
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        final lines = csv.data!.split('\n');
        final attemptsHeader = lines.indexWhere(
            (l) => l == 'Question ID,Subject ID,Correct,Time (s),Timestamp');
        expect(attemptsHeader, isNot(-1));
        final first = parseCsvRow(lines[attemptsHeader + 1]);
        expect(first[0], "'=HYPERLINK(\"http://evil\",\"x\")");
        expect(first[1], "'+cmd|'/C calc'!A0");
        final second = parseCsvRow(lines[attemptsHeader + 2]);
        expect(second[0], "'@evil");
        expect(second[1], "'-minus");
        for (final c in [...first.sublist(0, 2), ...second.sublist(0, 2)]) {
          expect(RegExp(r"^[=+\-@\t\r]").hasMatch(c), isFalse);
        }
      });
    });

    group('CSV share encoding (#2406)', () {
      test('shareComprehensiveCSV emits UTF-8 with exactly one BOM',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 1, 'correctAttempts': 1, 'accuracy': 1.0,
          'avgTimePerQuestion': 5.0, 'totalStudyTimeHours': 0.1,
          'weeklyActivity': 1, 'dailyActivity': 1, 'topicsStudied': 1,
        };
        mockTracker.badges = [
          {
            'name': 'Primera pregunta',
            'description': '¡Respondió su primera pregunta!',
            'unlockedAt': '2026-01-01',
          },
        ];

        final result =
            await service.shareComprehensiveCSV('student1', 'progress', l10n);

        expect(result.isSuccess, isTrue);
        final bytes =
            await sharePlatform.calls.single.files!.single.readAsBytes();
        expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
        expect(bytes.skip(3).take(3).toList(),
            isNot(equals([0xEF, 0xBB, 0xBF])));
        final decoded = utf8.decode(bytes.sublist(3));
        expect(decoded, isNot(startsWith('\uFEFF')));
        expect(decoded, contains('¡Respondió su primera pregunta!'));
      });

      test('shareComprehensiveJSON stays BOM-free', () async {
        mockAttemptRepo.attempts = [
          StudentAttempt(
            id: 'a1',
            studentId: 'student1',
            questionId: 'q1',
            subjectId: 's1',
            timestamp: DateTime(2026, 1, 15, 10, 30),
          ),
        ];
        final result =
            await service.shareComprehensiveJSON('student1', 'progress', l10n);

        expect(result.isSuccess, isTrue);
        final bytes =
            await sharePlatform.calls.single.files!.single.readAsBytes();
        expect(bytes.take(3).toList(), isNot(equals([0xEF, 0xBB, 0xBF])));
        expect(bytes.first, '{'.codeUnitAt(0));
        // Attempt timestamps cross the share boundary as UTC ISO-8601.
        final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        final attemptTs =
            ((decoded['attempts'] as List).single as Map)['timestamp'] as String;
        expect(attemptTs.endsWith('Z'), isTrue);
      });

      test('a dismissed share sheet is reported as dismissed (#1334)',
          () async {
        sharePlatform.status = ShareResultStatus.dismissed;

        final result =
            await service.shareComprehensiveJSON('student1', 'progress', l10n);

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.dismissed);
      });

      test('an unavailable share result is surfaced distinctly (#1334)',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 1, 'correctAttempts': 1, 'accuracy': 1.0,
          'avgTimePerQuestion': 5.0, 'totalStudyTimeHours': 0.1,
          'weeklyActivity': 1, 'dailyActivity': 1, 'topicsStudied': 1,
        };
        sharePlatform.status = ShareResultStatus.unavailable;

        final result =
            await service.shareComprehensiveCSV('student1', 'progress', l10n);

        expect(result.isSuccess, isTrue);
        expect(result.data, ShareOutcome.unavailable);
      });
    });

    group('exportComprehensivePDF', () {
      test('returns non-empty bytes', () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        final bytes = await service.exportComprehensivePDF("student1", l10n);
        expect(bytes.isSuccess, isTrue);
        expect(bytes.data, isNotEmpty);
      });

      // #4161: the empty-state sentences were drawn in grey500 (2.68:1 on
      // white), below the WCAG 4.5:1 bar for body text, while neighbouring
      // metadata in the same report already used grey600 (4.61:1).
      test('empty-state sentences meet the 4.5:1 text contrast bar on white',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 0, 'correctAttempts': 0, 'accuracy': 0.0,
          'avgTimePerQuestion': 0.0, 'totalStudyTimeHours': 0.0,
          'weeklyActivity': 0, 'dailyActivity': 0, 'topicsStudied': 0,
        };
        final bytes = await service.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final runs = _extractPdfTextRuns(bytes.data!);
        for (final sentence in [l10n.pdfNoMasteryData, l10n.pdfNoBadges]) {
          _expectTextContrast(runs, sentence);
        }
      });

      // #2000: non-Latin topic and badge text must be drawn as text
      // instead of silently becoming placeholder boxes.
      test('renders non-Latin topic and badge text as text', () async {
        const topicId = '数学';
        const badgeName = '金牌';
        const badgeDescription = '化学';
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockTracker.badges = [
          {
            'name': badgeName,
            'description': badgeDescription,
            'unlockedAt': '2026-01-01',
          },
        ];
        mockMastery.states = [
          MasteryState.initial(studentId: 'student1', topicId: topicId),
        ];

        final bytes = await service.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractToUnicodeCodepoints(bytes.data!);
        for (final rune in '$topicId$badgeName$badgeDescription'.runes) {
          expect(
            rendered,
            contains(rune),
            reason: 'U+${rune.toRadixString(16).toUpperCase()} was not drawn',
          );
        }
      });

      test('avg time per question uses the locale decimal separator',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 10,
          'correctAttempts': 7,
          'accuracy': 0.7,
          'avgTimePerQuestion': 12.5,
          'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3,
          'dailyActivity': 1,
          'topicsStudied': 2,
        };
        // Regression: the avg-time cell used raw string interpolation,
        // which always emits a period separator ("12.5s") regardless of
        // locale. PDF exports are user-facing and must use the user's
        // locale (AGENTS.md i18n convention), so es renders "12,5s".
        final bytes = await service.exportComprehensivePDF('student1', esL10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(rendered.any((s) => s.contains('12,5')), isTrue);
        expect(rendered.any((s) => s.contains('12.5')), isFalse);
      });

      test('recent activity renders attempts in the PDF without error',
          () async {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockAttemptRepo.attempts = [
          StudentAttempt(
            id: 'q1_1',
            studentId: 'student1',
            questionId: 'q1',
            subjectId: 's1',
            timestamp: DateTime(2026, 1, 1),
          ),
          StudentAttempt(
            id: 'q2_2',
            studentId: 'student1',
            questionId: 'q2',
            subjectId: 's1',
            timestamp: DateTime(2026, 1, 10),
          ),
        ];
        final bytes = await service.exportComprehensivePDF("student1", l10n);
        expect(bytes.isSuccess, isTrue);
        expect(bytes.data, isNotEmpty);
      });

      test('partial overall stats map renders zeroed PDF cells, never null',
          () async {
        // Regression: the PDF export used to fall back to an empty map
        // when a read failed, rendering literal "null" (and "nulls" for
        // avg time) cells in the Overall Statistics table instead of the
        // zeroed defaults the JSON/CSV exports use. A successful read with
        // a partial map (same idea as the CSV #2491 test) must render the
        // same zeroed cells.
        mockTracker.overallStats = {};
        final bytes = await service.exportComprehensivePDF('student1', l10n);

        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(rendered.where((s) => s.contains('null')), isEmpty);
        expect(rendered, contains('Total'));
        expect(rendered, contains('Attempts'));
        expect(rendered, contains('0'));
      });

      // #2541: a fully failed export must not masquerade as a zeroed
      // success - it returns a failure naming the unreadable sections.
      test('returns failure when every source fails instead of zeroed success',
          () async {
        final bytes = await ProgressExportService(
          tracker: _FailingStudyProgressTracker(),
          masteryService: _FailingMasteryGraphService(),
          attemptRepo: _FailingAttemptRepository(),
        ).exportComprehensivePDF('student1', l10n);

        expect(bytes.isFailure, isTrue);
        expect(bytes.error, contains('overall statistics'));
      });

      test('renders a data-unavailable note when only some sources fail',
          () async {
        final tracker = _FakeStudyProgressTracker()
          ..overallStats = {
            'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
            'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
            'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
          };
        final bytes = await ProgressExportService(
          tracker: tracker,
          masteryService: _FakeMasteryGraphService(),
          attemptRepo: _FailingAttemptRepository(),
        ).exportComprehensivePDF('student1', l10n);

        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(rendered.where((s) => s.contains('null')), isEmpty);
        final joined = rendered.join(' ');
        expect(joined, contains('could not be loaded'));
        expect(joined, contains('attempts'));
      });

    });

    group('PDF topic names and locale badge dates', () {
      const topicId = 'topic_1700000000000_1';
      final unlockedAt = DateTime(2026, 1, 15, 10, 30);

      ProgressExportService serviceWithTopics(Map<String, Topic> topics,
          {Set<String> failing = const {}}) {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
        mockMastery.states = [
          MasteryState(
            studentId: 'student1',
            topicId: topicId,
            lastAttempt: DateTime(2026, 1, 10),
            lastUpdated: DateTime(2026, 1, 10),
            masteryLevel: MasteryLevel.developing,
            accuracy: 0.6,
          ),
        ];
        mockTracker.badges = [
          {
            'name': 'First Steps',
            'description': 'Earned a first badge',
            'unlockedAt': unlockedAt.toIso8601String(),
          },
        ];
        return ProgressExportService(
          tracker: mockTracker,
          masteryService: mockMastery,
          attemptRepo: mockAttemptRepo,
          topicRepository: _FakeTopicRepository()
            ..topics.addAll(topics)
            ..failing.addAll(failing),
        );
      }

      test('Topic column shows the topic name, not the raw topic id',
          () async {
        final svc = serviceWithTopics({
          topicId: Topic(
            id: topicId,
            subjectId: 'subject-1',
            title: 'Algebra Basics',
            description: '',
            syllabusText: '',
          ),
        });
        final bytes = await svc.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        // The pdf package splits cell text into per-word operands.
        expect(rendered.join(' '), contains('Algebra Basics'));
        expect(rendered.any((s) => s.contains(topicId)), isFalse);
      });

      test('Topic column falls back to the raw id only when the lookup '
          'misses', () async {
        final svc = serviceWithTopics({});
        final bytes = await svc.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(rendered.any((s) => s.contains(topicId)), isTrue);
      });

      test('Topic column keeps the raw id when the lookup fails', () async {
        final svc = serviceWithTopics({}, failing: {topicId});
        final bytes = await svc.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(rendered.any((s) => s.contains(topicId)), isTrue);
      });

      test('Topic column keeps the raw id when the topic title is empty',
          () async {
        final svc = serviceWithTopics({
          topicId: Topic(
            id: topicId,
            subjectId: 'subject-1',
            title: '',
            description: '',
            syllabusText: '',
          ),
        });
        final bytes = await svc.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(rendered.any((s) => s.contains(topicId)), isTrue);
      });

      test('Date Unlocked is formatted for the locale, not ISO-8601',
          () async {
        final svc = serviceWithTopics({});
        final bytes = await svc.exportComprehensivePDF('student1', l10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        // Cell text is split into per-word operands by the pdf
        // package, so compare against the rejoined stream text. ICU puts a
        // narrow no-break space before the AM/PM marker in en; the extracted
        // operands are joined with plain spaces, so normalize both sides.
        String norm(String s) => s.replaceAll('\u202f', ' ');
        expect(
          norm(rendered.join(' ')),
          contains(norm(localizedDateTime(unlockedAt, l10n.localeName))),
        );
        expect(rendered.any((s) => s.contains('2026-01-15T10:30')), isFalse);
      });

      test('Date Unlocked follows the es locale in the PDF', () async {
        final svc = serviceWithTopics({});
        final bytes = await svc.exportComprehensivePDF('student1', esL10n);
        expect(bytes.isSuccess, isTrue);
        final rendered = _extractPdfStrings(bytes.data!);
        expect(
          rendered.join(' '),
          contains(localizedDateTime(unlockedAt, esL10n.localeName)),
        );
        expect(rendered.any((s) => s.contains('2026-01-15T10:30')), isFalse);
      });

      test('masteryTableRows prefers the resolved title over the id', () {
        final state = MasteryState(
          studentId: 'student1',
          topicId: 't1',
          lastAttempt: DateTime(2026, 1, 10),
          lastUpdated: DateTime(2026, 1, 10),
          masteryLevel: MasteryLevel.novice,
        );
        final rows = ProgressExportService.masteryTableRows(
            [state], {'t1': 'Algebra Basics'}, l10n);
        expect(rows.single.first, 'Algebra Basics');
        final fallback =
            ProgressExportService.masteryTableRows([state], {}, l10n);
        expect(fallback.single.first, 't1');
      });

      test('masteryTableRows renders a distinct localized label for '
          'every mastery level', () {
        final states = MasteryLevel.values
            .map((level) => MasteryState(
                  studentId: 'student1',
                  topicId: 't-${level.name}',
                  lastAttempt: DateTime(2026, 1, 10),
                  lastUpdated: DateTime(2026, 1, 10),
                  masteryLevel: level,
                ))
            .toList();
        final rows =
            ProgressExportService.masteryTableRows(states, {}, l10n);
        expect(rows, hasLength(MasteryLevel.values.length));
        expect(rows.map((row) => row[4]).toSet(),
            hasLength(MasteryLevel.values.length));
      });

      test('badgeDateCell formats ISO strings and passes through '
          'unparseable values', () {
        final iso = '2026-01-15T10:30:00.000Z';
        expect(
          ProgressExportService.badgeDateCell(iso, l10n),
          localizedDateTime(DateTime.parse(iso), l10n.localeName),
        );
        expect(
          ProgressExportService.badgeDateCell('not-a-date', l10n),
          'not-a-date',
        );
      });
    });

    group('UTC timestamps and ISO week-year in data exports', () {
      final localTs = DateTime(2026, 1, 15, 10, 30);

      void seedStats() {
        mockTracker.overallStats = {
          'totalAttempts': 10, 'correctAttempts': 7, 'accuracy': 0.7,
          'avgTimePerQuestion': 30.0, 'totalStudyTimeHours': 5.0,
          'weeklyActivity': 3, 'dailyActivity': 1, 'topicsStudied': 2,
        };
      }

      test('JSON export carries UTC offsets that round-trip to the '
          'same instant', () async {
        seedStats();
        mockAttemptRepo.attempts = [
          StudentAttempt(
            id: 'a1',
            studentId: 'student1',
            questionId: 'q1',
            subjectId: 's1',
            timestamp: localTs,
          ),
        ];
        mockMastery.states = [
          MasteryState(
            studentId: 'student1',
            topicId: 'topic-1',
            lastAttempt: localTs,
            lastUpdated: localTs,
            masteryLevel: MasteryLevel.novice,
          ),
        ];
        final result = await service.exportComprehensiveJSON('student1', l10n);
        expect(result.isSuccess, isTrue);
        final decoded = jsonDecode(result.data!) as Map<String, dynamic>;
        expect((decoded['exportDate'] as String).endsWith('Z'), isTrue);
        final attempts = decoded['attempts'] as List;
        final attemptTs = attempts.single['timestamp'] as String;
        expect(attemptTs.endsWith('Z'), isTrue);
        expect(
          DateTime.parse(attemptTs).millisecondsSinceEpoch,
          localTs.millisecondsSinceEpoch,
        );
        final mastery = decoded['topicMastery'] as List;
        expect((mastery.single['lastAttempt'] as String).endsWith('Z'),
            isTrue);
        expect((mastery.single['lastUpdated'] as String).endsWith('Z'),
            isTrue);
      });

      test('CSV export carries UTC offsets for attempts, mastery and '
          'badges', () async {
        seedStats();
        mockAttemptRepo.attempts = [
          StudentAttempt(
            id: 'a1',
            studentId: 'student1',
            questionId: 'q1',
            subjectId: 's1',
            timestamp: localTs,
          ),
        ];
        mockMastery.states = [
          MasteryState(
            studentId: 'student1',
            topicId: 'topic-1',
            lastAttempt: localTs,
            lastUpdated: localTs,
            masteryLevel: MasteryLevel.novice,
          ),
        ];
        mockTracker.badges = [
          {
            'name': 'First Steps',
            'description': 'Earned a first badge',
            'unlockedAt': localTs.toIso8601String(),
          },
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        final utc = localTs.toUtc().toIso8601String();
        expect(utc.endsWith('Z'), isTrue);
        // Attempt + mastery Last Practiced columns.
        expect(csv.data, contains(utc));
        // Badge Date Unlocked is normalized to UTC as well.
        expect(csv.data, contains('"$utc"'));
      });

      test('CSV badge dates fall back to the raw value when unparseable '
          'or null', () async {
        seedStats();
        mockTracker.badges = [
          {'name': 'Raw', 'description': 'd1', 'unlockedAt': 'not-a-date'},
          {'name': 'Missing', 'description': 'd2', 'unlockedAt': null},
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('"Raw","d1","not-a-date"'));
        expect(csv.data, contains('"Missing","d2",""'));
      });

      test('weekly trend row for the week starting 2025-12-29 reads '
          '2026-W01, never 2025-W01', () async {
        seedStats();
        mockTracker.trend = [
          {
            'week': 2026,
            'weekStart': DateTime(2025, 12, 29),
            'month': 12,
            'weekNumber': 1,
            'attempts': 3,
            'accuracy': 90,
            'improvement': 0.0,
            'isGap': false,
          },
        ];
        final csv = await service.exportComprehensiveCSV('student1');
        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('2026-W01'));
        expect(csv.data, isNot(contains('2025-W01')));
      });
    });

    group('dateRangeLabel', () {
      final oldestFirst = [
        StudentAttempt(
          id: 'q1_1',
          studentId: 'student1',
          questionId: 'q1',
          subjectId: 's1',
          timestamp: DateTime(2026, 1, 1),
        ),
        StudentAttempt(
          id: 'q2_2',
          studentId: 'student1',
          questionId: 'q2',
          subjectId: 's1',
          timestamp: DateTime(2026, 1, 10),
        ),
      ];

      test('renders the range oldest to newest', () async {
        // Regression: the PDF used to pass attempts.last (newest) as
        // the range start, producing "Date range: Jan 10 to Jan 1".
        expect(
          ProgressExportService.dateRangeLabel(oldestFirst, l10n),
          'Date range: 1/1/2026 to 1/10/2026',
        );
      });

      test('sorts attempts before rendering, newest-first input included',
          () async {
        expect(
          ProgressExportService.dateRangeLabel(oldestFirst.reversed.toList(), l10n),
          'Date range: 1/1/2026 to 1/10/2026',
        );
      });

      test('returns a placeholder for an empty attempt list instead of '
          'throwing', () async {
        expect(
          () => ProgressExportService.dateRangeLabel([], l10n),
          returnsNormally,
        );
        expect(ProgressExportService.dateRangeLabel([], l10n), '-');
      });
    });

    group('masked Result failures', () {
      ProgressExportService failingService() => ProgressExportService(
            tracker: _FailingStudyProgressTracker(),
            masteryService: _FailingMasteryGraphService(),
            attemptRepo: _FailingAttemptRepository(),
          );

      test('exportComprehensiveJSON fails naming every unreadable section',
          () async {
        final result =
            await failingService().exportComprehensiveJSON('student1', l10n);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Export incomplete'));
        expect(result.error, contains('overall statistics'));
        expect(result.error, contains('topic mastery'));
        expect(result.error, contains('attempts'));
        expect(result.error, contains('badges'));
        // Raw error context is kept for diagnosis.
        expect(result.error, contains('stats unavailable'));
        expect(result.error, contains('badges unavailable'));
      });

      test('exportComprehensiveCSV also names the weekly trend', () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final result = await failingService()
            .exportComprehensiveCSV('student1', l10n: l10n);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('weekly trend'));
        expect(result.error, contains('trend unavailable'));
        // One collected warning for the whole export, not one per source.
        final warnings = _capturedLogs.where((l) => l.contains('[W]')).toList();
        expect(warnings, hasLength(1));
        expect(warnings.single, contains('Export incomplete'));
      });

      test('exportComprehensivePDF fails instead of rendering empty sections',
          () async {
        final result =
            await failingService().exportComprehensivePDF('student1', l10n);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Export incomplete'));
        expect(result.error, contains('overall statistics'));
      });

      test('shareComprehensiveJSON propagates the export failure', () async {
        final result = await failingService()
            .shareComprehensiveJSON('student1', 'file', l10n);

        expect(result.isFailure, isTrue);
        expect(result.error, contains('Export incomplete'));
        expect(sharePlatform.calls, isEmpty);
      });

      // #2541: one unreadable source no longer aborts the export; the
      // section is named in `failedSections` so its zeros/empties are
      // distinguishable from real ones, and the other sections render.
      test('one unreadable source exports with only that section named (#2541)',
          () async {
        final result = await ProgressExportService(
          tracker: mockTracker,
          masteryService: _FailingMasteryGraphService(),
          attemptRepo: mockAttemptRepo,
        ).exportComprehensiveJSON('student1', l10n);

        expect(result.isSuccess, isTrue);
        final payload = jsonDecode(result.data!) as Map<String, dynamic>;
        expect(payload['failedSections'], ['topicMastery']);
        expect(payload['topicMastery'], isEmpty);
      });

      test('shareComprehensiveJSON hands a successful export to the share sheet',
          () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);

        final result =
            await service.shareComprehensiveJSON('student1', 'file', l10n);

        expect(result.isSuccess, isTrue);
        // SharePlus binds to SharePlatform.instance on first use, so the
        // capturing platform installed in setUpAll is the one that receives
        // the payload (a freshly assigned instance would never be consulted).
        expect(sharePlatform.calls, hasLength(1),
            reason: 'the JSON must reach the share sheet, not abort early');
        expect(sharePlatform.calls.single.files, hasLength(1));
        expect(sharePlatform.calls.single.files!.single.mimeType,
            'application/json');
        final warnings = _capturedLogs.where((l) => l.contains('[W]')).toList();
        expect(warnings, isEmpty);
      });
    });

    group('partial failures stay exportable with failedSections (#2541)', () {
      test('JSON payload names the failed section', () async {
        service = ProgressExportService(
          tracker: mockTracker,
          masteryService: mockMastery,
          attemptRepo: _FailingAttemptRepository(),
        );

        final result = await service.exportComprehensiveJSON("student1", l10n);

        expect(result.isSuccess, isTrue);
        final payload = jsonDecode(result.data!) as Map<String, dynamic>;
        expect(payload['failedSections'], ['attempts']);
        expect(payload['attempts'], isEmpty);
        expect(payload['overallStats'], isNotNull);
      });

      test('CSV carries a data-availability section naming the failed source',
          () async {
        mockTracker.failTrend = true;

        final result = await service.exportComprehensiveCSV("student1", l10n: l10n);

        expect(result.isSuccess, isTrue);
        expect(result.data, contains('=== Data Availability ==='));
        expect(result.data, contains('weeklyTrend'));
      });

      test('failed overall stats fall back to named zeroed defaults', () async {
        mockTracker.failStats = true;

        final result = await service.exportComprehensiveJSON("student1", l10n);

        expect(result.isSuccess, isTrue);
        final payload = jsonDecode(result.data!) as Map<String, dynamic>;
        expect(payload['failedSections'], ['overallStats']);
        final stats = payload['overallStats'] as Map<String, dynamic>;
        expect(stats['totalAttempts'], 0);
      });
    });
  });
}
