import 'string_extensions.dart';

/// Canonical encoding of a multi-choice answer key.
///
/// A multi-choice answer is a *set* of choice labels persisted as a single
/// string. The canonical form joins labels with [multiAnswerSeparator]
/// (`,`), which is what generation, grading, widgets and the question bank
/// all read and write. Older releases joined labels with `'||'`, so parsing
/// accepts both separators and persisted drafts, attempts and markschemes
/// keep grading correctly.
///
/// Labels are compared through [String.normalized] (trim + lowercase):
/// a stored key must still match its option after case/outer-whitespace
/// drift between the saved answer and the current option text.
const String multiAnswerSeparator = ',';

final RegExp _multiAnswerSeparators = RegExp(r'\|\||,');

/// Splits a stored multi-answer key into normalized, non-empty labels.
///
/// Both the canonical `','` separator and the legacy `'||'` separator are
/// accepted, so answers persisted by older widget versions still parse.
List<String> parseMultiAnswerKey(String? raw) => (raw ?? '')
    .split(_multiAnswerSeparators)
    .map((label) => label.normalized)
    .where((label) => label.isNotEmpty)
    .toList();

/// Encodes [labels] in the canonical comma-joined form.
///
/// Labels are trimmed and empties dropped, but their text is preserved
/// (not lowercased): a key emitted by a widget must still point at the
/// option text the student selected.
String serializeMultiAnswerKey(Iterable<String> labels) => labels
    .map((label) => label.trim())
    .where((label) => label.isNotEmpty)
    .join(multiAnswerSeparator);

/// The normalized identity of [raw] as an order-insensitive set.
Set<String> multiAnswerKeySet(String? raw) => parseMultiAnswerKey(raw).toSet();

/// Whether [a] and [b] select exactly the same labels, ignoring order,
/// case and outer whitespace. Two empty keys are equal; callers that
/// require a non-empty answer (grading) check that separately.
bool multiAnswerKeysEqual(String? a, String? b) {
  final left = multiAnswerKeySet(a);
  final right = multiAnswerKeySet(b);
  return left.length == right.length && left.containsAll(right);
}

/// Restores a stored key against the current [options], returning the exact
/// option texts that were selected.
///
/// Matching is normalized, so a stored label still binds after the option
/// text's case/outer whitespace changed. Labels that match no current option
/// are dropped: widget selection state must bind to options that render.
List<String> resolveMultiAnswerSelection(
  String? raw,
  Iterable<String> options,
) {
  final stored = multiAnswerKeySet(raw);
  return options.where((option) => stored.contains(option.normalized)).toList();
}
