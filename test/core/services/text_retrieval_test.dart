import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/text_retrieval.dart';

void main() {
  group('TextRetrieval', () {
    test('matches case-insensitively after normalization', () {
      final query = TextRetrieval.normalizeQuery('  ALDOL Condensation ');
      expect(query, 'aldol condensation');
      expect(
        TextRetrieval.matches('The Aldol condensation mechanism', query),
        isTrue,
      );
      expect(TextRetrieval.matches('SN2 substitution', query), isFalse);
    });

    test('an empty query never matches', () {
      expect(TextRetrieval.matches('anything', ''), isFalse);
      expect(TextRetrieval.matches('anything', '   '), isFalse);
    });

    test('matchesAny checks every field of one record', () {
      final query = TextRetrieval.normalizeQuery('carbonyl');
      expect(
        TextRetrieval.matchesAny(['Aldol condensation', 'Carbonyl chemistry'], query),
        isTrue,
      );
      expect(
        TextRetrieval.matchesAny(['Aldol condensation', 'SN2'], query),
        isFalse,
      );
    });
  });
}
