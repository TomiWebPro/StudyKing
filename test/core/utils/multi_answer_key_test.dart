import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/multi_answer_key.dart';

void main() {
  group('parseMultiAnswerKey', () {
    test('splits the canonical comma separator and normalizes labels', () {
      expect(parseMultiAnswerKey('Alpha, Beta'), ['alpha', 'beta']);
    });

    test('accepts the legacy || separator', () {
      expect(parseMultiAnswerKey('Alpha||Beta'), ['alpha', 'beta']);
    });

    test('accepts mixed separators and drops empty labels', () {
      expect(parseMultiAnswerKey(' Alpha ||, Beta ,, '), ['alpha', 'beta']);
    });

    test('returns no labels for null, empty or separator-only keys', () {
      expect(parseMultiAnswerKey(null), isEmpty);
      expect(parseMultiAnswerKey(''), isEmpty);
      expect(parseMultiAnswerKey(' , || '), isEmpty);
    });
  });

  group('serializeMultiAnswerKey', () {
    test(
      'joins with the canonical separator, trimming and dropping empties',
      () {
        expect(serializeMultiAnswerKey([' Alpha ', '', 'Beta']), 'Alpha,Beta');
      },
    );

    test('preserves label text so a widget key still points at its option', () {
      expect(serializeMultiAnswerKey(['Paris', 'Lyon']), 'Paris,Lyon');
    });

    test('round-trips through the parser', () {
      final encoded = serializeMultiAnswerKey(['Alpha', 'Beta']);
      expect(parseMultiAnswerKey(encoded), ['alpha', 'beta']);
    });
  });

  group('multiAnswerKeysEqual', () {
    test('ignores order, case and outer whitespace', () {
      expect(multiAnswerKeysEqual('Alpha,Beta', ' beta , alpha '), isTrue);
    });

    test('treats legacy || and canonical , keys as the same selection', () {
      expect(multiAnswerKeysEqual('Alpha||Beta', 'Beta,Alpha'), isTrue);
    });

    test('is false for different selections or lengths', () {
      expect(multiAnswerKeysEqual('Alpha', 'Alpha,Beta'), isFalse);
      expect(multiAnswerKeysEqual('Alpha', 'Beta'), isFalse);
    });

    test(
      'treats two empty keys as equal (grading guards emptiness itself)',
      () {
        expect(multiAnswerKeysEqual(null, ''), isTrue);
        expect(multiAnswerKeysEqual('', 'Alpha'), isFalse);
      },
    );
  });

  group('resolveMultiAnswerSelection', () {
    const options = ['Alpha', 'Beta', 'Gamma'];

    test('returns the exact option text for stored labels', () {
      expect(
        resolveMultiAnswerSelection('alpha||Gamma', options).toList(),
        ['Alpha', 'Gamma'],
      );
    });

    test('heals case and whitespace drift against the option list', () {
      expect(resolveMultiAnswerSelection(' BETA ', options).toList(), ['Beta']);
    });

    test('drops labels that match no current option', () {
      expect(resolveMultiAnswerSelection('Alpha,Removed', options).toList(), ['Alpha']);
    });

    test('returns nothing for null or empty keys', () {
      expect(resolveMultiAnswerSelection(null, options), isEmpty);
      expect(resolveMultiAnswerSelection('', options), isEmpty);
    });
  });
}
