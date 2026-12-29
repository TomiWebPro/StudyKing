import 'package:studyking/core/utils/csv_utils.dart';
import 'dart:convert';
import 'dart:io';

import '../data/enums.dart';
import '../data/models/markscheme_model.dart';
import '../data/models/question_model.dart';
import '../../core/errors/result.dart';
import 'id_generator.dart';
import 'enum_decode_utils.dart';
import 'logger.dart';
import 'string_extensions.dart';

enum ConflictStrategy { skipExisting, overwrite }

class CsvImportResult {
  final List<Question> questions;
  final List<String> skippedRows;
  final int skippedDueToConflict;

  const CsvImportResult({
    required this.questions,
    this.skippedRows = const [],
    this.skippedDueToConflict = 0,
  });

  int get malformedCount => skippedRows.length;
  int get totalSkipped => skippedRows.length + skippedDueToConflict;
}

class QuestionImportUtils {
  static final Logger _logger = const Logger('QuestionImportUtils');

  static Future<Result<List<Question>>> importFromJson(
    String filePath, {
    Set<String> existingIds = const {},
    ConflictStrategy strategy = ConflictStrategy.skipExisting,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return Result.failure('File_not_found: $filePath');
      }
      final jsonStr = await file.readAsString();
      final jsonList = _decodeQuestionList(jsonStr);
      final questions = <Question>[];
      var skipped = 0;
      // Ids already produced by this file: a duplicate row would silently
      // overwrite the first one in Hive while both are reported as saved
      // (#2457), so the second occurrence is skipped and counted instead.
      final seenIds = <String>{};
      for (final json in jsonList) {
        final q = Question.fromJson(json as Map<String, dynamic>);
        if (existingIds.contains(q.id)) {
          if (strategy == ConflictStrategy.skipExisting) {
            skipped++;
            continue;
          }
        }
        if (!seenIds.add(q.id)) {
          skipped++;
          continue;
        }
        questions.add(q);
      }
      _logger.i('Imported ${questions.length} questions from JSON ($skipped skipped)');
      return Result.success(questions);
    } catch (e) {
      _logger.w('Failed to import JSON', e);
      return Result.failure(e.toString());
    }
  }

  static Future<Result<CsvImportResult>> importFromCsv(
    String filePath, {
    Set<String> existingIds = const {},
    ConflictStrategy strategy = ConflictStrategy.skipExisting,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return Result.failure('File_not_found: $filePath');
      }
      final lines = splitCsvRecords(await file.readAsString());
      if (lines.length < 2) {
        return Result.success(const CsvImportResult(questions: []));
      }
      final questions = <Question>[];
      var skipped = 0;
      final malformedRows = <String>[];
      // Ids already produced by this file: a duplicate row would silently
      // overwrite the first one in Hive while both are reported as saved
      // (#2457), so the second occurrence is skipped and counted instead.
      final seenIds = <String>{};
      for (var i = 1; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        final q = _parseCsvRow(line);
        if (q == null) {
          malformedRows.add(line);
          continue;
        }
        if (existingIds.contains(q.id)) {
          if (strategy == ConflictStrategy.skipExisting) {
            skipped++;
            continue;
          }
        }
        if (!seenIds.add(q.id)) {
          skipped++;
          continue;
        }
        questions.add(q);
      }
      if (malformedRows.isNotEmpty) {
        _logger.w(
          'CSV import skipped ${malformedRows.length} malformed row(s)',
        );
      }
      _logger.i(
        'Imported ${questions.length} questions from CSV ($skipped skipped, ${malformedRows.length} malformed)',
      );
      return Result.success(
        CsvImportResult(
          questions: questions,
          skippedRows: malformedRows,
          skippedDueToConflict: skipped,
        ),
      );
    } catch (e) {
      _logger.w('Failed to import CSV', e);
      return Result.failure(e.toString());
    }
  }

  static Question? _parseCsvRow(String line) {
    try {
      final values = _parseCsvLine(line);
      final colCount = values.length;

      if (colCount >= 18) {
        return _parseCsvRowV18(values);
      }
      if (colCount >= 13) {
        return _parseCsvRowV13(values);
      }
      _logger.w('Failed to parse question CSV row: insufficient columns ($colCount): $line');
      return null;
    } catch (e, stackTrace) {
      _logger.w('Failed to parse question CSV row', e, stackTrace);
      _logger.w('Failed to parse question CSV row: $line', e);
      return null;
    }
  }

  static Question _parseCsvRowV18(List<String> values) {
    final options = values[8].split('|').where((s) => s.isNotEmpty).toList();
    final correctAnswer = values[10].trim();
    final markscheme = correctAnswer.isNotEmpty
        ? Markscheme(correctAnswer: correctAnswer)
        : null;

    final type = _parseType(values[2]);

    DateTime createdAt;
    try {
      createdAt = DateTime.parse(values[16]);
    } catch (e) {
      _logger.w('Failed to parse createdAt from CSV (v18): $e');
      createdAt = DateTime.now();
    }
    DateTime updatedAt;
    try {
      updatedAt = DateTime.parse(values[17]);
    } catch (e) {
      _logger.w('Failed to parse updatedAt from CSV (v18): $e');
      updatedAt = DateTime.now();
    }

    DateTime? nextReview;
    if (values[15].isNotEmpty) {
      try {
        nextReview = DateTime.parse(values[15]);
      } catch (e) {
        _logger.w('Failed to parse nextReview from CSV (v18): $e');
      }
    }

    // Column 19 (optional, trailing) carries the SM-2 state. A row without it
    // (legacy 18-column export) or with an empty cell keeps `nextReview` only.
    // A non-empty cell that is not a JSON object is dropped together with
    // `nextReview`, so an imported question is never scheduled while its
    // engine state restarts from zero (#3426).
    String? srDataJson;
    if (values.length > 18 && values[18].trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(values[18]);
        if (decoded is Map<String, dynamic>) {
          srDataJson = values[18];
        } else {
          _logger.w(
            'Invalid srDataJson in CSV (not a JSON object); dropping it and nextReview',
          );
          nextReview = null;
        }
      } catch (e) {
        _logger.w('Failed to parse srDataJson from CSV (v18): $e');
        nextReview = null;
      }
    }

    return Question(
      id: values[0].isNotEmpty ? values[0] : IdGenerator.generate('question'),
      text: values[1],
      type: type,
      difficulty: int.tryParse(values[3]) ?? 1,
      subjectId: values[4],
      topicId: values[5],
      variantIds: values[6].split('|').where((s) => s.isNotEmpty).toList(),
      sourceIds: values[7].split('|').where((s) => s.isNotEmpty).toList(),
      options: options,
      allowedAnswerTypes: values[9],
      markscheme: markscheme,
      explanation: values[11].isNotEmpty ? values[11] : null,
      tags: values[12].split(';').where((s) => s.isNotEmpty).toList(),
      model: values[13].isNotEmpty ? values[13] : null,
      difficultyText: values[14].isNotEmpty ? values[14] : null,
      nextReview: nextReview,
      srDataJson: srDataJson,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  static Question _parseCsvRowV13(List<String> values) {
    final options = values[7].split('|').where((s) => s.isNotEmpty).toList();
    final correctAnswer = values[8].trim();
    final markscheme = correctAnswer.isNotEmpty
        ? Markscheme(correctAnswer: correctAnswer)
        : null;

    final type = _parseType(values[2]);

    DateTime createdAt;
    try {
      createdAt = DateTime.parse(values[11]);
    } catch (e) {
      _logger.w('Failed to parse createdAt from CSV (v13): $e');
      createdAt = DateTime.now();
    }
    DateTime updatedAt;
    try {
      updatedAt = DateTime.parse(values[12]);
    } catch (e) {
      _logger.w('Failed to parse updatedAt from CSV (v13): $e');
      updatedAt = DateTime.now();
    }

    return Question(
      id: values[0].isNotEmpty ? values[0] : IdGenerator.generate('question'),
      text: values[1],
      type: type,
      difficulty: int.tryParse(values[3]) ?? 1,
      subjectId: values[4],
      topicId: values[5],
      sourceIds: values[6].split('|').where((s) => s.isNotEmpty).toList(),
      options: options,
      markscheme: markscheme,
      explanation: values[9].isNotEmpty ? values[9] : null,
      model: values[10].isNotEmpty ? values[10] : null,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  static QuestionType _parseType(String typeValue) {
    return EnumDecodeUtils.enumAt(
      QuestionType.values,
      int.tryParse(typeValue),
      fallback: QuestionType.singleChoice,
      context: 'CSV question type "$typeValue"',
    );
  }

  static List<String> _parseCsvLine(String line) {
    final result = <String>[];
    var current = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            current.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          current.write(c);
        }
      } else {
        if (c == '"') {
          inQuotes = true;
        } else if (c == ',') {
          result.add(current.toString());
          current = StringBuffer();
        } else {
          current.write(c);
        }
      }
    }
    result.add(current.toString());
    return result;
  }

  static Future<Result<List<Question>>> importFromText(
    String text, {
    Set<String> existingIds = const {},
    Set<String> existingTexts = const {},
    ConflictStrategy strategy = ConflictStrategy.skipExisting,
  }) async {
    try {
      final lines = text.trim().split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.isEmpty) return Result.success([]);
      final questions = <Question>[];
      final seenTexts = <String>{};
      var skippedDuplicate = 0;
      for (final line in lines) {
        final q = _parseTextLine(line);
        final question = q ?? Question(
          id: IdGenerator.generate('question'),
          text: line,
          type: QuestionType.typedAnswer,
          subjectId: '',
          topicId: '',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        // Skip re-imports of questions already in the bank (ID match).
        if (existingIds.contains(question.id) &&
            strategy == ConflictStrategy.skipExisting) {
          skippedDuplicate++;
          continue;
        }
        // Skip text duplicates: already in the bank (text match) or repeated
        // within this batch. Normalized comparison collapses casing/whitespace
        // variants so "What is 2+2?" and "  what is 2+2?  " are the same question.
        // Text-level dedup is the primary mechanism for text import, since each
        // line is assigned a fresh random id (see IdGenerator) and can never
        // match an existing id.
        final normalizedText = question.text.normalized;
        if (seenTexts.contains(normalizedText) ||
            existingTexts.contains(normalizedText)) {
          skippedDuplicate++;
          continue;
        }
        seenTexts.add(normalizedText);
        questions.add(question);
      }
      if (skippedDuplicate > 0) {
        _logger.i('Skipped $skippedDuplicate duplicate question(s) on text import');
      }
      _logger.i('Imported ${questions.length} questions from text ($skippedDuplicate duplicates skipped)');
      return Result.success(questions);
    } catch (e) {
      _logger.w('Failed to import from text', e);
      return Result.failure(e.toString());
    }
  }

  static Question? _parseTextLine(String line) {
    final parts = line.split('||');
    if (parts.length < 2) return null;

    final text = parts[0].trim();
    if (text.isEmpty) return null;

    final answer = parts.length > 1 ? parts[1].trim() : '';
    final typeStr = parts.length > 2 ? parts[2].normalized : '';
    final subjectId = parts.length > 3 ? parts[3].trim() : '';
    final topicId = parts.length > 4 ? parts[4].trim() : '';

    QuestionType type;
    switch (typeStr) {
      case 'singlechoice':
      case 'single_choice':
      case 'sc':
      case 'multichoice':
      case 'multi_choice':
      case 'mc':
        // The text format has no options segment, and a choice question with
        // zero options is permanently unanswerable (#2453). Keep the answer as
        // a typed answer instead of creating an empty choice card.
        _logger.i(
          'Text import: choice token "$typeStr" has no options; '
          'importing as typedAnswer',
        );
        type = QuestionType.typedAnswer;
        break;
      case 'typed':
      case 'typedanswer':
      case 'typed_answer':
      case 'ta':
        type = QuestionType.typedAnswer;
        break;
      default:
        type = answer.isNotEmpty ? QuestionType.typedAnswer : QuestionType.typedAnswer;
    }

    Markscheme? markscheme;
    if (answer.isNotEmpty) {
      markscheme = Markscheme(correctAnswer: answer);
    }

    return Question(
      id: IdGenerator.generate('question'),
      text: text,
      type: type,
      subjectId: subjectId,
      topicId: topicId,
      markscheme: markscheme,
      explanation: null,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// Decodes an exported JSON backup into a question list.
  ///
  /// The export writes a JSON array, but a single question object is also a
  /// valid backup payload (and what a student pastes when they copy one
  /// entry), so a non-list value is treated as a one-question list.
  static List<dynamic> _decodeQuestionList(String jsonStr) {
    final dynamic decoded = jsonDecode(jsonStr);
    if (decoded is List<dynamic>) return decoded;
    return <dynamic>[decoded];
  }

  static Future<Result<List<Question>>> importFromJsonString(
    String jsonStr, {
    Set<String> existingIds = const {},
    ConflictStrategy strategy = ConflictStrategy.skipExisting,
  }) async {
    try {
      final jsonList = _decodeQuestionList(jsonStr);
      final questions = <Question>[];
      var skipped = 0;
      // Same within-file duplicate guard as the file imports (#2457).
      final seenIds = <String>{};
      for (final json in jsonList) {
        final q = Question.fromJson(json as Map<String, dynamic>);
        if (existingIds.contains(q.id)) {
          if (strategy == ConflictStrategy.skipExisting) {
            skipped++;
            continue;
          }
        }
        if (!seenIds.add(q.id)) {
          skipped++;
          continue;
        }
        questions.add(q);
      }
      _logger.i('Imported ${questions.length} questions from JSON string ($skipped skipped)');
      return Result.success(questions);
    } catch (e) {
      _logger.w('Failed to import from JSON string', e);
      return Result.failure(e.toString());
    }
  }
}
