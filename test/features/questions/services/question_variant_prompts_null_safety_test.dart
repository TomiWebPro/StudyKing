import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/services/question_variant_prompts.dart';

Question _q({Markscheme? ms}) => Question(
      id: 'q1',
      text: 'stem',
      type: QuestionType.typedAnswer,
      difficulty: 1,
      subjectId: 's',
      topicId: 't',
      markscheme: ms,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('question_variant_prompts null-safety', () {
    test('null markscheme omits answer line without throwing', () {
      final prompt = buildVariantGenerationPrompt(source: _q(), count: 1);
      expect(prompt, isNot(contains('original correct answer')));
      // Behavioral: stem still present.
      expect(prompt, contains('stem'));
    });

    test('empty correctAnswer omits answer line without throwing', () {
      final prompt = buildVariantGenerationPrompt(
        source: _q(ms: Markscheme(questionId: 'q1', correctAnswer: '')),
        count: 1,
      );
      expect(prompt, isNot(contains('original correct answer')));
    });

    test('present answer is embedded', () {
      final prompt = buildVariantGenerationPrompt(
        source: _q(ms: Markscheme(questionId: 'q1', correctAnswer: '42')),
        count: 1,
      );
      expect(prompt, contains('original correct answer: 42'));
    });
  });
}
