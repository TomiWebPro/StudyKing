import 'dart:convert';

import 'logger.dart';

/// Transitional shim for decoding JSON objects from LLM replies.
///
/// Models routinely wrap otherwise valid JSON in a markdown fence even when
/// asked for raw JSON. The real fix is structured output (tool / JSON-schema
/// calls) tracked by the structured-output epic #947: one decode entry point
/// for lesson plans, blocks, slides and every other LLM payload. Until that
/// lands, features must call [LlmJson.decodeObject] instead of copying their
/// own fence/brace scraping, so the shim can be deleted in one place.
class LlmJson {
  static final Logger _logger = const Logger('LlmJson');

  /// Strips an outer markdown code fence (``` or ```json) from [response].
  ///
  /// Transitional: delete with the rest of this class once #947 lands.
  static String stripOuterMarkdownFence(String response) {
    var cleaned = response.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceFirst(
        RegExp(r'^```(?:json)?\s*', caseSensitive: false),
        '',
      );
      final end = cleaned.lastIndexOf('```');
      if (end != -1) cleaned = cleaned.substring(0, end);
      cleaned = cleaned.trim();
    }
    return cleaned;
  }

  /// Decodes a JSON object from an LLM [response], tolerating an outer
  /// markdown fence (transitional shim, see #947).
  ///
  /// Returns null when the payload is not a JSON object; [context] names the
  /// caller in the warning log.
  static Map<String, dynamic>? decodeObject(String response, {String? context}) {
    final where = context == null ? '' : ' ($context)';
    try {
      final decoded = jsonDecode(stripOuterMarkdownFence(response));
      if (decoded is Map<String, dynamic>) return decoded;
      _logger.w('LLM reply is not a JSON object$where');
    } catch (e) {
      _logger.w('Failed to decode LLM JSON$where', e);
    }
    return null;
  }
}
