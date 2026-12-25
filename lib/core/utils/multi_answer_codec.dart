import 'dart:convert';

import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// The one canonical encoding for multi-answer values (multi-choice
/// selections and the multi-choice markscheme key).
///
/// Multi-answers travel as a single string in markschemes and practice
/// answer records. Joining answers with a plain separator is ambiguous as
/// soon as an answer itself contains that separator ("A, B" is either two
/// answers or one), which silently flips grading. This codec is the single
/// place that defines the wire format:
///
/// * answers with no separator in them are joined with ',' (the historical
///   stored markscheme format), so ordinary keys stay human readable;
/// * as soon as an answer contains ',' or '||' (or starts with '['), the
///   list is JSON-encoded as a string array, which is unambiguous for any
///   answer text.
///
/// [decode] also accepts the legacy formats (','-joined markschemes and
/// '||'-joined practice widget answers) so persisted drafts, attempts and
/// markschemes keep grading correctly.
class MultiAnswerCodec {
  MultiAnswerCodec._();

  static final Logger _logger = const Logger('MultiAnswerCodec');

  /// Separator used by the plain (human-readable) canonical form.
  static const String separator = ',';

  static final RegExp _legacySeparator = RegExp(r'\|\||,');

  /// Encodes [answers] in canonical form. Empty answers are dropped.
  static String encode(Iterable<String> answers) {
    final cleaned = answers
        .map((answer) => answer.trim())
        .where((answer) => answer.isNotEmpty)
        .toList();
    if (cleaned.isEmpty) return '';
    final needsStructured = cleaned.any(
      (answer) =>
          answer.contains(separator) ||
          answer.contains('||') ||
          answer.startsWith('['),
    );
    if (needsStructured) return jsonEncode(cleaned);
    return cleaned.join(separator);
  }

  /// Decodes a canonical or legacy multi-answer string.
  static List<String> decode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const <String>[];
    if (trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List && decoded.every((element) => element is String)) {
          return decoded
              .cast<String>()
              .map((answer) => answer.trim())
              .where((answer) => answer.isNotEmpty)
              .toList();
        }
      } on FormatException catch (e) {
        _logger.w(
          'Multi-answer is not a JSON string array, treating it as legacy separator text',
          e,
        );
      }
    }
    return trimmed
        .split(_legacySeparator)
        .map((answer) => answer.trim())
        .where((answer) => answer.isNotEmpty)
        .toList();
  }

  /// Human-readable form for display. Only use for multi-choice values:
  /// free-text answers may legitimately contain commas.
  static String display(String raw) => decode(raw).join(', ');

  /// The normalized identity of [raw] as an order-insensitive set.
  ///
  /// Labels are compared through `String.normalized` (trim + lowercase) so a
  /// stored key still matches its option after case/outer-whitespace drift
  /// between the saved answer and the current option text.
  static Set<String> answerSet(String? raw) =>
      decode(raw ?? '').map((answer) => answer.normalized).toSet();

  /// Whether [a] and [b] select exactly the same labels, ignoring order,
  /// case and outer whitespace. Two empty keys are equal; callers that
  /// require a non-empty answer (grading) check that separately.
  static bool equals(String? a, String? b) {
    final left = answerSet(a);
    final right = answerSet(b);
    return left.length == right.length && left.containsAll(right);
  }

  /// Restores a stored key against the current [options], returning the exact
  /// option texts that were selected.
  ///
  /// Matching is normalized, so a stored label still binds after the option
  /// text's case/outer whitespace changed. Labels that match no current
  /// option are dropped: widget selection state must bind to options that
  /// render.
  static Set<String> resolveSelection(String? raw, Iterable<String> options) {
    final stored = answerSet(raw);
    return options.where((option) => stored.contains(option.normalized)).toSet();
  }
}
