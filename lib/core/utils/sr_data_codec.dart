import 'dart:convert';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/practice/services/spaced_repetition_engine.dart';

/// Thin compatibility shim over [QuestionSRData.toJson] / [QuestionSRData.fromJson].
///
/// The model owns the persisted SR payload - including the `log` review
/// history - so this codec must never re-implement the field list: a field
/// added to [QuestionSRData] is then serialised exactly once, in the model.
/// Prefer calling the model codec directly.
class SrDataCodec {
  static final Logger _logger = const Logger('SrDataCodec');

  static QuestionSRData deserialize(String? json) {
    if (json == null || json.isEmpty) return const QuestionSRData();
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, dynamic>) return const QuestionSRData();
      return QuestionSRData.fromJson(decoded);
    } catch (e) {
      _logger.w('Failed to deserialize SR data', e);
      return const QuestionSRData();
    }
  }

  static String serialize(QuestionSRData data) => jsonEncode(data.toJson());
}
