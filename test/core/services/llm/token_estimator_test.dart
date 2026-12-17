import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm/token_estimator.dart';

void main() {
  group('TokenEstimator', () {
    test('estimateTokens rounds up and is zero only for empty text', () {
      expect(TokenEstimator.estimateTokens(null), 0);
      expect(TokenEstimator.estimateTokens(''), 0);
      expect(TokenEstimator.estimateTokens('abcd'), 1);
      expect(TokenEstimator.estimateTokens('abcde'), 2);
      expect(TokenEstimator.estimateChars(3001), 751);
      expect(TokenEstimator.estimateChars(0), 0);
    });

    test('chunkCountFor scales with source size', () {
      expect(TokenEstimator.chunkCountFor(0), 0);
      expect(TokenEstimator.chunkCountFor(1), 1);
      expect(TokenEstimator.chunkCountFor(TokenEstimator.chunkChars), 1);
      expect(TokenEstimator.chunkCountFor(TokenEstimator.chunkChars + 1), 2);
      // A 250k-char source (the extractor ceiling) is ~84 chunks.
      expect(TokenEstimator.chunkCountFor(250000), 84);
    });

    test('ingestion estimate scales with source size and stages', () {
      final small = TokenEstimator.ingestion(10000);
      final large = TokenEstimator.ingestion(250000);
      expect(large.inputTokens, greaterThan(small.inputTokens));
      expect(large.outputTokens, greaterThan(small.outputTokens));
      expect(large.calls, greaterThan(small.calls));

      // The old fixed 10k/2k reservation covered none of a 250k source's
      // ~84 chunks: the honest estimate is an order of magnitude higher.
      expect(large.calls, greaterThan(84));
      expect(large.totalTokens, greaterThan(100000));

      final withQuestions =
          TokenEstimator.ingestion(250000, generateQuestions: true);
      expect(withQuestions.totalTokens, greaterThan(large.totalTokens));
      expect(withQuestions.calls, greaterThan(large.calls));
    });

    test('ingestion of an empty source reserves nothing', () {
      expect(TokenEstimator.ingestion(0).totalTokens, 0);
      expect(TokenEstimator.ingestion(0).calls, 0);
    });

    test('knowledgeBaseParse scales with the document', () {
      final small = TokenEstimator.knowledgeBaseParse(1000);
      final large = TokenEstimator.knowledgeBaseParse(250000);
      expect(large.inputTokens, greaterThan(small.inputTokens));
      expect(large.outputTokens, greaterThan(small.outputTokens));
      expect(TokenEstimator.knowledgeBaseParse(0).totalTokens, 0);
    });

    test('lessonGeneration scales with the topic material', () {
      final small = TokenEstimator.lessonGeneration(sourceChars: 1000);
      final large = TokenEstimator.lessonGeneration(sourceChars: 250000);
      expect(large.inputTokens, greaterThan(small.inputTokens));
      expect(TokenEstimator.lessonGeneration(sourceChars: 0).totalTokens, 0);
    });

    test('questionVariants scales with the variant count', () {
      final few = TokenEstimator.questionVariants(count: 1);
      final many = TokenEstimator.questionVariants(count: 10);
      expect(many.outputTokens, greaterThan(few.outputTokens));
      expect(TokenEstimator.questionVariants(count: 0).totalTokens, 0);
    });

    test('masteryRefresh reserves nothing (no LLM call)', () {
      expect(TokenEstimator.masteryRefresh().totalTokens, 0);
    });

    test('TokenEstimate adds up stages', () {
      final sum = const TokenEstimate(inputTokens: 10, outputTokens: 5) +
          const TokenEstimate(inputTokens: 1, outputTokens: 2, calls: 3);
      expect(sum.inputTokens, 11);
      expect(sum.outputTokens, 7);
      expect(sum.totalTokens, 18);
      expect(sum.calls, 4);
      expect(TokenEstimate.zero.totalTokens, 0);
    });
  });
}
