/// Validates a model's structured choice answer against the [criteria]
/// (candidate key -> description) the model was asked to choose from.
///
/// This is the one answer contract shared by every classifier that asks a
/// model to pick a candidate key instead of writing prose (Jev in
/// `JevDocumentService`, the chunked topic classifier in
/// `ChunkedContentProcessor`): the answer must be
/// `{type: choice, choice: <key>, confidence: <0..1>, probabilities: {...}}`
/// with a known key (never `unsure`), a confidence of at least [threshold],
/// and a complete probability distribution consistent with that choice.
/// Anything else - free text, an unknown key, a half-filled distribution -
/// returns null so the caller casts no vote instead of scraping an answer
/// out of prose (#3304).
({String key, double confidence})? parseClassifierChoice(
  Object? answer,
  Map<String, String> criteria, {
  double threshold = 0,
}) {
  if (answer case {
    'type': 'choice',
    'choice': String choice,
    'confidence': num confidence,
    'probabilities': Map probabilities,
  }) {
    if (choice == 'unsure' ||
        !criteria.containsKey(choice) ||
        confidence < threshold ||
        confidence > 1 ||
        !_validDistribution(probabilities, criteria, choice, threshold)) {
      return null;
    }
    return (key: choice, confidence: confidence.toDouble());
  }
  return null;
}

bool _validDistribution(
  Map probabilities,
  Map<String, String> criteria,
  String choice,
  double threshold,
) {
  final best = probabilities[choice];
  if (best is! num || best < threshold || probabilities.length != criteria.length) {
    return false;
  }
  var total = 0.0;
  for (final key in criteria.keys) {
    final p = probabilities[key];
    if (p is! num || p < 0 || p > 1 || p > best) return false;
    total += p;
  }
  return (total - 1).abs() < 0.01;
}
