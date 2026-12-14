import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// One validated row from a question-bank CSV file.
class CsvBankQuestion {
  final String text;
  final QuestionType type;
  final List<String> options;
  final String correctAnswer;
  final List<String> acceptableAnswers;
  final String explanation;
  final String topic;
  final int difficulty;

  const CsvBankQuestion({
    required this.text,
    required this.type,
    this.options = const [],
    this.correctAnswer = '',
    this.acceptableAnswers = const [],
    this.explanation = '',
    this.topic = '',
    this.difficulty = 1,
  });
}

/// Parses structured question-bank CSV files into validated drafts.
///
/// Expected header (case-insensitive, aliases accepted):
/// `text,type,options,correctAnswer,acceptableAnswers,explanation,topic,difficulty`
/// - `text` aliases: `question`, `question_text`, `stem`
/// - `type` aliases: `question_type`, `kind`
/// - `options` aliases: `choices` — `|` separated
/// - `correctAnswer` aliases: `correct_answer`, `answer`, `correct`
///   (multiChoice may list several `|` separated values; the first becomes
///   `correctAnswer` and the rest become `acceptableAnswers`)
/// - `acceptableAnswers` aliases: `acceptable_answers`, `alt_answers` —
///   `|` separated
/// - `explanation` aliases: `feedback`, `rationale`
/// - `topic` aliases: `topic_title`, `topic_name`
/// - `difficulty` aliases: `level` (1-3, defaults to 1)
///
/// All public entry points return [Result] — never throw.
class QuestionBankCsvParser {
  static final Logger _logger = const Logger('QuestionBankCsvParser');

  static const _textKeys = {'text', 'question', 'question_text', 'stem'};
  static const _typeKeys = {'type', 'question_type', 'kind'};
  static const _optionsKeys = {'options', 'choices', 'distractors'};
  static const _correctKeys = {'correctanswer', 'correct_answer', 'answer', 'correct'};
  static const _acceptableKeys = {'acceptableanswers', 'acceptable_answers', 'alt_answers', 'alternatives'};
  static const _explanationKeys = {'explanation', 'feedback', 'rationale'};
  static const _topicKeys = {'topic', 'topic_title', 'topic_name'};
  static const _difficultyKeys = {'difficulty', 'level'};

  /// Heuristic: first non-empty line looks like a bank header.
  static bool looksLikeCsvBank(String content) {
    try {
      final lines = content.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) return false;
      final header = _splitCsvLine(lines.first).map((c) => c.normalized.replaceAll(' ', '')).toSet();
      final hasText = header.any(_textKeys.contains);
      final hasAnswer = header.any(_correctKeys.contains);
      return hasText && (hasAnswer || header.any(_typeKeys.contains));
    } catch (e) {
      _logger.w('CSV bank sniff failed', e);
      return false;
    }
  }

  /// Parses [csvText] into validated [CsvBankQuestion]s.
  static Result<List<CsvBankQuestion>> parse(String csvText) {
    try {
      if (csvText.trim().isEmpty) {
        return Result.failure('CSV bank is empty');
      }
      final rows = _parseCsvRows(csvText);
      if (rows.isEmpty) {
        return Result.failure('CSV bank has no rows');
      }
      final header = rows.first.map((c) => c.normalized.replaceAll(' ', '')).toList();
      final textIdx = _indexOf(header, _textKeys);
      if (textIdx == -1) {
        _logger.w('CSV bank missing required text column: ${rows.first}');
        return Result.failure('CSV bank missing required "text" column');
      }
      final typeIdx = _indexOf(header, _typeKeys);
      final optionsIdx = _indexOf(header, _optionsKeys);
      final correctIdx = _indexOf(header, _correctKeys);
      final acceptableIdx = _indexOf(header, _acceptableKeys);
      final explanationIdx = _indexOf(header, _explanationKeys);
      final topicIdx = _indexOf(header, _topicKeys);
      final difficultyIdx = _indexOf(header, _difficultyKeys);

      final questions = <CsvBankQuestion>[];
      for (var r = 1; r < rows.length; r++) {
        final row = rows[r];
        if (row.every((c) => c.trim().isEmpty)) continue;
        final rowNumber = r + 1;
        final text = _cell(row, textIdx).trim();
        if (text.isEmpty) {
          _logger.w('CSV bank row $rowNumber has empty text');
          return Result.failure('CSV bank row $rowNumber has empty text');
        }
        final rawType = typeIdx == -1 ? '' : _cell(row, typeIdx).trim();
        final typeResult = _parseType(rawType);
        if (typeResult.isFailure) {
          _logger.w('CSV bank row $rowNumber: ${typeResult.error}');
          return Result.failure('CSV bank row $rowNumber: ${typeResult.error}');
        }
        final type = typeResult.data as QuestionType;
        final options = optionsIdx == -1 ? <String>[] : _splitList(_cell(row, optionsIdx));
        final correctRaw = correctIdx == -1 ? '' : _cell(row, correctIdx).trim();
        final acceptableExtra =
            acceptableIdx == -1 ? <String>[] : _splitList(_cell(row, acceptableIdx));
        final explanation = explanationIdx == -1 ? '' : _cell(row, explanationIdx).trim();
        final topic = topicIdx == -1 ? '' : _cell(row, topicIdx).trim();
        final difficultyRaw = difficultyIdx == -1 ? '' : _cell(row, difficultyIdx).trim();
        final difficulty = _parseDifficulty(difficultyRaw);

        final validation = _validateRow(
          rowNumber: rowNumber,
          type: type,
          options: options,
          correctRaw: correctRaw,
          explanation: explanation,
        );
        if (validation.isFailure) return validation.map((_) => <CsvBankQuestion>[]);

        final correctParts = _splitList(correctRaw);
        final String correctAnswer;
        final List<String> acceptableAnswers;
        if (type == QuestionType.multiChoice && correctParts.length > 1) {
          correctAnswer = correctParts.first;
          acceptableAnswers = [...correctParts.skip(1), ...acceptableExtra];
        } else {
          correctAnswer = correctRaw;
          acceptableAnswers = acceptableExtra;
        }

        questions.add(CsvBankQuestion(
          text: text,
          type: type,
          options: options,
          correctAnswer: correctAnswer,
          acceptableAnswers: acceptableAnswers,
          explanation: explanation,
          topic: topic,
          difficulty: difficulty,
        ));
      }

      if (questions.isEmpty) {
        _logger.w('CSV bank has header but no data rows');
        return Result.failure('CSV bank has no data rows');
      }
      return Result.success(questions);
    } catch (e) {
      _logger.w('CSV bank parse failed', e);
      return Result.failure('CSV bank parse failed: $e');
    }
  }

  static Result<void> _validateRow({
    required int rowNumber,
    required QuestionType type,
    required List<String> options,
    required String correctRaw,
    required String explanation,
  }) {
    switch (type) {
      case QuestionType.singleChoice:
      case QuestionType.multiChoice:
        if (options.length < 2) {
          _logger.w('CSV bank row $rowNumber has fewer than 2 options');
          return Result.failure('CSV bank row $rowNumber needs at least 2 options');
        }
        if (correctRaw.isEmpty) {
          _logger.w('CSV bank row $rowNumber missing correct answer');
          return Result.failure('CSV bank row $rowNumber missing correct answer');
        }
        for (final part in _splitList(correctRaw)) {
          if (!options.contains(part)) {
            _logger.w('CSV bank row $rowNumber correct answer not in options');
            return Result.failure('CSV bank row $rowNumber correct answer not in options');
          }
        }
        break;
      case QuestionType.typedAnswer:
      case QuestionType.mathExpression:
      case QuestionType.essay:
        if (correctRaw.isEmpty) {
          _logger.w('CSV bank row $rowNumber missing correct answer');
          return Result.failure('CSV bank row $rowNumber missing correct answer');
        }
        break;
      case QuestionType.canvas:
      case QuestionType.graphDrawing:
      case QuestionType.stepByStep:
      case QuestionType.fileUpload:
      case QuestionType.audioRecording:
        break;
    }
    if (explanation.isEmpty) {
      _logger.w('CSV bank row $rowNumber missing explanation');
      return Result.failure('CSV bank row $rowNumber missing explanation');
    }
    return Result.success(null);
  }

  static Result<QuestionType> _parseType(String raw) {
    final v = raw.normalized.replaceAll(' ', '');
    if (v.isEmpty) return Result.success(QuestionType.singleChoice);
    for (final t in QuestionType.values) {
      if (t.name.normalized == v) return Result.success(t);
    }
    const aliases = {
      'true_false': QuestionType.singleChoice,
      'truefalse': QuestionType.singleChoice,
      'tf': QuestionType.singleChoice,
      'multiplechoice': QuestionType.multiChoice,
      'multichoice': QuestionType.multiChoice,
      'multiple_choice': QuestionType.multiChoice,
      'shortanswer': QuestionType.typedAnswer,
      'short_answer': QuestionType.typedAnswer,
      'typedanswer': QuestionType.typedAnswer,
      'mathexpression': QuestionType.mathExpression,
      'math_expression': QuestionType.mathExpression,
    };
    final mapped = aliases[v];
    if (mapped != null) return Result.success(mapped);
    return Result.failure('unknown question type "$raw"');
  }

  static int _parseDifficulty(String raw) {
    final v = int.tryParse(raw.trim());
    if (v == null || v < 1 || v > 3) return 1;
    return v;
  }

  static List<String> _splitList(String raw) {
    return raw.split('|').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }

  static int _indexOf(List<String> header, Set<String> keys) {
    for (var i = 0; i < header.length; i++) {
      if (keys.contains(header[i])) return i;
    }
    return -1;
  }

  static String _cell(List<String> row, int idx) {
    if (idx < 0 || idx >= row.length) return '';
    return row[idx];
  }

  /// Minimal RFC-4180 row splitter: handles quoted fields, embedded commas,
  /// escaped `""`, and `\r\n` line endings.
  static List<List<String>> _parseCsvRows(String input) {
    final rows = <List<String>>[];
    var current = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var i = 0;
    while (i < input.length) {
      final ch = input[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            field.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        field.write(ch);
        i++;
        continue;
      }
      if (ch == '"') {
        inQuotes = true;
        i++;
        continue;
      }
      if (ch == ',') {
        current.add(field.toString());
        field.clear();
        i++;
        continue;
      }
      if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
        current.add(field.toString());
        field.clear();
        rows.add(current);
        current = <String>[];
        i += 2;
        continue;
      }
      if (ch == '\n') {
        current.add(field.toString());
        field.clear();
        rows.add(current);
        current = <String>[];
        i++;
        continue;
      }
      field.write(ch);
      i++;
    }
    current.add(field.toString());
    rows.add(current);
    return rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
  }

  static List<String> _splitCsvLine(String line) {
    return _parseCsvRows(line).isEmpty ? const [] : _parseCsvRows(line).first;
  }
}
