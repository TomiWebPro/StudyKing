import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// One validated question parsed from a Moodle GIFT bank.
class GiftBankQuestion {
  final String text;
  final QuestionType type;
  final List<String> options;
  final String correctAnswer;
  final List<String> acceptableAnswers;
  final String explanation;
  final String title;

  const GiftBankQuestion({
    required this.text,
    required this.type,
    this.options = const [],
    this.correctAnswer = '',
    this.acceptableAnswers = const [],
    this.explanation = '',
    this.title = '',
  });
}

/// Parses a Moodle GIFT subset into validated drafts.
///
/// Supported forms (each block separated by a blank line):
/// - `::Title:: Stem { =correct ~wrong ~wrong # feedback }` → single/multiChoice
/// - `::Title:: Stem {T}` / `{F}` / `{TRUE}` / `{FALSE}` → singleChoice True/False
/// - `::Title:: Stem {=answer}` → typedAnswer (short answer)
/// - `::Title:: Stem {}` → essay (requires `# feedback` as the model answer)
///
/// Inside `{...}`: `=value` marks a correct answer, `~value` a distractor,
/// `# text` trailing feedback becomes [GiftBankQuestion.explanation].
/// Partial weights (`~%50%partial`) are accepted: positive weights join
/// `acceptableAnswers`, zero/negative weights are distractors.
///
/// All public entry points return [Result] — never throw.
class QuestionBankGiftParser {
  static final Logger _logger = const Logger('QuestionBankGiftParser');

  /// Heuristic: content contains at least one `::title::` or `{...}` bank block.
  static bool looksLikeGiftBank(String content) {
    try {
      final trimmed = content.trim();
      if (trimmed.isEmpty) return false;
      if (RegExp(r'::[^:]+::').hasMatch(trimmed)) return true;
      return RegExp(r'\{[^}]*[=~#][^}]*\}').hasMatch(trimmed);
    } catch (e) {
      _logger.w('GIFT bank sniff failed', e);
      return false;
    }
  }

  /// Parses [giftText] into validated [GiftBankQuestion]s.
  static Result<List<GiftBankQuestion>> parse(String giftText) {
    try {
      if (giftText.trim().isEmpty) {
        return Result.failure('GIFT bank is empty');
      }
      final blocks = giftText
          .split(RegExp(r'\r?\n\s*\r?\n'))
          .map((b) => b.trim())
          .where((b) => b.isNotEmpty && !b.startsWith('//'))
          .toList();
      if (blocks.isEmpty) {
        return Result.failure('GIFT bank has no questions');
      }
      final questions = <GiftBankQuestion>[];
      var index = 0;
      for (final block in blocks) {
        index++;
        final parsed = _parseBlock(block);
        if (parsed.isFailure) {
          _logger.w('GIFT bank block $index: ${parsed.error}');
          return Result.failure('GIFT bank block $index: ${parsed.error}');
        }
        questions.add(parsed.data as GiftBankQuestion);
      }
      return Result.success(questions);
    } catch (e) {
      _logger.w('GIFT bank parse failed', e);
      return Result.failure('GIFT bank parse failed: $e');
    }
  }

  static Result<GiftBankQuestion> _parseBlock(String block) {
    try {
      var rest = block.trim();
      var title = '';
      final titleMatch = RegExp(r'^::([^:]+)::').firstMatch(rest);
      if (titleMatch != null) {
        title = titleMatch.group(1)!.trim();
        rest = rest.substring(titleMatch.end).trim();
      }
      final open = rest.indexOf('{');
      final close = rest.lastIndexOf('}');
      if (open == -1 || close == -1 || close <= open) {
        return Result.failure('missing {answer} block');
      }
      final stem = rest.substring(0, open).trim();
      if (stem.isEmpty) {
        return Result.failure('missing question stem');
      }
      final body = rest.substring(open + 1, close).trim();

      // True/False: {T} / {F} / {TRUE} / {FALSE} (optional trailing feedback).
      final tf = body.normalized.split('#').first.trim();
      if (tf == 't' || tf == 'true' || tf == 'f' || tf == 'false') {
        final isTrue = tf.startsWith('t');
        final explanation = _trailingFeedback(body);
        if (explanation.isEmpty) {
          return Result.failure('true/false question missing # feedback');
        }
        return Result.success(GiftBankQuestion(
          text: stem,
          type: QuestionType.singleChoice,
          options: const ['True', 'False'],
          correctAnswer: isTrue ? 'True' : 'False',
          explanation: explanation,
          title: title,
        ));
      }

      // Essay: empty body with feedback as the model answer.
      if (body.isEmpty || body.startsWith('#')) {
        final explanation = _trailingFeedback(body);
        if (explanation.isEmpty) {
          return Result.failure('essay question missing # feedback');
        }
        return Result.success(GiftBankQuestion(
          text: stem,
          type: QuestionType.essay,
          correctAnswer: explanation,
          explanation: explanation,
          title: title,
        ));
      }

      final tokens = _splitAnswerTokens(body);
      if (tokens.isEmpty) {
        return Result.failure('empty answer block');
      }
      final correct = <String>[];
      final wrong = <String>[];
      final acceptable = <String>[];
      var explanation = '';
      for (final token in tokens) {
        final t = token.trim();
        if (t.isEmpty) continue;
        if (t.startsWith('#')) {
          explanation = t.substring(1).trim();
          continue;
        }
        if (t.startsWith('=')) {
          final value = _stripWeight(t.substring(1).trim());
          if (value.isEmpty) return Result.failure('empty =answer');
          correct.add(value);
          continue;
        }
        if (t.startsWith('~')) {
          var value = t.substring(1).trim();
          final weight = _weightPrefix(value);
          value = _stripWeight(value);
          if (value.startsWith('#')) continue;
          if (value.isEmpty) return Result.failure('empty ~answer');
          if (weight != null && weight > 0) {
            acceptable.add(value);
          } else {
            wrong.add(value);
          }
          continue;
        }
        return Result.failure('answer "$t" must start with = or ~');
      }

      if (correct.isEmpty && acceptable.isEmpty) {
        return Result.failure('no correct (=) answer');
      }
      if (explanation.isEmpty) {
        return Result.failure('missing # feedback');
      }

      // Short answer: a single =answer with no distractors.
      if (wrong.isEmpty && correct.length == 1) {
        return Result.success(GiftBankQuestion(
          text: stem,
          type: QuestionType.typedAnswer,
          correctAnswer: correct.first,
          acceptableAnswers: acceptable,
          explanation: explanation,
          title: title,
        ));
      }

      final options = [...correct, ...acceptable, ...wrong];
      if (options.length < 2) {
        return Result.failure('choice question needs at least 2 options');
      }
      final type =
          correct.length > 1 ? QuestionType.multiChoice : QuestionType.singleChoice;
      return Result.success(GiftBankQuestion(
        text: stem,
        type: type,
        options: options,
        correctAnswer: correct.first,
        acceptableAnswers: [...correct.skip(1), ...acceptable],
        explanation: explanation,
        title: title,
      ));
    } catch (e) {
      _logger.w('GIFT block parse failed', e);
      return Result.failure('block parse failed: $e');
    }
  }

  static String _trailingFeedback(String body) {
    final hash = body.indexOf('#');
    if (hash == -1) return '';
    return body.substring(hash + 1).trim();
  }

  /// Splits an answer body on unescaped `=`/`~` boundaries while keeping the
  /// leading marker on each token. `#` feedback starts its own token.
  static List<String> _splitAnswerTokens(String body) {
    final tokens = <String>[];
    final current = StringBuffer();
    var i = 0;
    var started = false;
    while (i < body.length) {
      final ch = body[i];
      final isBoundary = (ch == '=' || ch == '~' || ch == '#') && _atTokenStart(body, i);
      if (isBoundary && started) {
        tokens.add(current.toString().trim());
        current.clear();
      }
      if (isBoundary) started = true;
      current.write(ch);
      i++;
    }
    if (current.toString().trim().isNotEmpty) tokens.add(current.toString().trim());
    return tokens;
  }

  static bool _atTokenStart(String body, int index) {
    // A marker starts a token at position 0 or after whitespace.
    if (index == 0) return true;
    final prev = body[index - 1];
    return prev == ' ' || prev == '\t' || prev == '\n' || prev == '\r';
  }

  static double? _weightPrefix(String value) {
    final match = RegExp(r'^%(-?\d+(?:\.\d+)?)%').firstMatch(value.trim());
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  static String _stripWeight(String value) {
    return value.replaceFirst(RegExp(r'^%(-?\d+(?:\.\d+)?)%'), '').trim();
  }
}
