import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/ingestion/data/models/generated_question.dart';

Map<String, dynamic> _validData() => <String, dynamic>{
      'text': 'What is 2 + 2?',
      'type': 'singleChoice',
      'correctAnswer': '4',
      'options': ['3', '4'],
      'explanation': 'Two plus two is four.',
    };

void main() {
  group('GeneratedQuestion.fromLlm (#2156)', () {
    test('builds typed values from valid LLM data', () {
      final result = GeneratedQuestion.fromLlm(_validData(), context: 'test');

      expect(result.isSuccess, isTrue);
      final question = result.data!;
      expect(question.text, 'What is 2 + 2?');
      expect(question.type, QuestionType.singleChoice);
      expect(question.options, equals(['3', '4']));
      expect(question.correctAnswer, '4');
      expect(question.acceptableAnswers, equals(['4']));
      expect(question.explanation, 'Two plus two is four.');
    });

    test('keeps explicit acceptable answers over the correct answer', () {
      final data = _validData()
        ..['type'] = 'typedAnswer'
        ..['options'] = <String>[]
        ..['acceptableAnswers'] = ['4', 'four'];

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isSuccess, isTrue);
      expect(result.data!.acceptableAnswers, equals(['4', 'four']));
    });

    test('rejects options delivered as a string, without throwing', () {
      final data = _validData()..['options'] = 'A,B';

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('expected List'));
    });

    test('rejects options containing non-strings, without throwing', () {
      final data = _validData()..['options'] = [1, 2];

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('expected String'));
    });

    test('rejects a numeric explanation, without throwing', () {
      final data = _validData()..['explanation'] = 42;

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('expected String'));
    });

    test('rejects acceptable answers containing non-strings', () {
      final data = _validData()
        ..['type'] = 'typedAnswer'
        ..['options'] = <String>[]
        ..['acceptableAnswers'] = ['ok', 42];

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('expected String'));
    });

    test('rejects a numeric text field', () {
      final data = _validData()..['text'] = 7;

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('expected String'));
    });

    test('rejects structurally invalid but well-typed data', () {
      final data = _validData()
        ..['options'] = ['3']
        ..['correctAnswer'] = '5';

      final result = GeneratedQuestion.fromLlm(data, context: 'test');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('fewer than 2 options'));
      expect(result.error, contains('correct answer not in options'));
    });

    test('honours the extra validator hook', () {
      final result = GeneratedQuestion.fromLlm(
        _validData(),
        extraValidator: (_) => false,
        context: 'test',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('rejected by extra validator'));
    });

    test('rejects a disallowed type', () {
      final data = _validData()..['type'] = 'essay';

      final result = GeneratedQuestion.fromLlm(
        data,
        allowedTypes: const ['singleChoice'],
        context: 'test',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('disallowed type: essay'));
    });
  });

  group('GeneratedQuestion.toQuestion', () {
    test('builds a pending, source-linked question with its markscheme', () {
      final generated = GeneratedQuestion.fromLlm(_validData(), context: 'test').data!;

      final question = generated.toQuestion(
        id: 'q1',
        subjectId: 'sub-1',
        topicId: 'topic-1',
        sourceId: 'src-1',
        model: 'model-x',
        tags: const ['chunk_0'],
        now: DateTime(2026, 1, 1),
      );

      expect(question.id, 'q1');
      expect(question.text, 'What is 2 + 2?');
      expect(question.subjectId, 'sub-1');
      expect(question.topicId, 'topic-1');
      expect(question.sourceIds, equals(['src-1']));
      expect(question.model, 'model-x');
      expect(question.tags, equals(['chunk_0']));
      expect(question.validationStatus, ValidationStatus.pending);
      expect(question.markscheme?.correctAnswer, '4');
      expect(question.markscheme?.acceptableAnswers, equals(['4']));
      expect(question.markscheme?.explanation, 'Two plus two is four.');
    });
  });
}
