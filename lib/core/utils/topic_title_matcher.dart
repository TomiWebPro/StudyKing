import 'package:studyking/core/utils/string_extensions.dart';

/// Resolves a classifier's free-text topic answer to the canonical candidate
/// title it denotes.
///
/// Classifiers answer in different text domains (Jev returns an exact
/// candidate title, the LLM returns free text such as `Topic: Biology.`), so
/// every answer must be resolved to one candidate *before* it is counted in a
/// vote tally - otherwise `Biology` and `biology.` become two rival votes for
/// the same topic.
///
/// An exact [StringExtension.normalized] match always wins; otherwise the
/// longest candidate contained in (or containing) the answer wins, and ties
/// break on the normalized title so the result never depends on list order.
String? canonicalTopicTitle(String answer, Iterable<String> candidates) {
  final normalizedNeedle = answer.normalized;
  if (normalizedNeedle.isEmpty) return null;

  String? bestContainment;
  var bestContainmentLength = -1;
  for (final candidate in candidates) {
    final normalizedCandidate = candidate.normalized;
    if (normalizedCandidate.isEmpty) continue;
    if (normalizedCandidate == normalizedNeedle) return candidate;
    if (normalizedCandidate.contains(normalizedNeedle) ||
        normalizedNeedle.contains(normalizedCandidate)) {
      final length = normalizedCandidate.length;
      if (length > bestContainmentLength ||
          (length == bestContainmentLength &&
              bestContainment != null &&
              normalizedCandidate.compareTo(bestContainment.normalized) < 0)) {
        bestContainment = candidate;
        bestContainmentLength = length;
      }
    }
  }
  return bestContainment;
}
