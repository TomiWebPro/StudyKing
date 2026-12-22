import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';

class FakeLlmForEvaluator extends LlmService {
  String responseJson;
  bool shouldFail = false;
  bool shouldThrow = false;

  FakeLlmForEvaluator({this.responseJson = ''})
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    bool cacheable = true,
  }) async {
    if (shouldThrow) throw Exception('Simulated LLM throw');
    if (shouldFail) return Result.failure('LLM failure');
    return Result.success(responseJson);
  }
}

void main() {
  group('ExerciseEvaluator', () {
    late FakeLlmForEvaluator llmService;
    late ExerciseEvaluator evaluator;

    setUp(() {
      llmService = FakeLlmForEvaluator();
      evaluator = ExerciseEvaluator(
        llmService: llmService,
        modelId: 'test-model',
        localeName: 'en',
      );
    });

    test('evaluate returns Result.success with EvaluationResult from LLM response', () async {
      llmService.responseJson =
          '{"score": 0.9, "explanation": "Excellent work!", "partialCredit": 0.0, "conceptBreakdown": {"Concept1": 0.9, "Concept2": 0.8}}';

      final result = await evaluator.evaluate(
        question: 'What is 2+2?',
        studentAnswer: '4',
        subjectId: 'math',
        topicTitle: 'Addition',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.score, equals(0.9));
      expect(result.data!.explanation, contains('Excellent'));
      expect(result.data!.partialCredit, equals(0.0));
      expect(result.data!.conceptBreakdown, isNotNull);
    });

    test('evaluate parses a fenced ```json reply successfully', () async {
      llmService.responseJson =
          '```json\n{"score": 0.9, "explanation": "Excellent work!"}\n```';

      final result = await evaluator.evaluate(
        question: 'What is 2+2?',
        studentAnswer: '4',
        subjectId: 'math',
        topicTitle: 'Addition',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.score, equals(0.9));
      expect(result.data!.explanation, contains('Excellent'));
    });

    test('evaluate parses a fenced reply without a language tag', () async {
      llmService.responseJson =
          '```\n{"score": 0.3, "explanation": "Partial."}\n```';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.score, equals(0.3));
    });

    test('evaluate reports a reply without a score as unevaluable, not 0.5', () async {
      llmService.responseJson = '{"explanation": "Looks plausible."}';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('evaluate reports a fenced reply without a score as unevaluable', () async {
      llmService.responseJson = '```json\n{"explanation": "Looks plausible."}\n```';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isFailure, isTrue);
    });

    test('evaluate reports a non-numeric score as unevaluable', () async {
      llmService.responseJson = '{"score": "high", "explanation": "x"}';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isFailure, isTrue);
    });

    group('out-of-range scores are unevaluable (#2110)', () {
      Future<Result<EvaluationResult>> evaluateScore(num score) {
        llmService.responseJson =
            '{"score": $score, "explanation": "x"}';
        return evaluator.evaluate(
          question: 'Q?',
          studentAnswer: 'A.',
          subjectId: 's',
          topicTitle: 't',
        );
      }

      test('a 0-100 scale score (85) is rejected, not graded correct',
          () async {
        final result = await evaluateScore(85);
        expect(result.isFailure, isTrue);
        expect(result.error, isNotEmpty);
      });

      test('a negative score (-1) is rejected', () async {
        final result = await evaluateScore(-1);
        expect(result.isFailure, isTrue);
      });

      test('valid scores are still accepted', () async {
        final result = await evaluateScore(0.4);
        expect(result.isSuccess, isTrue);
        expect(result.data!.score, 0.4);
      });
    });

    test('evaluate returns failure when LLM returns non-JSON (no false mastery)', () async {
      llmService.responseJson = 'The answer looks correct overall.';

      final result = await evaluator.evaluate(
        question: 'Explain photosynthesis',
        studentAnswer: 'Plants use sunlight',
        subjectId: 'biology',
        topicTitle: 'Photosynthesis',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('evaluate returns failure on truncated JSON', () async {
      llmService.responseJson = '{"score": 0';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('evaluate returns failure on completely empty string from LLM parse path', () async {
      // Empty string is caught by the explicit empty check above; this test
      // covers edge cases where jsonDecode might receive unexpected content
      llmService.responseJson = '{not valid json}';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('evaluate returns failure on HTML garble from LLM', () async {
      llmService.responseJson = '<html><body>Server Error 500</body></html>';

      final result = await evaluator.evaluate(
        question: 'Q?',
        studentAnswer: 'A.',
        subjectId: 's',
        topicTitle: 't',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('evaluate handles empty LLM response as failure', () async {
      llmService.responseJson = '';

      final result = await evaluator.evaluate(
        question: 'Question?',
        studentAnswer: 'Answer.',
        subjectId: 'science',
        topicTitle: 'Topic',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
    });

    test('evaluate handles low score', () async {
      llmService.responseJson =
          '{"score": 0.2, "explanation": "Incorrect answer."}';

      final result = await evaluator.evaluate(
        question: 'What is the capital?',
        studentAnswer: 'London',
        subjectId: 'geography',
        topicTitle: 'Capitals',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.score, equals(0.2));
    });

    test('accepts custom prompts', () async {
      llmService.responseJson = '{"score": 1.0, "explanation": "Perfect."}';

      final result = await evaluator.evaluate(
        question: 'Test',
        studentAnswer: 'Answer',
        subjectId: 'math',
        topicTitle: 'Test',
        systemPrompt: 'Custom system prompt',
        userPrompt: 'Custom user prompt',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.score, equals(1.0));
    });

    test('returns failure Result when LLM returns failure', () async {
      llmService.responseJson = '';
      llmService.shouldFail = true;

      final result = await evaluator.evaluate(
        question: 'Question?',
        studentAnswer: 'Answer.',
        subjectId: 'science',
        topicTitle: 'Topic',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, isNotEmpty);
      expect(result.error, contains('LLM failure'));
    });

    test('handles malformed JSON with missing required fields', () async {
      llmService.responseJson = '{"score": 0.8}';

      final result = await evaluator.evaluate(
        question: 'Question?',
        studentAnswer: 'Answer.',
        subjectId: 'science',
        topicTitle: 'Topic',
      );

      expect(result.isSuccess, isTrue);
      expect(result.data!.score, equals(0.8));
    });

    test('returns failure when LLM chat throws unexpected exception', () async {
      llmService.shouldThrow = true;

      final result = await evaluator.evaluate(
        question: 'Question?',
        studentAnswer: 'Answer.',
        subjectId: 'science',
        topicTitle: 'Topic',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Simulated LLM throw'));
    });

    test('behavioral: failure Result contains descriptive logged error', () async {
      llmService.shouldFail = true;
      final result = await evaluator.evaluate(
        question: 'Q',
        studentAnswer: 'A',
        subjectId: 's',
        topicTitle: 't',
      );
      expect(result.isFailure, isTrue);
      // error should be descriptive, not empty
      expect(result.error!.length, greaterThan(3));
    });

    group('error-state: edge responses', () {
      test('handles score at 0.0 boundary', () async {
        llmService.responseJson =
            '{"score": 0.0, "explanation": "Completely wrong."}';

        final result = await evaluator.evaluate(
          question: 'Question?',
          studentAnswer: 'Wrong answer.',
          subjectId: 'science',
          topicTitle: 'Topic',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.score, equals(0.0));
      });

      test('handles score at 1.0 boundary', () async {
        llmService.responseJson =
            '{"score": 1.0, "explanation": "Perfect answer!"}';

        final result = await evaluator.evaluate(
          question: 'Question?',
          studentAnswer: 'Correct answer.',
          subjectId: 'science',
          topicTitle: 'Topic',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.score, equals(1.0));
      });

      test('handles extra unknown fields in JSON', () async {
        llmService.responseJson =
            '{"score": 0.7, "explanation": "Good.", "unknownField": "value", "extraNested": {"a": 1}}';

        final result = await evaluator.evaluate(
          question: 'Question?',
          studentAnswer: 'Answer.',
          subjectId: 'science',
          topicTitle: 'Topic',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.score, equals(0.7));
        expect(result.data!.explanation, equals('Good.'));
      });

      test('handles explanation with special characters', () async {
        llmService.responseJson =
            '{"score": 0.5, "explanation": "Line1\\nLine2\\tTabbed\\"Quoted\\"\\u00e9"}';

        final result = await evaluator.evaluate(
          question: 'Question?',
          studentAnswer: 'Answer.',
          subjectId: 'science',
          topicTitle: 'Topic',
        );

        expect(result.isSuccess, isTrue);
        expect(result.data!.score, equals(0.5));
        expect(result.data!.explanation, isNotEmpty);
      });
    });
  });
}
