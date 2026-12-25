import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Field names used in decoder errors.
///
/// Every failure names the invariant that was violated (`text: empty stem`,
/// `options: required for singleChoice`, …) instead of collapsing the whole
/// response into an anonymous "no usable variants".
enum QuestionVariantField { container, text, options, correctAnswer, steps }

/// A variant payload that passed every invariant of
/// [QuestionVariantDecoder] and is safe to persist.
class QuestionVariantDraft {
  final String text;
  final List<String> options;

  /// Canonicalised answer: for choice types it is the option text itself,
  /// joined with ',' for multi-choice.
  final String correctAnswer;

  /// Alternate answers the grader accepts, decoded from untrusted JSON.
  final List<String> acceptableAnswers;

  /// MarkScheme steps for step-by-step questions, malformed entries skipped.
  final List<MarkSchemeStep> steps;

  final String explanation;

  const QuestionVariantDraft({
    required this.text,
    required this.options,
    required this.correctAnswer,
    this.acceptableAnswers = const [],
    this.steps = const [],
    required this.explanation,
  });
}

/// The single decoder for untrusted LLM variant JSON.
///
/// All invariants live here instead of in per-field branches scattered through
/// the generating service: the container is validated once, then each field is
/// decoded through [Result] so a caller can log exactly which field was
/// malformed. Non-string scalars are stringified; maps, lists and null are
/// treated as absent.
class QuestionVariantDecoder {
  static final Logger _logger = const Logger('QuestionVariantDecoder');

  const QuestionVariantDecoder();

  static String _error(QuestionVariantField field, String message) =>
      '${field.name}: $message';

  /// Decodes the raw LLM response into the list of JSON objects it contains.
  ///
  /// Fails when the response holds no JSON array or no object entries at all;
  /// a mixed array keeps its object entries and drops the rest with a warning.
  Result<List<Map<String, dynamic>>> decodeContainer(String response) {
    try {
      // One shared decoder for untrusted LLM JSON: it tries the whole text,
      // fences and balanced spans in priority order and only accepts a list
      // candidate, so a metadata object before the array (or a trailing prose
      // bracket `option [B] is ...`) can never mask the real variant payload.
      final decoded = LlmJson.decodeList(
        response,
        context: 'QuestionVariantDecoder',
      );
      if (decoded.isFailure) {
        return Result.failure(
          _error(
            QuestionVariantField.container,
            'invalid JSON (${decoded.error})',
          ),
        );
      }
      // decodeList guarantees a non-null list on success.
      final value = decoded.data!;
      final entries = <Map<String, dynamic>>[];
      for (var i = 0; i < value.length; i++) {
        final entry = value[i];
        if (entry is Map) {
          entries.add(Map<String, dynamic>.from(entry));
        } else {
          _logger.w(
            'Skipping non-object variant entry at index $i (${entry.runtimeType})',
          );
        }
      }
      if (entries.isEmpty) {
        return Result.failure(
          _error(
            QuestionVariantField.container,
            'no object entries in LLM variant array',
          ),
        );
      }
      return Result.success(entries);
    } catch (e) {
      _logger.w('Failed to parse variant JSON from LLM response', e);
      return Result.failure(
        _error(QuestionVariantField.container, 'invalid JSON ($e)'),
      );
    }
  }

  /// Decodes and validates one variant object against [type]'s invariants:
  ///
  /// - the stem must be non-empty;
  /// - options must be a list of scalar values and, for choice types, be
  ///   present and non-empty;
  /// - the answer must be non-empty and, for choice types, match exactly one
  ///   option per answer piece (',' or '||' separated for multi-choice).
  Result<QuestionVariantDraft> decodeVariant(
    Map<String, dynamic> raw, {
    required QuestionType type,
  }) {
    final text = _stringField(raw, 'text').trim();
    if (text.isEmpty) {
      return Result.failure(_error(QuestionVariantField.text, 'empty stem'));
    }

    final optionsResult = _decodeOptions(raw['options']);
    if (optionsResult.isFailure) return Result.failure(optionsResult.error);
    final options = optionsResult.data!;

    final requiresOptions = _requiresOptions(type);
    if (requiresOptions && options.isEmpty) {
      return Result.failure(
        _error(QuestionVariantField.options, 'required for ${type.name}'),
      );
    }

    final answer = _stringField(raw, 'correctAnswer').trim();
    if (answer.isEmpty) {
      return Result.failure(
        _error(QuestionVariantField.correctAnswer, 'empty answer'),
      );
    }

    var effectiveAnswer = answer;
    if (requiresOptions) {
      final pieces = type == QuestionType.multiChoice
          ? MultiAnswerCodec.decode(answer)
          : [answer];
      final canonical = <String>[];
      var matchesExactlyOneEach = pieces.isNotEmpty;
      for (final piece in pieces) {
        final matches = options
            .where((option) => option.normalized == piece.normalized)
            .toList();
        if (matches.length != 1) {
          matchesExactlyOneEach = false;
          break;
        }
        canonical.add(matches.single);
      }
      if (!matchesExactlyOneEach) {
        return Result.failure(
          _error(
            QuestionVariantField.correctAnswer,
            'matches no option exactly once for ${type.name}',
          ),
        );
      }
      // Only multi-choice answers are a list: they keep the codec's
      // unambiguous wire format. A single-choice key is exactly one option
      // text, and the grader compares it against the option verbatim
      // (AnswerComparator), so codec-encoding it would break grading for
      // options containing ',', '||' or a leading '[' (#3849).
      effectiveAnswer = type == QuestionType.multiChoice
          ? MultiAnswerCodec.encode(canonical)
          : canonical.single;
    }

    final acceptableAnswers = _stringListField(raw, 'acceptableAnswers');
    final steps = _stepListField(raw, 'steps');
    // A stepByStep question without steps is ungradable: validateStepByStep
    // evaluates `steps.every(...)`, which is vacuously true for an empty list,
    // so such a variant would accept ANY answer as correct and poison mastery
    // with bogus correct attempts (#2093).
    if (type == QuestionType.stepByStep && steps.isEmpty) {
      return Result.failure(
        _error(QuestionVariantField.steps, 'required for ${type.name}'),
      );
    }

    return Result.success(
      QuestionVariantDraft(
        text: text,
        options: options,
        correctAnswer: effectiveAnswer,
        acceptableAnswers: acceptableAnswers,
        steps: steps,
        explanation: _stringField(raw, 'explanation'),
      ),
    );
  }

  Result<List<String>> _decodeOptions(Object? rawOptions) {
    if (rawOptions == null) return Result.success(const []);
    if (rawOptions is! List) {
      return Result.failure(
        _error(
          QuestionVariantField.options,
          'expected array, got ${rawOptions.runtimeType}',
        ),
      );
    }
    final options = <String>[];
    for (var i = 0; i < rawOptions.length; i++) {
      final entry = rawOptions[i];
      if (entry is String) {
        if (entry.trim().isEmpty) {
          return Result.failure(
            _error(QuestionVariantField.options, 'blank option at index $i'),
          );
        }
        options.add(entry);
      } else if (entry is num) {
        options.add(entry.toString());
      } else {
        return Result.failure(
          _error(
            QuestionVariantField.options,
            'unsupported entry at index $i (${entry.runtimeType})',
          ),
        );
      }
    }
    return Result.success(options);
  }

  /// Reads a string field from untrusted LLM JSON without throwing on
  /// mistyped values. Non-string scalars are stringified; maps, lists and
  /// null fall back to an empty string.
  String _stringField(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is String) return value;
    if (value == null || value is Map || value is List) return '';
    return value.toString();
  }

  /// Reads a list of non-empty strings from untrusted LLM JSON, discarding
  /// non-string entries instead of throwing.
  List<String> _stringListField(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is! List) return const [];
    return value
        .whereType<String>()
        .map((entry) => entry.trim())
        .where((entry) => entry.isNotEmpty)
        .toList();
  }

  /// Reads a list of markscheme steps from untrusted LLM JSON, skipping
  /// malformed entries instead of throwing mid-parse.
  List<MarkSchemeStep> _stepListField(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    if (value is! List) return const [];
    final steps = <MarkSchemeStep>[];
    for (final entry in value) {
      if (entry is! Map) continue;
      try {
        final step = MarkSchemeStep.fromJson(Map<String, dynamic>.from(entry));
        if (step.requiredAnswer.trim().isNotEmpty) {
          steps.add(step);
        }
      } catch (e) {
        _logger.w('Skipping malformed markscheme step: $entry', e);
      }
    }
    return steps;
  }

  /// Choice questions cannot be graded without options.
  bool _requiresOptions(QuestionType type) =>
      type == QuestionType.singleChoice || type == QuestionType.multiChoice;
}
