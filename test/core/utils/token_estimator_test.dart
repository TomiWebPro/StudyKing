import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/token_estimator.dart';

void main() {
  group('TokenEstimate', () {
    test('total is input plus output', () {
      const estimate = TokenEstimate(input: 120, output: 80);
      expect(estimate.total, 200);
    });

    test('toString describes both counts', () {
      expect(
        const TokenEstimate(input: 120, output: 80).toString(),
        'TokenEstimate(input: 120, output: 80)',
      );
    });

    test('equal estimates collapse to one entry in a set', () {
      const first = TokenEstimate(input: 1, output: 2);
      const second = TokenEstimate(input: 1, output: 2);
      final collapsed = <TokenEstimate>{}
        ..add(first)
        ..add(second);
      expect(
        collapsed.length,
        1,
        reason: 'value equality includes hashCode',
      );
    });

    test('equality is by value', () {
      expect(
        const TokenEstimate(input: 1, output: 2),
        equals(const TokenEstimate(input: 1, output: 2)),
      );
      expect(
        const TokenEstimate(input: 1, output: 2),
        isNot(equals(const TokenEstimate(input: 1, output: 3))),
      );
    });
  });

  group('TokenEstimator', () {
    test('estimateText uses characters per token', () {
      expect(TokenEstimator.estimateText('abcd'), 1);
      expect(TokenEstimator.estimateText('a' * 40), 10);
      expect(TokenEstimator.estimateText(''), 0);
    });

    test('estimateJson prices the encoded payload', () {
      final payload = {'questionId': 'q1', 'count': 3};
      expect(
        TokenEstimator.estimateJson(payload),
        TokenEstimator.estimateText(jsonEncode(payload)),
      );
    });

    test('estimateCall prices explicit input and output payloads', () {
      final estimate = TokenEstimator.estimateCall(
        input: {'prompt': 'abcd'},
        output: {'answer': 'abcd' * 2},
      );
      expect(estimate.input, TokenEstimator.estimateJson({'prompt': 'abcd'}));
      expect(
        estimate.output,
        TokenEstimator.estimateJson({'answer': 'abcd' * 2}),
      );
    });

    test('ingestion estimate scales with source size (#2594)', () {
      final small = TokenEstimator.ingestion(10000);
      final large = TokenEstimator.ingestion(250000);
      expect(large.total, greaterThan(small.total));
      // The 250k-char ceiling is ~84 chunks; the old fixed 10k/2k
      // reservation covered none of them.
      expect(large.input, greaterThan(10000));
      expect(TokenEstimator.ingestion(0), TokenEstimate.zero);
    });

    test('estimateCall prices the completion at the input size by default', () {
      final estimate = TokenEstimator.estimateCall(input: {'prompt': 'abcd'});
      expect(
        estimate.output,
        estimate.input,
        reason: 'one shared answer-shape rule, not a per-feature constant',
      );
    });
  });
}
