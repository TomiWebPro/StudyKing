import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/token_usage.dart';

void main() {
  test('tokenCount accepts only usable numbers', () {
    expect(tokenCount(3), 3);
    expect(tokenCount(3.7), 3);
    for (final bad in [null, -1, double.nan, double.infinity, '3']) {
      expect(tokenCount(bad), isNull, reason: '$bad');
    }
  });

  test('cachedPromptTokens reads the nested and the flat form', () {
    expect(cachedPromptTokens(null), 0);
    expect(cachedPromptTokens({'prompt_tokens': 9}), 0);
    expect(cachedPromptTokens({'cached_tokens': 2}), 2);
    expect(
      cachedPromptTokens({
        'prompt_tokens_details': {'cached_tokens': 5},
        'cached_tokens': 2,
      }),
      5,
    );
    expect(
      cachedPromptTokens({
        'prompt_tokens_details': {'cached_tokens': -5},
        'cached_tokens': 2,
      }),
      2,
    );
    expect(cachedPromptTokens({}, details: {'cached_tokens': 4}), 4);
  });
}
