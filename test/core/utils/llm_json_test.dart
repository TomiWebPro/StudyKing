import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/llm_json.dart';

void main() {
  group('LlmJson.decode', () {
    test('decodes a bare JSON array', () {
      final result = LlmJson.decode('[1, 2]', context: 'test');

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([1, 2]));
    });

    test('decodes fenced JSON', () {
      final result = LlmJson.decode(
        '```json\n{"a": 1}\n```',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals({'a': 1}));
    });

    test('decodes prose-wrapped fenced JSON', () {
      final result = LlmJson.decode(
        'Here are your cards:\n```json\n[{"front": "Q", "back": "A"}]\n```\nEnjoy!',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([
        {'front': 'Q', 'back': 'A'},
      ]));
    });

    test('decodes prose-wrapped JSON without a fence', () {
      final result = LlmJson.decode(
        'Sure! Here it is: [1, 2, 3] Hope that helps.',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([1, 2, 3]));
    });

    test('unwraps one level of stringified JSON', () {
      final result = LlmJson.decode(
        '"[{\\"front\\": \\"Q\\", \\"back\\": \\"A\\"}]"',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([
        {'front': 'Q', 'back': 'A'},
      ]));
    });

    test('returns failure for prose without JSON', () {
      final result = LlmJson.decode('I could not do that.', context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('test'));
    });

    test('returns failure for empty response', () {
      final result = LlmJson.decode('   ', context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('empty response'));
    });

    test('returns failure for truncated JSON', () {
      final result = LlmJson.decode('[{"front": "Q"', context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
    });
  });

  group('LlmJson.decodeObject', () {
    test('returns the object', () {
      final result = LlmJson.decodeObject('{"nodes": []}', context: 'test');

      expect(result.isSuccess, isTrue);
      expect(result.data, equals({'nodes': []}));
    });

    test('returns failure for a list', () {
      final result = LlmJson.decodeObject('[]', context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('expected a JSON object'));
    });
  });

  group('LlmJson.decodeItems', () {
    test('accepts a bare array', () {
      final result = LlmJson.decodeItems(
        '[{"front": "Q"}]',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(1));
    });

    test('extracts the items array from the wrapper object', () {
      final result = LlmJson.decodeItems(
        '{"flashcards": [{"front": "Q"}, {"front": "R"}]}',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
    });

    test('normalises a map of items', () {
      final result = LlmJson.decodeItems(
        '{"flashcards": {"a": {"front": "Q"}, "b": {"front": "R"}}}',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, hasLength(2));
      expect(result.data, containsAll([
        {'front': 'Q'},
        {'front': 'R'},
      ]));
    });

    test('normalises a single flat item map', () {
      final result = LlmJson.decodeItems(
        '{"flashcards": {"front": "Q", "back": "A"}}',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([
        {'front': 'Q', 'back': 'A'},
      ]));
    });

    test('empty list is a success with zero items', () {
      final result = LlmJson.decodeItems(
        '{"flashcards": []}',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('wrong container type is a failure, never an empty list', () {
      final result = LlmJson.decodeItems(
        '{"flashcards": "not a list"}',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('not a JSON array'));
    });

    test('missing items key is a failure', () {
      final result = LlmJson.decodeItems(
        '{"cards": []}',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('missing "flashcards"'));
    });

    test('non-container JSON is a failure', () {
      final result = LlmJson.decodeItems(
        '42',
        itemsKey: 'flashcards',
        context: 'test',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('unexpected response structure'));
    });
  });

  group('LlmJson typed fields', () {
    test('stringField returns a String and null for absent fields', () {
      final errors = <String>[];
      final json = <String, dynamic>{'text': 'What is 2 + 2?'};

      expect(
        LlmJson.stringField(json, 'text', context: 'test', errors: errors),
        'What is 2 + 2?',
      );
      expect(
        LlmJson.stringField(json, 'explanation', context: 'test', errors: errors),
        isNull,
      );
      expect(errors, isEmpty);
    });

    test('stringField records a mistyped field instead of casting', () {
      final errors = <String>[];

      expect(
        LlmJson.stringField(
          <String, dynamic>{'explanation': 42},
          'explanation',
          context: 'test',
          errors: errors,
        ),
        isNull,
      );
      expect(errors, hasLength(1));
      expect(errors.single, contains('expected String'));
    });

    test('stringListField keeps strings and records non-string elements', () {
      final errors = <String>[];

      expect(
        LlmJson.stringListField(
          <String, dynamic>{'options': ['a', 2, 'b']},
          'options',
          context: 'test',
          errors: errors,
        ),
        equals(['a', 'b']),
      );
      expect(errors, hasLength(1));
      expect(errors.single, contains('expected String'));
    });

    test('stringListField records a non-list field and returns empty', () {
      final errors = <String>[];

      expect(
        LlmJson.stringListField(
          <String, dynamic>{'options': 'A,B'},
          'options',
          context: 'test',
          errors: errors,
        ),
        isEmpty,
      );
      expect(errors, hasLength(1));
      expect(errors.single, contains('expected List'));
    });

    test('stringListField treats an absent field as empty', () {
      final errors = <String>[];

      expect(
        LlmJson.stringListField(
          <String, dynamic>{},
          'acceptableAnswers',
          context: 'test',
          errors: errors,
        ),
        isEmpty,
      );
      expect(errors, isEmpty);
    });
  });

  group('LlmJson.mapItems', () {
    test('keeps valid items and counts one bad item', () {
      final result = LlmJson.mapItems<int>(
        [1, 'bad', 3],
        context: 'test',
        parse: (item) => item is int ? item : null,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([1, 3]));
    });

    test('isolates an item whose parser throws', () {
      final result = LlmJson.mapItems<int>(
        [1, 2],
        context: 'test',
        parse: (item) => item == 2 ? throw StateError('boom') : item as int,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, equals([1]));
    });

    test('empty input is a success with zero items', () {
      final result = LlmJson.mapItems<int>(
        [],
        context: 'test',
        parse: (item) => item as int,
      );

      expect(result.isSuccess, isTrue);
      expect(result.data, isEmpty);
    });

    test('all items bad is a failure, never an empty success', () {
      final result = LlmJson.mapItems<int>(
        ['a', 'b'],
        context: 'test',
        parse: (_) => null,
      );

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(result.error, contains('all 2 item(s) were malformed'));
    });
  });
}
