import 'package:studyking/core/errors/result.dart';

/// Typed view of one progress-tracker recommendation entry.
///
/// `StudyProgressTracker.getRecommendations` returns untyped
/// `Map<String, dynamic>` entries. Consuming them with `as String` casts
/// throws `TypeError` straight across public `Result<T>` boundaries
/// (#2856), so consumers parse the map once through
/// [MentorRecommendation.fromMap], which validates the payload and turns a
/// malformed entry into a [Result.failure] instead of a throw.
class MentorRecommendation {
  final String type;
  final String message;
  final String priority;
  final String action;

  const MentorRecommendation({
    required this.type,
    required this.message,
    this.priority = 'medium',
    this.action = '',
  });

  /// Validates [map] and returns the typed recommendation.
  ///
  /// `type` and `message` are required non-empty strings; `priority` and
  /// `action` fall back to defaults when absent or non-string. Never throws:
  /// a malformed entry yields [Result.failure] naming the offending field.
  static Result<MentorRecommendation> fromMap(Map<String, dynamic> map) {
    final type = map['type'];
    if (type is! String || type.trim().isEmpty) {
      return Result.failure(
        'Malformed recommendation: "type" must be a non-empty string '
        '(got $type)',
      );
    }
    final message = map['message'];
    if (message is! String || message.trim().isEmpty) {
      return Result.failure(
        'Malformed recommendation: "message" must be a non-empty string '
        '(got $message)',
      );
    }
    final priority = map['priority'];
    final action = map['action'];
    return Result.success(MentorRecommendation(
      type: type,
      message: message,
      priority: priority is String && priority.isNotEmpty ? priority : 'medium',
      action: action is String ? action : '',
    ));
  }
}
