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

    test('estimateMessages sums every turn, not just the newest', () {
      final single = TokenEstimator.estimateMessages([
        {'content': 'hello' * 100},
      ]);
      final withHistory = TokenEstimator.estimateMessages([
        {'content': 'hello' * 100},
        {'content': 'hello' * 100},
        {'content': 'hello' * 100},
      ]);
      expect(
        withHistory,
        greaterThan(single),
        reason: 'history sent in the payload must be priced',
      );
    });

    test(
      'estimateMessages prices image parts without counting base64 bytes',
      () {
        final base64Image = 'A' * 4000;
        final textOnly = TokenEstimator.estimateMessages([
          {'content': 'describe'},
        ]);
        final withImage = TokenEstimator.estimateMessages([
          {
            'content': [
              {'type': 'text', 'text': 'describe'},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/png;base64,$base64Image'},
              },
            ],
          },
        ]);
        expect(
          withImage - textOnly,
          TokenEstimator.imagePartTokenEstimate,
          reason:
              'an image is a fixed low-detail charge, never its base64 size',
        );
      },
    );

    test('estimateMessages prices Ollama inline images', () {
      final withImages = TokenEstimator.estimateMessages([
        {
          'content': 'describe',
          'images': ['img1', 'img2'],
        },
      ]);
      final withoutImages = TokenEstimator.estimateMessages([
        {'content': 'describe'},
      ]);
      expect(
        withImages - withoutImages,
        2 * TokenEstimator.imagePartTokenEstimate,
      );
    });

    test('estimateChatInput falls back to system prompt plus message', () {
      const systemPrompt = 'You are a tutor.';
      const message = 'Explain fractions.';
      expect(
        TokenEstimator.estimateChatInput(
          message: message,
          systemPrompt: systemPrompt,
        ),
        TokenEstimator.estimateText('$systemPrompt$message'),
      );
    });

    test('estimateChatInput prefers the built message payload', () {
      final messages = [
        {'content': 'system' * 50},
        {'content': 'history' * 50},
        {'content': 'newest'},
      ];
      expect(
        TokenEstimator.estimateChatInput(
          message: 'newest',
          systemPrompt: 'system',
          messages: messages,
        ),
        TokenEstimator.estimateMessages(messages),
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
