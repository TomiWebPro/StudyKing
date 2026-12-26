import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/element_wise_decode.dart';

void main() {
  group('decodeListElementWise', () {
    test('keeps valid elements and records each malformed one', () {
      final raw = <dynamic>[
        {'text': 'q1'},
        42,
        {'text': 'q2'},
        'not a map',
      ];

      final outcome = decodeListElementWise<Map<String, dynamic>>(
        raw,
        (element) {
          if (element is Map<String, dynamic>) return element;
          throw FormatException('not a map: ${element.runtimeType}');
        },
        context: 'questions',
      );

      // Both valid siblings survive instead of the whole list being lost.
      expect(outcome.items, hasLength(2));
      expect(outcome.items[0]['text'], 'q1');
      expect(outcome.items[1]['text'], 'q2');
      // Each dropped element is surfaced with its index and error.
      expect(outcome.hasErrors, isTrue);
      expect(outcome.droppedCount, 2);
      expect(outcome.errors[0].index, 1);
      expect(outcome.errors[0].value, 42);
      expect(outcome.errors[0].error, isA<FormatException>());
      expect(outcome.errors[1].index, 3);
    });

    test('returns every element when all decode', () {
      final outcome = decodeListElementWise<int>(
        <dynamic>[1, 2, 3],
        (element) => element as int,
      );

      expect(outcome.items, [1, 2, 3]);
      expect(outcome.hasErrors, isFalse);
      expect(outcome.errors, isEmpty);
    });

    test('returns an empty outcome for an empty list', () {
      final outcome = decodeListElementWise<int>(<dynamic>[], (e) => e as int);
      expect(outcome.items, isEmpty);
      expect(outcome.errors, isEmpty);
    });

    test('records every element when none decode', () {
      final outcome = decodeListElementWise<int>(
        <dynamic>['a', 'b'],
        (element) => element as int,
      );

      expect(outcome.items, isEmpty);
      expect(outcome.droppedCount, 2);
    });
  });

  group('decodeMapElementWise', () {
    test('keeps valid entries and records malformed keys', () {
      final raw = <dynamic, dynamic>{
        'good': 1,
        42: 2,
        'alsoGood': 3,
      };

      final outcome = decodeMapElementWise<String, dynamic>(
        raw,
        (key, value) => MapEntry(key as String, value),
        context: 'criteria',
      );

      expect(outcome.items, hasLength(2));
      expect(Map<String, dynamic>.fromEntries(outcome.items),
          {'good': 1, 'alsoGood': 3});
      expect(outcome.droppedCount, 1);
      expect(outcome.errors.single.value, isA<MapEntry<dynamic, dynamic>>());
      expect((outcome.errors.single.value as MapEntry<dynamic, dynamic>).key,
          42);
    });

    test('returns an empty outcome for an empty map', () {
      final outcome = decodeMapElementWise<String, dynamic>(
        <dynamic, dynamic>{},
        (key, value) => MapEntry(key as String, value),
      );
      expect(outcome.items, isEmpty);
      expect(outcome.errors, isEmpty);
    });
  });
}
